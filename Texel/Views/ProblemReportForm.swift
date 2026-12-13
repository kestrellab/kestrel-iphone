import MessageUI
import SwiftUI
import UIKit

// MARK: - What a report starts from

/// The starting point of a problem report: nothing yet (Settings, Help), or a saved crash report (the home screen's
/// card after Kestrel Lab closed during a game). `ProblemReportForm` fills in the rest with the player.
struct ProblemReportContext: Identifiable, Equatable {
    var id = UUID()
    var system: GameSystem?
    var gameTitle: String = ""
    var message: String = ""
    /// The saved crash report this started from. Its summary always goes in the email, its logs when the player
    /// leaves Attach the recent log on.
    var crash: CrashReport?

    /// Settings › Report a problem, or an article in Help.
    static func general(system: GameSystem? = nil) -> Self { ProblemReportContext(system: system) }

    /// A saved crash or stop report.
    static func crash(_ report: CrashReport) -> Self {
        let system = GameSystem.allCases.first { $0.tag == report.consoleTag }
            ?? GameSystem.allCases.first { $0.name == report.console }
        let message = report.kind == .unexpectedClose ? "Kestrel Lab closed unexpectedly during the game".localized : report.message
        return ProblemReportContext(system: system, gameTitle: report.gameTitle, message: message, crash: report)
    }
}

/// Holds a report request outside the view that asked for it, for RootView to present. The home screen's crash card
/// closes in the same tap as its Send report button, so a sheet attached to the card would close with it.
@MainActor @Observable
final class ProblemReportCenter {
    static let shared = ProblemReportCenter()

    var request: ProblemReportContext?

    func open(_ context: ProblemReportContext) { request = context }
}

// MARK: - The email

/// A finished report: what the mail composer, a mailto link or the share sheet carries.
struct ProblemReportMessage: Identifiable {
    let id = UUID()
    let subject: String
    let body: String
    let attachments: [MailComposer.Attachment]

    /// Lines kept from Kestrel Lab's own copy of the emulator's log.
    static let logLines = 200

    /// The emulator's recent log lines, with paths, e-mail addresses and anything that looks like a key taken out.
    static func recentLog(_ lines: [String] = CoreLogBuffer.shared.snapshot) -> String {
        ReportSanitizer.clean(lines.suffix(logLines).joined(separator: "\n"))
    }

    init(context: ProblemReportContext, system: GameSystem?, game: String, error: String, note: String,
         attachLog: Bool, details: String, log: String) {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedGame = game.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedError = error.trimmingCharacters(in: .whitespacesAndNewlines)

        var lines = ["What happened:".localized]
        lines.append(trimmedNote.isEmpty ? "(not filled in)".localized : trimmedNote)
        lines.append("")
        lines.append("— " + "Problem report".localized + " —")
        lines.append("Console: \(system?.name ?? "Other")")
        lines.append("Game: \(trimmedGame.isEmpty ? "not given" : trimmedGame)")
        if !trimmedError.isEmpty { lines.append("Error: \(trimmedError)") }
        lines.append("Log attached: \(attachLog ? "yes" : "no")")
        lines.append("")
        lines.append("— " + "Device details, to help with the reply".localized + " —")
        lines.append(details)

        var files: [MailComposer.Attachment] = []
        if let crash = context.crash {
            subject = crash.subject
            lines.append("")
            lines.append("— " + "Crash report".localized + " —")
            if attachLog {
                let full = crash.textWithoutDiagnostic
                lines.append(full.count <= CrashReport.inlineLimit ? full
                             : crash.summary + "\n\n" + "The full report, with the logs, is attached.".localized)
                files = crash.mailAttachments
            } else {
                lines.append(crash.summary)
            }
        } else {
            subject = DeveloperContact.Kind.problem.subject
            if attachLog {
                if !log.isEmpty {
                    files.append(.init(data: Data(log.utf8), mimeType: "text/plain", fileName: "kestrel-lab-log.txt"))
                }
                if let errors = DiagnosticReport.switchErrorLog {
                    files.append(.init(data: errors, mimeType: "text/plain", fileName: "kestrel-lab-engine-errors.txt"))
                }
            }
        }
        body = lines.joined(separator: "\n")
        attachments = files
    }

    /// For another email app: the body, cut short enough for a link. Attachments can't go in a link.
    var mailtoURL: URL? {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = DeveloperContact.email
        let short = body.count > 1800 ? String(body.prefix(1800)) + "\n…" : body
        parts.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: short)]
        return parts.url
    }

    var share: ReportShare { ReportShare(subject: subject, body: body, attachments: attachments) }
}

// MARK: - Presenting

/// The form in its own sheet, with Cancel. RootView shows it for `ProblemReportCenter`.
struct ProblemReportSheet: View {
    let context: ProblemReportContext
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ProblemReportForm(context: context)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
    }
}

// MARK: - The form

/// Settings › Report a problem (and the crash card's Send report): the console, the game, the error, what happened and
/// whether to attach the recent log, then an email to the developer. Nothing leaves the device until the player sends
/// the email in Mail.
struct ProblemReportForm: View {
    let context: ProblemReportContext
    @Environment(LibraryStore.self) private var library
    @Environment(\.openURL) private var openURL
    @State private var system: GameSystem?
    @State private var game: String
    @State private var error: String
    @State private var note = ""
    @State private var attachLog = true
    @State private var showsLog = false
    /// Taken once when the form opens, so the preview and the attachment match.
    @State private var log: String
    @State private var composing: ProblemReportMessage?
    @State private var fallback: ProblemReportMessage?
    @State private var sharing: ReportShare?
    @FocusState private var noteFocused: Bool

    /// The longest text kept in each field.
    private static let fieldLimit = 4000

    init(context: ProblemReportContext = .general()) {
        self.context = context
        _system = State(initialValue: context.system)
        _game = State(initialValue: context.gameTitle)
        _error = State(initialValue: context.message)
        _log = State(initialValue: ProblemReportMessage.recentLog())
    }

    private var isCrash: Bool { context.crash != nil }

    private var canSend: Bool {
        isCrash || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// What See the log shows: the crash report's logs, or the recent log. Cut to its end so the screen stays light.
    private var logPreview: String {
        let text: String
        if let crash = context.crash {
            text = crash.logs.isEmpty ? "" : crash.logs.map { "=== \($0.name) ===\n\($0.text)" }.joined(separator: "\n\n")
        } else {
            text = log
        }
        return text.count > 12_000 ? "…\n" + String(text.suffix(12_000)) : text
    }

    var body: some View {
        Form {
            aboutSection
            Section {
                TextField("What happened?", text: $note, prompt: Text("What were you doing, and does it happen every time?"), axis: .vertical)
                    .lineLimit(4...10)
                    .focused($noteFocused)
                    .onChange(of: note) { _, value in
                        if value.count > Self.fieldLimit { note = String(value.prefix(Self.fieldLimit)) }
                    }
                    .accessibilityIdentifier("problemReport.note")
            } header: {
                Text("What happened?")
            } footer: {
                Text("Leave out personal details.")
            }
            logSection
            sendSection
        }
        .labelStyle(.tealIcon)
        .tint(Theme.v)
        .navigationTitle("Report a problem")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .keyboard) {
                HStack {
                    Spacer()
                    Button("Done") { noteFocused = false }
                }
            }
        }
        .sheet(item: $composing) { message in Group {
            MailComposer(subject: message.subject, body: message.body, attachments: message.attachments)
                .ignoresSafeArea()
        }.texelEnvironment() }
        .alert("No email account on this device", isPresented: Binding(get: { fallback != nil }, set: { if !$0 { fallback = nil } })) {
            Button("Copy report") {
                if let fallback { UIPasteboard.general.string = DeveloperContact.email + "\n\n" + fallback.subject + "\n\n" + fallback.body }
            }
            Button("Open in another email app") {
                guard let message = fallback else { return }
                // No app takes the link on a phone without an email app: offer the share sheet instead of nothing.
                guard let url = message.mailtoURL else { return share(message) }
                openURL(url) { accepted in if !accepted { share(message) } }
            }
            Button("Share…") {
                if let message = fallback { share(message) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(String(format: "Write to %@. Kestrel Lab can copy the whole report for you to paste into the email.".localized, DeveloperContact.email))
        }
        .sheet(item: $sharing) { presented in Group { ReportShareSheet(share: presented).ignoresSafeArea() }.texelEnvironment() }
        .accessibilityIdentifier("problemReport.screen")
    }

    // MARK: Sections

    @ViewBuilder private var aboutSection: some View {
        Section {
            if isCrash {
                LabeledContent("Game", value: game)
                LabeledContent("Console", value: system?.name ?? context.crash?.console ?? "")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Error").font(.caption).foregroundStyle(.secondary)
                    Text(error)
                        .font(.callout)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            } else {
                Picker("Console", selection: $system) {
                    Text("Other or not sure").tag(GameSystem?.none)
                    ForEach(GameSystem.allCases.sorted { $0.name < $1.name }) { console in
                        Text(console.name).tag(GameSystem?.some(console))
                    }
                }
                .accessibilityIdentifier("problemReport.console")
                TextField("Game", text: $game, prompt: Text("Which game? (optional)"))
                    .textInputAutocapitalization(.words)
                    .onChange(of: game) { _, value in
                        if value.count > 200 { game = String(value.prefix(200)) }
                    }
                    .accessibilityIdentifier("problemReport.game")
                TextField("Error message", text: $error, prompt: Text("The exact error message, if there was one"), axis: .vertical)
                    .lineLimit(1...4)
                    .onChange(of: error) { _, value in
                        if value.count > Self.fieldLimit { error = String(value.prefix(Self.fieldLimit)) }
                    }
                    .accessibilityIdentifier("problemReport.error")
            }
        } header: {
            Text(isCrash ? "Crash report" : "About the problem")
        }
    }

    @ViewBuilder private var logSection: some View {
        Section {
            Toggle(isOn: $attachLog.animation(.snappy)) {
                Label("Attach the recent log", systemImage: "doc.text.magnifyingglass")
            }
            .accessibilityIdentifier("problemReport.attachLog")
            if attachLog {
                let preview = logPreview
                if preview.isEmpty {
                    Text("No log yet: start a game first and it fills up.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    DisclosureGroup("See the log", isExpanded: $showsLog) {
                        ScrollView {
                            Text(verbatim: preview)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 240)
                    }
                    .font(.subheadline)
                }
            }
        } footer: {
            Text("The log is what the emulator reported recently, with file paths and anything that looks like a key removed. It never holds your keys, BIOS, game files or account details. The email always adds your app version, iOS version, device model and how many games each console has.")
        }
    }

    private var sendSection: some View {
        Section {
            Button(action: send) {
                Label("Write the email", systemImage: "envelope")
                    .font(Theme.display(16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Theme.brand, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .opacity(canSend ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .labelStyle(.titleAndIcon)
            .disabled(!canSend)
            .accessibilityIdentifier("problemReport.send")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if !canSend { Text("Write what happened, or the error message.") }
                Text(String(format: "Opens an email to %@ with this report. Nothing is sent until you press Send.".localized, DeveloperContact.email))
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }

    // MARK: Sending

    private func send() {
        guard canSend else { return }
        noteFocused = false
        let message = ProblemReportMessage(context: context, system: system, game: game, error: error, note: note,
                                           attachLog: attachLog, details: details(), log: log)
        if MFMailComposeViewController.canSendMail() { composing = message } else { fallback = message }
    }

    /// The same message for any app in the share sheet (Messages, Notes, another mail app).
    private func share(_ message: ProblemReportMessage) {
        let presented = message.share
        // The alert is still closing when its button runs; a sheet asked for in the same pass is dropped.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sharing = presented }
    }

    private func details() -> String {
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.size }.first ?? .zero
        return DiagnosticReport.text(library: library, screen: screen)
    }
}
