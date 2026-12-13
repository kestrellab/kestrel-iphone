import SwiftUI
import UniformTypeIdentifiers

/// A game's installed update and DLC, read from where Kestrel Lab installs them for the console's core (not the
/// library's Games folder). Switch, Wii U and 3DS games have them.
struct GameAddOns: Equatable {
    struct Item: Equatable {
        var name: String
        var detail: String?
    }

    /// The game's title ID as the add-ons name it; nil when it can't be read, so nothing can be added.
    var base: UInt64?
    var update: Item?
    var dlc: [Item] = []

    static func supports(_ system: GameSystem) -> Bool {
        system == .nintendoSwitch || system == .wiiu || system == .n3ds
    }

    /// Reads the game's file and the install folders, so call it off the main thread.
    static func read(_ game: Game, file: URL) -> GameAddOns {
        switch game.system {
        case .nintendoSwitch:
            guard let base = SwitchPackage.titleID(of: file).map({ $0 & ~0x1FFF }) else { return GameAddOns() }
            var result = GameAddOns(base: base)
            if let update = SwitchPackage.installedUpdate(forGame: base) {
                result.update = Item(name: "Update installed".localized,
                                     detail: update.name.flatMap(SwitchPackage.version(inName:)).map { versionText("\($0)") })
            }
            let names = SwitchPackage.addOnNames(forGame: base)
            result.dlc = SwitchPackage.installedAddOns(forGame: base).map { addOn in
                let name = names[addOn.titleID]
                return Item(name: SwitchPackage.displayName(ofAddOn: addOn.titleID, fileName: name),
                            detail: name.flatMap(SwitchPackage.version(inName:)).map { versionText("\($0)") })
            }
            return result
        case .wiiu:
            guard let base = WiiUContent.gameTitleID(of: file) else { return GameAddOns() }
            var result = GameAddOns(base: base)
            for item in WiiUContent.installedAddOns(forGame: base) {
                let detail = item.version.map { versionText("\($0)") }
                if item.slot == .update {
                    result.update = Item(name: "Update installed".localized, detail: detail)
                } else {
                    result.dlc.append(Item(name: "DLC".localized, detail: detail))
                }
            }
            return result
        case .n3ds:
            guard let base = N3DSPackage.titleID(of: file) else { return GameAddOns() }
            var result = GameAddOns(base: base)
            if N3DSPackage.installedUpdate(forGame: base) != nil { result.update = Item(name: "Update installed".localized) }
            if N3DSPackage.installedAddOnContent(forGame: base) != nil { result.dlc = [Item(name: "DLC".localized)] }
            return result
        default:
            return GameAddOns()
        }
    }

    private static func versionText(_ number: String) -> String { String(format: "Version %@".localized, "v" + number) }

    /// The line under the game page's Updates and DLC button.
    var summary: String {
        var parts: [String] = []
        if update != nil { parts.append("Update".localized) }
        if !dlc.isEmpty { parts.append(String(format: "%lld DLC".localized, Int64(dlc.count))) }
        return parts.isEmpty ? "None".localized : parts.joined(separator: " · ")
    }
}

/// The sheet behind a game's Updates and DLC button: what is installed, and adding, replacing and removing the update
/// and DLC from files the player already has. Adding installs the same way as Add games; nothing is downloaded.
struct GameAddOnsView: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @State private var state = GameAddOns()
    @State private var loaded = false
    @State private var job = AddOnInstallJob()
    @State private var picking = false
    @State private var pickingSlot: AddOnSlot = .update
    // One dialog per question, on the List: a dialog on a row inside a Section is attached to every row and never shows.
    @State private var confirmReplace = false
    @State private var confirmRemoveUpdate = false
    @State private var confirmRemoveDLC = false
    /// The same questions as focusable rows, for a controller (a confirmation dialog can't be answered with one).
    @State private var padMenu: PadMenu?

    private var removeMessage: String { "The files are deleted from Kestrel Lab. Your saves stay. You can add them again later." }
    private var replaceMessage: String { "The update installed now is deleted, and the one you pick takes its place. Your saves stay." }

    var body: some View {
        NavigationStack {
            List {
                if job.isRunning || job.message != nil { statusSection }
                if !loaded {
                    ProgressView().frame(maxWidth: .infinity)
                } else if state.base != nil {
                    updateSection
                    dlcSection
                } else {
                    Section {
                        Text("Kestrel Lab couldn’t read this game’s title ID, so it can’t tell which updates and DLC belong to it.")
                            .foregroundStyle(.secondary)
                    } footer: { footer }
                }
            }
            .labelStyle(.tealIcon)
            .disabled(job.isRunning)
            .navigationTitle("Updates and DLC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(job.isRunning) }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: game.system == .wiiu ? [.folder, .item] : [.item]) { result in
                switch result {
                case .success(let url): add(url, as: pickingSlot)
                case .failure(let error): if (error as NSError).code != NSUserCancelledError { job.show(error) }
                }
            }
            .confirmationDialog("Replace this game’s update?", isPresented: $confirmReplace, titleVisibility: .visible) {
                Button("Replace") { pick(.update) }
                Button("Cancel", role: .cancel) {}
            } message: { Text(replaceMessage.localized) }
            .confirmationDialog("Remove this game's update?", isPresented: $confirmRemoveUpdate, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { remove(.update) }
                Button("Cancel", role: .cancel) {}
            } message: { Text(removeMessage.localized) }
            .confirmationDialog("Remove this game's DLC?", isPresented: $confirmRemoveDLC, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { remove(.dlc) }
                Button("Cancel", role: .cancel) {}
            } message: { Text(removeMessage.localized) }
            .padMenu($padMenu)
            .padFocusScope("game-add-ons",
                           suspended: picking || confirmReplace || confirmRemoveUpdate || confirmRemoveDLC || job.isRunning,
                           back: { if !job.isRunning { dismiss() } })
        }
        .tint(Theme.v)
        .interactiveDismissDisabled(job.isRunning)
        .task { await refresh() }
    }

    private var statusSection: some View {
        Section {
            if let title = job.title {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(verbatim: title)
                        Spacer()
                        Text(job.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
                    }
                    ProgressView(value: job.fraction)
                    Text("Keep Kestrel Lab open until it finishes.").font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("addOns.progress")
            } else if let message = job.message {
                Label {
                    Text(verbatim: message)
                } icon: {
                    Image(systemName: job.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(job.failed ? Color.orange : Color.green)
                }
                .labelStyle(.titleAndIcon)
                .accessibilityIdentifier("addOns.message")
            }
        }
    }

    private var updateSection: some View {
        Section {
            if let update = state.update {
                installedRow(update)
                Button { confirmReplace = true } label: { Label("Replace update…", systemImage: "arrow.triangle.2.circlepath") }
                    .padRow("addons-replace-update") {
                        padMenu = question("Replace this game’s update?", message: replaceMessage, confirm: "Replace",
                                           destructive: false) { pick(.update) }
                    }
                    .accessibilityIdentifier("addOns.replaceUpdate")
                Button(role: .destructive) { confirmRemoveUpdate = true } label: { Label("Remove update", systemImage: "trash") }
                    .padRow("addons-remove-update") {
                        padMenu = question("Remove this game's update?", message: removeMessage, confirm: "Remove",
                                           destructive: true) { remove(.update) }
                    }
            } else {
                Text("No update installed.").foregroundStyle(.secondary)
                Button { pick(.update) } label: { Label("Add update…", systemImage: "plus.circle") }
                    .padRow("addons-add-update") { pick(.update) }
                    .accessibilityIdentifier("addOns.addUpdate")
            }
        } header: {
            Text("Update")
        }
    }

    private var dlcSection: some View {
        Section {
            if state.dlc.isEmpty {
                Text("No DLC installed.").foregroundStyle(.secondary)
            } else {
                ForEach(Array(state.dlc.enumerated()), id: \.offset) { _, dlc in installedRow(dlc) }
            }
            Button { pick(.dlc) } label: { Label("Add DLC…", systemImage: "plus.circle") }
                .padRow("addons-add-dlc") { pick(.dlc) }
                .accessibilityIdentifier("addOns.addDLC")
            if !state.dlc.isEmpty {
                Button(role: .destructive) { confirmRemoveDLC = true } label: { Label("Remove DLC", systemImage: "trash") }
                    .padRow("addons-remove-dlc") {
                        padMenu = question("Remove this game's DLC?", message: removeMessage, confirm: "Remove",
                                           destructive: true) { remove(.dlc) }
                    }
            }
        } header: {
            Text("DLC")
        } footer: { footer }
    }

    private var footer: some View {
        Text(verbatim: "Pick files you already have in Files. Kestrel Lab installs them for this game; they don’t show up as games in your library.".localized
             + " " + formats.localized)
    }

    /// The formats each console's picker takes, in the words Kestrel Lab uses elsewhere for them.
    private var formats: String {
        switch game.system {
        case .wiiu: "Wii U updates and DLC: a .wua file, or a title folder (code, content and meta, or title.tmd)."
        case .n3ds: "3DS updates and DLC are .cia files. An encrypted one needs your aes_keys.txt in System files."
        default: "Updates and DLC are .nsp or .nsz files."
        }
    }

    private func installedRow(_ item: GameAddOns.Item) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label { Text(verbatim: item.name) } icon: { Image(systemName: "checkmark.circle") }
            if let detail = item.detail { Text(verbatim: detail).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func question(_ title: String, message: String, confirm: String, destructive: Bool,
                          action: @escaping () -> Void) -> PadMenu {
        PadMenu(title: title.localized, message: message.localized, items: [
            PadMenuItem(title: confirm.localized, systemImage: destructive ? "trash" : nil, destructive: destructive, action: action),
            PadMenuItem(title: "Cancel".localized) {},
        ])
    }

    private func pick(_ slot: AddOnSlot) {
        job.clearMessage()
        pickingSlot = slot
        picking = true
    }

    private func add(_ url: URL, as slot: AddOnSlot) {
        guard let base = state.base else { return }
        let system = game.system
        let title = slot == .update ? "Adding update…".localized : "Adding DLC…".localized
        let done = slot == .update ? "Update added.".localized : "DLC added.".localized
        Task {
            await job.run(title) { progress in
                switch system {
                case .wiiu: try WiiUContent.add(picked: url, as: slot, forGame: base, progress: progress)
                case .n3ds: try N3DSPackage.add(picked: url, as: slot, forGame: base, progress: progress)
                default: try SwitchPackage.add(picked: url, as: slot, forGame: base, progress: progress)
                }
                return done
            }
            await refresh()
        }
    }

    private func remove(_ slot: AddOnSlot) {
        guard let base = state.base else { return }
        job.clearMessage()
        switch (game.system, slot) {
        case (.wiiu, _): WiiUContent.remove(slot, forGame: base)
        case (.n3ds, _): N3DSPackage.remove(slot, forGame: base)
        case (_, .update): SwitchPackage.removeUpdate(forGame: base)
        case (_, .dlc): SwitchPackage.removeAddOns(forGame: base)
        }
        Task { await refresh() }
    }

    private func refresh() async {
        let game = game, file = library.fileURL(for: game)
        state = await Task.detached(priority: .userInitiated) { GameAddOns.read(game, file: file) }.value
        loaded = true
    }
}
