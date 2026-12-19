import SwiftUI
import UniformTypeIdentifiers

/// The full-screen batch import: pick any number of files, archives or folders, review what was found, then add it all.
struct AddGamesView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(ControllerManager.self) private var pad
    @Environment(\.dismiss) private var dismiss
    @State private var session = ImportSession()
    @State private var password = ""
    @State private var showPicker = false
    @State private var pickFolders = false
    @State private var installProblem: String?
    @State private var installNote: String?
    @State private var showDrive = false

    var body: some View {
        ZStack {
            AuroraBackground(intensity: 0.8)
            VStack(spacing: 0) {
                header
                if session.staged.isEmpty && session.manuals.isEmpty && !session.isScanning {
                    Spacer(minLength: 0)
                    intro
                    Spacer(minLength: 0)
                } else {
                    review
                    footer
                }
            }
        }
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: pickFolders ? [.folder] : [.data, .archive, .applicationBundle],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await session.scan(urls, library: library) }
            }
        }
        .sheet(isPresented: $showDrive) {
            GoogleDriveGamesView { urls in Task { await session.scan(urls, library: library) } }
        }
        .task {
            let queued = app.pendingImports
            app.pendingImports = []
            if !queued.isEmpty { await session.scan(queued, library: library) }
        }
        .onAppear {
            pad.push("add") { command in
                switch command {
                case .back: close()
                case .confirm: if session.staged.isEmpty && session.manuals.isEmpty { pick(folders: false) } else { add() }
                default: break
                }
            }
        }
        .alert("Archive password", isPresented: Binding(get: { session.passwordPrompt != nil }, set: { _ in })) {
            SecureField("Password", text: $password)
            Button("Open") { session.answerPassword(password); password = "" }
                .disabled(password.isEmpty)
            Button("Skip", role: .cancel) { session.answerPassword(nil); password = "" }
        } message: { Text(session.passwordPrompt ?? "") }
        .alert("Some items weren’t installed", isPresented: Binding(get: { installProblem != nil }, set: { if !$0 { installProblem = nil } })) {
            Button("OK") { installProblem = nil; dismiss() }
        } message: { Text(installProblem ?? "") }
        .alert("Installed, but the game is missing", isPresented: Binding(get: { installNote != nil }, set: { if !$0 { installNote = nil } })) {
            Button("OK") { installNote = nil; dismiss() }
        } message: { Text(installNote ?? "") }
        .onDisappear { session.cancelScan(); pad.pop("add") }
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold))
                    .frame(width: 40, height: 40)
                    .glassCard(cornerRadius: 20)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            Spacer()
            // Short enough for a phone's header; it shrinks a little rather than wrap.
            Text("Add games, BIOS & manuals").font(Theme.display(19))
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Color.clear.frame(width: 40, height: 40)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var intro: some View {
        VStack(spacing: 0) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(Theme.brand)
                .padding(.bottom, 14)
            Text("Add as many as you like")
                .font(Theme.display(24)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            Text("Game files, folders or archives (ZIP, 7z, RAR and more). Kestrel Lab identifies each game so you can review it first. BIOS files go to System files, and manuals (PDF, CBZ) go with their game.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 22)
            pickerButtons(prominent: true)
            // The Files route, as one quiet line under the buttons rather than another paragraph above them.
            Label("Or copy games into Files › Kestrel Lab › Import", systemImage: "folder")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
            ForEach(session.problems, id: \.self) { problem in ProblemNote(text: problem).padding(.top, 12) }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
        .frame(maxWidth: 520)
        .glassCard(cornerRadius: 32)
        .padding(.horizontal, 20)
    }

    /// On the intro card the two choices stack full width; in the review footer they sit side by side and stack
    /// only when their labels don't fit (long languages, large text).
    private func pickerButtons(prominent: Bool) -> some View {
        Group {
            if prominent {
                VStack(spacing: 10) { pickerButtonPair(prominent: true) }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { pickerButtonPair(prominent: false) }
                    VStack(spacing: 8) { pickerButtonPair(prominent: false) }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(session.isScanning || session.isCommitting)
    }

    @ViewBuilder private func pickerButtonPair(prominent: Bool) -> some View {
        pickerButton("Choose files", systemImage: "doc.on.doc", prominent: prominent, primary: true) { pick(folders: false) }
        pickerButton("Choose a folder", systemImage: "folder", prominent: prominent, primary: false) { pick(folders: true) }
        pickerButton("Google Drive", systemImage: "externaldrive.badge.icloud", prominent: prominent, primary: false) { showDrive = true }
    }

    private func pickerButton(_ title: String, systemImage: String, prominent: Bool, primary: Bool,
                              action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: prominent ? 16 : 13, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                Text(title.localized).lineLimit(1)
            }
            .font(Theme.display(prominent ? 17 : 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: prominent ? 52 : 40)
            .background {
                if primary { shape.fill(Theme.brand) } else { shape.fill(.white.opacity(0.12)).overlay(shape.strokeBorder(.white.opacity(0.14))) }
            }
            .contentShape(shape)
        }
    }

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let name = session.scanningName {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(name.isEmpty ? "Reading files" : "Reading \(name)").font(.callout).lineLimit(1).truncationMode(.middle)
                    }
                    .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .glassCard(cornerRadius: 16)
                }

                Text(summary.localized).font(Theme.mono(13)).foregroundStyle(.white.opacity(0.75))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 12)], spacing: 12) {
                    ForEach(session.staged) { game in
                        StagedRow(game: game, session: session)
                    }
                }

                if !session.manuals.isEmpty { ManualReviewSection(session: session) }

                ForEach(session.problems, id: \.self) { problem in ProblemNote(text: problem) }

                pickerButtons(prominent: false)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
    }

    private var footer: some View {
        Button(action: add) {
            HStack(spacing: 10) {
                if session.isCommitting { ProgressView().tint(.white) }
                Text(addTitle.localized).font(Theme.display(18))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: 560, minHeight: 56)
            .frame(maxWidth: .infinity)
            .background(Theme.brand, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(canAdd ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!canAdd)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        // A fade rather than a band, so the list doesn't end at a hard line above the button.
        .background(
            LinearGradient(colors: [.clear, Theme.graphite.opacity(0.9)], startPoint: .top, endPoint: .center),
            ignoresSafeAreaEdges: .bottom)
    }

    // MARK: State

    private var canAdd: Bool {
        session.selectedCount + session.readyManualCount > 0 && !session.isScanning && !session.isCommitting
    }

    private var addTitle: String {
        if session.isCommitting { return "Adding" }
        let manuals = session.readyManualCount
        let games: String
        switch session.selectedCount {
        case 0: games = manuals == 0 ? "Nothing selected" : ""
        case 1: games = "Add 1 game"
        default: games = String(format: "Add %lld games".localized, session.selectedCount)
        }
        guard manuals > 0 else { return games }
        let manualText = manuals == 1 ? "1 manual".localized : String(format: "%lld manuals".localized, manuals)
        if games.isEmpty { return String(format: "Add %@".localized, manualText) }
        return games.localized + " · " + manualText
    }

    private var summary: String {
        var parts = [String(format: "%lld found".localized, session.staged.count)]
        if !session.manuals.isEmpty { parts.append(String(format: "%lld manuals".localized, session.manuals.count)) }
        if session.duplicateCount > 0 { parts.append(String(format: "%lld already in library".localized, session.duplicateCount)) }
        if !session.problems.isEmpty { parts.append(String(format: "%lld with problems".localized, session.problems.count)) }
        return parts.joined(separator: " · ")
    }

    private func pick(folders: Bool) {
        pickFolders = folders
        showPicker = true
    }

    private func add() {
        guard canAdd else { return }
        Task {
            _ = await session.commit(into: library)
            // Files copied into Texel › Import in the Files app are removed once they're in the library.
            ImportFolder.removeImported(session.committedSources)
            if !session.commitProblems.isEmpty {
                installProblem = (session.commitProblems + session.commitNotes).joined(separator: "\n\n")
            } else if !session.commitNotes.isEmpty {
                installNote = session.commitNotes.joined(separator: "\n\n")
            } else {
                dismiss()
            }
        }
    }

    private func close() {
        session.discard()
        dismiss()
    }
}

/// One game in the review list: cover, editable title, system and whether to include it.
private struct StagedRow: View {
    let game: StagedGame
    let session: ImportSession
    @State private var pickingSystem = false

    var body: some View {
        HStack(spacing: 12) {
            cover
            VStack(alignment: .leading, spacing: 5) {
                TextField("Title", text: Binding(get: { game.title }, set: { session.setTitle($0, for: game.id) }))
                    .font(Theme.display(16, weight: .semibold))
                    .foregroundStyle(.white)
                    .submitLabel(.done)
                HStack(spacing: 4) {
                    if game.databaseName != nil && !game.isDuplicate {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.v)
                            .accessibilityLabel("Identified from the file's contents")
                    }
                    Text(copyText ?? game.joinsGame.map { String(format: "Another disk for %@".localized, $0) } ?? "\(game.source) · \(game.sizeText)")
                        .foregroundStyle(copyText != nil ? .orange : .white.opacity(0.6))
                        .lineLimit(game.isDuplicate || copyText == nil ? 1 : 2).truncationMode(.middle)
                }
                .font(.caption)
                HStack(spacing: 8) {
                    // The system picker: suggestions for this kind of file first (a guessed game's likeliest console on
                    // top), then every system A–Z, with search.
                    Button {
                        pickingSystem = true
                    } label: {
                        HStack(spacing: 4) {
                            Text(game.system.name)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
                        }
                        .font(Theme.mono(11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(game.system.gradient, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("System: \(game.system.name)")
                    .sheet(isPresented: $pickingSystem) { Group {
                        SystemPickerSheet(current: game.system,
                                          suggested: SystemPickerSheet.suggestions(detected: game.system, choices: game.systemChoices,
                                                                                   fileExtension: game.primary.pathExtension.lowercased())) { system in
                            session.setSystem(system, for: game.id)
                        }
                    }.texelEnvironment() }
                    if game.needsSystemChoice {
                        // The file's header didn't say which console it is for: the console shown is a guess.
                        Text("Check the console")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                            .accessibilityLabel("Kestrel Lab guessed the console. Check it with the system menu.")
                    }
                }
            }
            Spacer(minLength: 0)
            if game.leftOutAsCopy {
                Button("Add anyway") { session.setInclude(true, for: game.id) }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10).frame(minHeight: 44)
                    .background(.white.opacity(0.14), in: Capsule())
            } else {
                includeButton
            }
        }
        .padding(10)
        .glassCard(cornerRadius: 20)
        .opacity(game.isDuplicate ? 0.6 : 1)
    }

    /// What the row says when the game is here already: the same file, or the same game by its name.
    private var copyText: String? {
        if game.isDuplicate { return "Already in your library".localized }
        guard let same = game.sameAs else { return nil }
        return String(format: (same.inLibrary ? "Already in your library as %@" : "Same game as %@ in this list").localized, same.shown)
    }

    private var includeButton: some View {
        Button {
            session.setInclude(!game.include, for: game.id)
        } label: {
            Image(systemName: game.include && !game.isDuplicate ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 26))
                .foregroundStyle(game.include && !game.isDuplicate ? Theme.v : .white.opacity(0.4))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .disabled(game.isDuplicate)
        .accessibilityLabel(game.include ? "Included" : "Not included")
    }

    private var cover: some View {
        ZStack {
            game.system.gradient
            if let image = game.cover {
                Image(uiImage: image).resizable().scaledToFill()
            } else if game.coverState == .searching {
                ProgressView().tint(.white)
            } else {
                Text(game.system.tag).font(Theme.mono(11, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: 62, height: 78)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}
