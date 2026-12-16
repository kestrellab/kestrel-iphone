import SwiftUI
import UniformTypeIdentifiers

private struct GameSaveExport: Identifiable {
    let file: URL
    var id: URL { file }
}

/// Asks the screen's one file importer for a file. SwiftUI presents only one `.fileImporter` in a view hierarchy (the
/// outermost), so a section with its own importer inside this screen's List never opened: its button did nothing.
typealias SaveFilePick = (_ types: [UTType], _ picked: @escaping (URL) -> Void) -> Void

private struct ExportSavePicker: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

/// Open from the library after play ends so an active core cannot overwrite an imported card.
struct GameSaveFilesView: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @State private var states: [SaveSlot] = []
    @State private var cards: [URL] = []
    @State private var battery: URL?
    @State private var incoming: URL?
    @State private var destination: URL?
    @State private var selecting = false
    @State private var pickTypes: [UTType] = [.item]
    @State private var onPick: ((URL) -> Void)?
    @State private var confirm = false
    @State private var busy = false
    @State private var message: String?
    @State private var export: GameSaveExport?
    /// A memory card's menu as focusable rows, for a controller (PadFocus).
    @State private var padMenu: PadMenu?

    private var support: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }
    private var batteryFile: URL { SaveStateStore.batterySaveURL(for: game.id) }
    private var hasBattery: Bool { [.gb, .gbc, .gba, .nes, .snes, .n64, .pcEngine, .wonderSwan, .virtualBoy, .jaguar, .genesis, .segaCD, .sega32x, .saturn, .nds, .ps1,
                                                       .sg1000, .masterSystem, .gameGear, .colecoVision, .pcfx].contains(game.system) }

    var body: some View {
        NavigationStack {
            List {
                // The Switch and Wii U have no save states; their page opens for Labs' save export and import.
                if game.system != .nintendoSwitch && game.system != .wiiu {
                    Section("Manual save states") {
                        ForEach(states) { slot in
                            Button {
                                Task { await exportState(slot) }
                            } label: {
                                Label("Slot \(slot.index) · \(slot.date.formatted(date: .abbreviated, time: .shortened))", systemImage: "square.and.arrow.up")
                            }
                            .padRow("state-\(slot.id)") { Task { await exportState(slot) } }
                        }
                        Button("Import into a new slot") { choose(nil) }
                            .padRow("state-import") { choose(nil) }
                    }
                }
                if KestrelLabs.saveTransfer && ConsoleSaveTransfer.systems.contains(game.system) {
                    ConsoleSaveTransferSection(game: game, exportFile: presentExport, pickFile: pick)
                }
                if game.system == .gamecube { GameCubeSaveSection(game: game, exportFile: presentExport, pickFile: pick) }
                if game.system == .n3ds { N3DSSaveSection(game: game, exportFile: presentExport, pickFile: pick) }
                if hasBattery {
                    Section(game.system == .ps1 ? "PlayStation memory card" : "In-game save") {
                        if let battery {
                            Button("Export to Files") { export = GameSaveExport(file: battery) }
                                .padRow("battery-export") { export = GameSaveExport(file: battery) }
                        }
                        Button("Import from Files") { choose(batteryFile) }
                            .padRow("battery-import") { choose(batteryFile) }
                    }
                }
                if game.system == .ps2 || game.system == .dreamcast {
                    Section(game.system == .ps2 ? "PS2 memory cards" : "Dreamcast VMUs") {
                        if cards.isEmpty { Text("Start the game to create its memory cards.").foregroundStyle(.secondary) }
                        ForEach(cards, id: \.self) { card in
                            Menu(card.lastPathComponent) {
                                Button("Export to Files") { export = GameSaveExport(file: card) }
                                Button("Import into this card") { choose(card) }
                            }
                            .padRow("card-\(card.lastPathComponent)") {
                                padMenu = PadMenu(title: card.lastPathComponent, items: [
                                    PadMenuItem(title: "Export to Files".localized) { export = GameSaveExport(file: card) },
                                    PadMenuItem(title: "Import into this card".localized) { choose(card) },
                                ])
                            }
                        }
                    }
                }
                if let message { Text(message.localized).font(.footnote) }
                if busy { ProgressView() }
            }
            .labelStyle(.tealIcon)
            .disabled(busy)
            .navigationTitle("Save files")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .padMenu($padMenu)
            // Each row is reachable with a controller; the Files pickers and dialogs need touch.
            .padFocusScope("save-files", suspended: selecting || confirm || export != nil || busy, back: { dismiss() })
            .task { refresh() }
            .fileImporter(isPresented: $selecting, allowedContentTypes: pickTypes) { result in
                let picked = onPick
                onPick = nil
                do {
                    picked?(try result.get())
                } catch { if (error as NSError).code != NSUserCancelledError { message = error.localizedDescription } }
            }
            .confirmationDialog("Replace this game's saved data?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Replace", role: .destructive) { Task { await importFile() } }
                Button("Cancel", role: .cancel) { incoming = nil }
            }
            .sheet(item: $export, onDismiss: clearExport) { item in Group { ExportSavePicker(file: item.file) }.texelEnvironment() }
            .onDisappear { if export == nil { clearExport() } }
        }
        // Teal on every control, even after a trait change (a screenshot) redraws the sheet.
        .tint(Theme.v)
    }

    private func choose(_ file: URL?) {
        destination = file
        incoming = nil
        pick([.item]) { url in
            incoming = url
            if let destination, FileManager.default.fileExists(atPath: destination.path) { confirm = true }
            else { Task { await importFile() } }
        }
    }

    private func pick(_ types: [UTType], _ picked: @escaping (URL) -> Void) {
        pickTypes = types
        onPick = picked
        selecting = true
    }

    private func refresh() {
        states = SaveStateStore.slots(for: game.id)
        let fm = FileManager.default
        battery = fm.fileExists(atPath: batteryFile.path) ? batteryFile : nil
        let root = game.system == .ps2 ? GameMemoryCards.ps2Directory(for: game.id, support: support)
            : support.appendingPathComponent("MemoryCards/Dreamcast/" + game.id.uuidString)
        cards = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { ["ps2", "mcd", "bin"].contains($0.pathExtension.lowercased()) && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    @State private var exportFolder: URL?
    private func clearExport() {
        if let exportFolder { try? FileManager.default.removeItem(at: exportFolder); self.exportFolder = nil }
    }

    private func presentExport(_ file: URL, _ folder: URL) {
        clearExport()
        exportFolder = folder
        export = GameSaveExport(file: file)
    }

    private func exportState(_ slot: SaveSlot) async {
        busy = true
        defer { busy = false }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            let file = try await Task.detached(priority: .userInitiated) {
                guard let bytes = SaveStateStore.read(slot), !bytes.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                let file = folder.appendingPathComponent(slot.id + ".state")
                try bytes.write(to: file, options: .atomic)
                return file
            }.value
            presentExport(file, folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            message = error.localizedDescription
        }
    }

    private func importFile() async {
        guard let source = incoming else { return }
        incoming = nil
        let target = destination
        let system = game.system
        let gameID = game.id
        busy = true
        defer { busy = false }
        do {
            try await Task.detached(priority: .userInitiated) {
                let accessed = source.startAccessingSecurityScopedResource()
                defer { if accessed { source.stopAccessingSecurityScopedResource() } }
                try NSFileCoordinator().coordinateReading(source) { url in
                    let fm = FileManager.default
                    let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard info.isRegularFile == true, let count = info.fileSize, count > 0 else { throw CocoaError(.fileReadCorruptFile) }
                    if let target {
                        let old = try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize
                        guard count <= 128 << 20, old == nil || count == old, system != .ps1 || count == 128 << 10 else { throw CocoaError(.fileReadCorruptFile) }
                        try Data(contentsOf: url, options: .mappedIfSafe).write(to: target, options: .atomic)
                    } else {
                        guard url.pathExtension.lowercased() == "state", count <= 1024 << 20 else { throw CocoaError(.fileReadCorruptFile) }
                        let dir = SaveStateStore.directory(for: gameID)
                        let next = (SaveStateStore.slots(for: gameID).map(\.index).max() ?? 0) + 1
                        let temp = dir.appendingPathComponent(UUID().uuidString)
                        defer { try? fm.removeItem(at: temp) }
                        try fm.copyItem(at: url, to: temp)
                        try fm.moveItem(at: temp, to: dir.appendingPathComponent("manual-\(next).state"))
                    }
                }
            }.value
            message = "Save imported."
            refresh()
        } catch { message = error.localizedDescription }
    }
}

private struct GameCubeSaveSection: View {
    let game: Game
    let exportFile: (URL, URL) -> Void
    let pickFile: SaveFilePick
    @Environment(LibraryStore.self) private var library
    @State private var store: GameCubeSaveFiles?
    @State private var entries: [GameCubeSaveFiles.Entry] = []
    @State private var region = GameCubeSaveFiles.Region.usa
    @State private var slot = GameCubeSaveFiles.Slot.a
    @State private var pending: GameCubeSaveFiles.Import?
    @State private var confirm = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Section("GameCube memory card") {
            if let store {
                ForEach(entries) { entry in
                    Button {
                        Task { await exportSave(entry, from: store) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(entry.name)
                                Text(entry.location.label.localized).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "square.and.arrow.up")
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Export \(entry.name), \(entry.location.label)")
                    .padRow("gc-\(entry.id)") { Task { await exportSave(entry, from: store) } }
                }
                if entries.isEmpty { Text("No memory card saves for this game yet.").foregroundStyle(.secondary) }
                if store.title.region == nil {
                    Picker("Card region", selection: $region) {
                        ForEach(GameCubeSaveFiles.Region.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .padPicker("gc-region", selection: $region, values: Array(GameCubeSaveFiles.Region.allCases))
                }
                Picker("Import destination", selection: $slot) {
                    ForEach(GameCubeSaveFiles.Slot.allCases, id: \.self) { Text($0.rawValue.localized).tag($0) }
                }
                .pickerStyle(.segmented)
                .padPicker("gc-slot", selection: $slot, values: Array(GameCubeSaveFiles.Slot.allCases))
                Button {
                    importGCI(into: store)
                } label: {
                    Text("Import .gci from Files")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .padRow("gc-import") { importGCI(into: store) }
                .padSuspended(confirm)
            }
            if busy { ProgressView() }
            if let message { Text(message.localized).font(.footnote) }
        }
        .disabled(busy)
        .task {
            let disc = library.fileURL(for: game)
            let support = URL.applicationSupportDirectory
            guard let match = await Task.detached(priority: .userInitiated, operation: {
                GameCubeSaveFiles(disc: disc, support: support)
            }).value else {
                message = "The GameCube title ID could not be read from this disc."
                return
            }
            store = match
            await reload(match)
            let found = Set(entries.map { $0.location.region })
            region = match.title.region ?? (found.count == 1 ? found.first : nil) ?? match.suggestedRegion
        }
        .confirmationDialog("Replace this GameCube save?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Replace saved data", role: .destructive) {
                if let pending, let store { Task { await install(pending, in: store, replacing: true) } }
                pending = nil
            }
            Button("Cancel", role: .cancel) { pending = nil }
        }
    }

    private func importGCI(into store: GameCubeSaveFiles) {
        pending = nil
        message = nil
        // Any file: a .gci from another app may not carry a type iOS knows. prepare() checks it.
        pickFile([.item]) { url in Task { await prepare(url, for: store) } }
    }

    private func reload(_ store: GameCubeSaveFiles) async {
        do { entries = try await Task.detached(priority: .userInitiated) { try store.entries() }.value }
        catch { message = error.localizedDescription }
    }

    private func prepare(_ url: URL, for store: GameCubeSaveFiles) async {
        let location = GameCubeSaveFiles.Location(region: region, slot: slot)
        busy = true
        defer { busy = false }
        do {
            let item = try await Task.detached(priority: .userInitiated) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                var staged: GameCubeSaveFiles.Import?
                try NSFileCoordinator().coordinateReading(url) { staged = try store.prepare($0, into: location) }
                guard let staged else { throw CocoaError(.fileReadCorruptFile) }
                return staged
            }.value
            if item.replacesSave { pending = item; confirm = true }
            else { await install(item, in: store, replacing: false) }
        } catch { message = error.localizedDescription }
    }

    private func install(_ item: GameCubeSaveFiles.Import, in store: GameCubeSaveFiles, replacing: Bool) async {
        busy = true
        defer { busy = false }
        do {
            try await Task.detached(priority: .userInitiated) { try store.install(item, replacing: replacing) }.value
            message = "GameCube save imported."
            await reload(store)
        } catch { message = error.localizedDescription }
    }

    private func exportSave(_ entry: GameCubeSaveFiles.Entry, from store: GameCubeSaveFiles) async {
        busy = true
        defer { busy = false }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            let file = try await Task.detached(priority: .userInitiated) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                return try store.export(entry, into: folder)
            }.value
            exportFile(file, folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            message = error.localizedDescription
        }
    }

}

private extension NSFileCoordinator {
    func coordinateReading(_ url: URL, operation: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var operationError: Error?
        coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { coordinated in
            do { try operation(coordinated) } catch { operationError = error }
        }
        if let error = coordinationError ?? operationError as NSError? { throw error }
    }
}

/// A 3DS game's own save (the save archive in the 3DS core's virtual SD card), exported and imported as a folder of
/// save files: the layout Checkpoint and JKSM use on a 3DS, so saves move between Texel, a 3DS and other emulators.
/// Also says whether an update is installed for the game.
/// Kestrel Labs: a Switch, Wii, Wii U, PSP or Vita game's save as a zip in Files (`ConsoleSaveTransfer`).
private struct ConsoleSaveTransferSection: View {
    let game: Game
    let exportFile: (URL, URL) -> Void
    let pickFile: SaveFilePick
    @Environment(LibraryStore.self) private var library
    @State private var target: ConsoleSaveTransfer.Target?
    @State private var checked = false
    @State private var saveCount = 0
    @State private var incoming: URL?
    @State private var confirm = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Section {
            if let target {
                if saveCount > 0 {
                    Button("Export to Files") { Task { await export(target) } }
                        .padRow("console-export") { Task { await export(target) } }
                } else {
                    Text("No save yet. Play the game and save in it first.").foregroundStyle(.secondary)
                }
                Button("Import from Files") { choose() }
                    .padRow("console-import") { choose() }
                    .padSuspended(confirm)
            } else if checked {
                Text("Kestrel Lab couldn’t read this game’s title ID.").foregroundStyle(.secondary)
            }
            if busy { ProgressView() }
            if let message { Text(message.localized).font(.footnote) }
        } header: {
            Text("Console save")
        } footer: {
            Text(verbatim: footer)
        }
        .disabled(busy)
        .task { await refresh() }
        .confirmationDialog("Replace this game's saved data?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Replace", role: .destructive) { Task { await importSave() } }
            Button("Cancel", role: .cancel) { incoming = nil }
        } message: {
            Text("A copy of the save it replaces goes to Save Backups first.")
        }
    }

    private var footer: String {
        var text = "A zip of this game's save, to move it to another device or keep a copy. Importing takes only this game's save (it checks the title ID).".localized
        if let target { text += " " + String(format: "Title ID: %@.".localized, target.titleID) }
        if game.system == .nintendoSwitch { text += " " + "Start a Switch game once and save in it before importing its save.".localized }
        if game.system == .wiiu && target == nil {
            text += " " + "Kestrel Lab reads a Wii U title ID from an unpacked game's meta folder or from the file name, as in [0005000010145C00].".localized
        }
        return text
    }

    private func refresh() async {
        let file = library.fileURL(for: game)
        let system = game.system, title = game.displayTitle
        let found = await Task.detached(priority: .userInitiated) { () -> (ConsoleSaveTransfer.Target?, Int) in
            let target = ConsoleSaveTransfer.target(system: system, file: file, title: title)
            return (target, target.map { ConsoleSaveTransfer.saves(of: $0).count } ?? 0)
        }.value
        target = found.0
        saveCount = found.1
        checked = true
    }

    private func export(_ target: ConsoleSaveTransfer.Target) async {
        busy = true
        defer { busy = false }
        do {
            let result = try await Task.detached(priority: .userInitiated) { try ConsoleSaveTransfer.export(target) }.value
            exportFile(result.file, result.folder)
        } catch { message = error.localizedDescription }
    }

    private func choose() {
        pickFile([.zip, .folder]) { url in
            incoming = url
            if saveCount > 0 { confirm = true } else { Task { await importSave() } }
        }
    }

    private func importSave() async {
        guard let source = incoming, let target else { return }
        incoming = nil
        busy = true
        defer { busy = false }
        do {
            let result = try await Task.detached(priority: .userInitiated) { () throws -> (count: Int, backup: URL?) in
                let accessed = source.startAccessingSecurityScopedResource()
                defer { if accessed { source.stopAccessingSecurityScopedResource() } }
                var result: (count: Int, backup: URL?) = (0, nil)
                try NSFileCoordinator().coordinateReading(source) { url in
                    result = try ConsoleSaveTransfer.importSaves(from: url, into: target)
                }
                return result
            }.value
            message = result.backup == nil ? "Save imported." : "Save imported. The save it replaced is in Save Backups."
            await refresh()
        } catch { message = error.localizedDescription }
    }
}

private struct N3DSSaveSection: View {
    let game: Game
    let exportFile: (URL, URL) -> Void
    let pickFile: SaveFilePick
    @Environment(LibraryStore.self) private var library
    @State private var titleID: UInt64?
    @State private var hasSave = false
    @State private var hasUpdate = false
    @State private var hasExtData = false
    @State private var importingExtData = false
    @State private var incoming: URL?
    @State private var confirm = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Section {
            if let titleID {
                if hasSave {
                    Button("Export to Files") { export(titleID) }
                        .padRow("3ds-export") { export(titleID) }
                } else {
                    Text("No save yet. Play the game and save in it first.").foregroundStyle(.secondary)
                }
                Button("Import from Files") { importingExtData = false; chooseSave() }
                    .padRow("3ds-import") { importingExtData = false; chooseSave() }
                    .padSuspended(confirm)
                if hasExtData {
                    Button("Export extra data") { exportExtData(titleID) }
                        .padRow("3ds-export-extra") { exportExtData(titleID) }
                    Button("Import extra data") { importingExtData = true; chooseSave() }
                        .padRow("3ds-import-extra") { importingExtData = true; chooseSave() }
                }
                if hasUpdate {
                    Label("Update installed", systemImage: "checkmark.circle").labelStyle(.titleAndIcon).foregroundStyle(.secondary)
                }
            } else {
                Text("Kestrel Lab couldn’t read this game’s title ID.").foregroundStyle(.secondary)
            }
            if busy { ProgressView() }
            if let message { Text(message.localized).font(.footnote) }
        } header: {
            Text("Nintendo 3DS save")
        } footer: {
            Text("A folder of save files, as Checkpoint and JKSM make on a 3DS. Some games also keep extra data (shared progress, downloads), which moves the same way. Add an update or DLC (.cia) the same way you add a game.")
        }
        .disabled(busy)
        .task { refresh() }
        .confirmationDialog("Replace this game's saved data?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Replace", role: .destructive) { Task { await importSave() } }
            Button("Cancel", role: .cancel) { incoming = nil }
        }
    }

    private func chooseSave() {
        pickFile([.folder, .item]) { url in
            incoming = url
            if hasSave || importingExtData { confirm = true } else { Task { await importSave() } }
        }
    }

    private func refresh() {
        let id = titleID ?? N3DSPackage.titleID(of: library.fileURL(for: game))
        titleID = id
        hasSave = id.map { N3DSPackage.hasSave(forGame: $0) } ?? false
        hasUpdate = id.flatMap { N3DSPackage.installedUpdate(forGame: $0) } != nil
        hasExtData = id.flatMap { N3DSPackage.extDataFolder(forGame: $0, gameFile: library.fileURL(for: game)) } != nil
    }

    private func exportExtData(_ id: UInt64) {
        do {
            let folder = try N3DSPackage.exportExtData(forGame: id, gameFile: library.fileURL(for: game), named: game.title)
            exportFile(folder, folder.deletingLastPathComponent())
        } catch { message = error.localizedDescription }
    }

    private func export(_ id: UInt64) {
        do {
            let folder = try N3DSPackage.exportSave(forGame: id, named: game.title)
            exportFile(folder, folder.deletingLastPathComponent())
        } catch { message = error.localizedDescription }
    }

    private func importSave() async {
        guard let source = incoming, let titleID else { return }
        incoming = nil
        let extData = importingExtData
        let gameFile = library.fileURL(for: game)
        busy = true
        defer { busy = false }
        do {
            try await Task.detached(priority: .userInitiated) {
                let accessed = source.startAccessingSecurityScopedResource()
                defer { if accessed { source.stopAccessingSecurityScopedResource() } }
                try NSFileCoordinator().coordinateReading(source) { url in
                    if extData {
                        try N3DSPackage.importExtData(from: url, forGame: titleID, gameFile: gameFile)
                    } else {
                        try N3DSPackage.importSave(from: url, forGame: titleID)
                    }
                }
            }.value
            message = extData ? "Extra data imported." : "Save imported."
            refresh()
        } catch { message = error.localizedDescription }
    }
}
