import Foundation
import Observation
import UIKit
import ZIPFoundation

/// A game that has been unpacked and identified but not yet added to the library.
/// A Switch DLC's own title ID and the game it belongs to.
struct SwitchAddOn: Equatable, Sendable {
    let id: UInt64
    let base: UInt64
}

struct StagedGame: Identifiable {
    enum CoverState { case searching, found, none }

    let id = UUID()
    var title: String
    /// The file's name without extension, kept for cover matching.
    let originalName: String
    var system: GameSystem
    let primary: URL
    let extras: [URL]
    /// For directory-based games, `primary` is the launch file inside the folder.
    var root: URL?
    let sizeBytes: Int64
    /// The archive or file the game came from.
    let source: String
    var isDuplicate: Bool
    var include: Bool
    /// The game this one is another copy of by its name (SameGame): it is left out unless the player adds it anyway.
    var sameAs: SameGame.Index.Match?
    /// The player said whether to include it, so a name found later doesn't change that.
    var includeChosen = false
    /// The game's name in the libretro database when its checksum or disc serial was recognised.
    var databaseName: String?
    var separateDiscNumber: Int?
    /// More disks of a computer game that is in the library or further up the list: that game's title. Added, they join
    /// it instead of becoming a game of their own (FloppyDiskSet).
    var joinsGame: String?
    var coverState: CoverState = .searching
    var coverData: Data?
    var cover: UIImage?
    /// A Switch update rather than a game: the title ID of the game it installs into. Added, it goes where the
    /// Switch core looks for updates instead of into the library.
    var switchUpdateFor: UInt64?
    /// Switch add-on content (DLC): the DLC's own title ID and the game it belongs to. Added, it goes into the Switch
    /// core's DLC list for that game instead of into the library.
    var switchAddOn: SwitchAddOn?
    /// A 3DS update or DLC (.cia) rather than a game: the title ID of the game it belongs to. Added, it is installed
    /// into the 3DS core's virtual SD card instead of going into the library.
    var n3dsPackageFor: UInt64?
    /// When the file's header didn't say which console it is for: every console whose engine opens this kind of file,
    /// the likeliest (`system`) first. The review list asks the player to pick one. Empty when the importer was sure.
    var systemChoices: [GameSystem] = []
    /// The player picked the console for a game the importer had to guess.
    var systemConfirmed = false

    /// The importer guessed the console and the player hasn't confirmed it yet.
    /// Left out because its game is already here; the review list offers to add it anyway.
    var leftOutAsCopy: Bool { !isDuplicate && sameAs != nil && !include }

    /// A game, not an update or add-on for one, or another disk of one.
    var isOwnGame: Bool { !isDuplicate && joinsGame == nil && switchUpdateFor == nil && switchAddOn == nil && n3dsPackageFor == nil }

    var needsSystemChoice: Bool { !systemChoices.isEmpty && !systemConfirmed }

    var sizeText: String { ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file) }

    func titleIncludingDisc(_ base: String) -> String {
        guard let separateDiscNumber else { return base }
        let stem = base.replacingOccurrences(of: #"(?i)[\s_.·-]*(?:disc|disk)\s*0*\d+$"#, with: "", options: .regularExpression)
        return stem.isEmpty ? String(format: "Disc %lld".localized, separateDiscNumber)
            : String(format: "%@ · Disc %lld".localized, stem, separateDiscNumber)
    }
}

/// One batch import: scan any number of files, archives and folders, review the result, then commit it.
@Observable
final class ImportSession {
    private(set) var staged: [StagedGame] = []
    /// Problems and notes for the review list (also written by the manual and BIOS handling in ManualImport.swift).
    var problems: [String] = []
    /// Game manuals picked alongside the games (ManualImport.swift).
    var manuals: [StagedManual] = []
    private(set) var scanningName: String?
    private(set) var passwordPrompt: String?
    @ObservationIgnored private var passwordReply: CheckedContinuation<String?, Never>?
    @ObservationIgnored private var cancelled = false

    @MainActor func answerPassword(_ value: String?) {
        passwordPrompt = nil
        let reply = passwordReply
        passwordReply = nil
        reply?.resume(returning: value)
    }

    @MainActor func cancelScan() {
        cancelled = true
        answerPassword(nil)
    }

    /// The library's games by name, and the games still being recognised from their contents.
    @ObservationIgnored private var libraryNames = SameGame.Index()
    @ObservationIgnored private var recognising: Set<StagedGame.ID> = []
    @ObservationIgnored private var namesWorkedOut: [String: SameGame.Name] = [:]
    @ObservationIgnored private var nameCheckWaiting = false

    private(set) var isCommitting = false
    /// What the last commit couldn't install (3DS updates and DLC), for the caller to show.
    private(set) var commitProblems: [String] = []
    /// Things the player should know after a commit that worked, such as an update whose game isn't in the library.
    private(set) var commitNotes: [String] = []
    /// The source names (files or archives) of what the last commit added, so a caller can tidy them away.
    private(set) var committedSources: Set<String> = []

    @ObservationIgnored let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("import-" + UUID().uuidString, isDirectory: true)

    var isScanning: Bool { scanningName != nil }
    var selectedCount: Int { staged.filter { $0.include && !$0.isDuplicate }.count }
    var duplicateCount: Int { staged.filter { $0.isDuplicate || ($0.leftOutAsCopy && $0.sameAs?.inLibrary == true) }.count }

    /// A file or disc ready to stage: a main file plus any track files it owns.
    private struct Unit {
        var primary: URL
        var extras: [URL] = []
        var problem: String?
        /// The game's folder when the game is a folder rather than a file.
        var root: URL?
        /// A game manual (ManualImport), not a game.
        var isManual = false
        var name: String { (root ?? primary).lastPathComponent }
    }

    private struct Staged {
        var needsPassword = false
        var games: [StagedGame] = []
        var problems: [String] = []
    }

    // MARK: Editing the review list

    func setInclude(_ include: Bool, for id: StagedGame.ID) {
        guard let index = staged.firstIndex(where: { $0.id == id }) else { return }
        staged[index].include = include
        staged[index].includeChosen = true
    }

    func setTitle(_ title: String, for id: StagedGame.ID) {
        guard let index = staged.firstIndex(where: { $0.id == id }) else { return }
        staged[index].title = title
    }

    func setSystem(_ system: GameSystem, for id: StagedGame.ID) {
        guard let index = staged.firstIndex(where: { $0.id == id }) else { return }
        staged[index].systemConfirmed = true
        guard staged[index].system != system else { return }
        staged[index].system = system
        staged[index].joinsGame = nil
        staged[index].databaseName = nil
        checkNamesSoon()
        staged[index].coverState = .searching
        staged[index].cover = nil
        staged[index].coverData = nil
        findCover(for: id)
    }

    // MARK: Scan

    @MainActor
    func scan(_ urls: [URL], library: LibraryStore) async {
        guard scanningName == nil else { return }
        cancelled = false
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        scanningName = ""
        let expanded = await Task.detached { Self.expand(urls) }.value
        let manualFiles = expanded.filter(\.isManual).map(\.primary)
        let units = expanded.filter { !$0.isManual }
        // A seed picked on its own (the game was added earlier) goes into seeddb.bin in expand(); say so.
        let seedsOnly = !urls.isEmpty && urls.allSatisfy {
            N3DSSeeds.singleSeedTitleID($0) != nil || $0.lastPathComponent.lowercased() == "seeddb.bin"
        }
        if units.isEmpty && seedsOnly {
            problems.append("Seed added. Open the 3DS game and press Play again.".localized)
        } else if units.isEmpty && manualFiles.isEmpty && !urls.isEmpty {
            problems.append("No game files or archives were found in what you picked.".localized)
        }

        var candidates: [StagedGame] = []
        for unit in units {
            if cancelled { break }
            scanningName = unit.name
            let folder = scratch.appendingPathComponent(UUID().uuidString, isDirectory: true)
            var password = ""
            var result: Staged
            repeat {
                let attempt = password
                result = await Task.detached(priority: .userInitiated) { Self.stage(unit, into: folder, password: attempt) }.value
                if result.needsPassword {
                    try? FileManager.default.removeItem(at: folder)
                    if cancelled { break }
                    let reply: String? = await withCheckedContinuation { continuation in
                        passwordReply = continuation
                        passwordPrompt = attempt.isEmpty ? unit.name : String(format: "Try another password for %@".localized, unit.name)
                    }
                    guard let reply else { break }
                    password = reply
                }
            } while result.needsPassword
            if cancelled {
                try? FileManager.default.removeItem(at: folder)
                break
            }
            problems.append(contentsOf: result.problems)
            candidates.append(contentsOf: result.games)
        }
        libraryNames = Self.names(of: library)
        let batch = candidates
        let root = scratch
        let games = await Task.detached { FloppyDiskSet.combine(GameCubeDiscSet.combine(batch, in: root), in: root) }.value
        for var game in games {
            // Cartridge dumps in shared formats (.bin, .rom): a checksum match in a console's No-Intro list beats the
            // header guess, and settles a guess the importer would otherwise ask about.
            let ext = game.primary.pathExtension.lowercased()
            if game.root == nil, ["bin", "rom"].contains(ext), game.sizeBytes <= 16 << 20,
               ![.ps1, .ps2, .segaCD, .saturn, .vita, .dreamcast].contains(game.system) {
                let matches = await GameIdentifier.shared.consoles(matching: game.primary, among: RomIdentifier.systems(opening: ext))
                if let match = matches.first(where: { $0.system == game.system }) ?? matches.first {
                    game.system = match.system
                    game.systemChoices = []
                }
            }
            let disc = game.system == .gamecube ? GameCubeDiscHeader(game.primary) : nil
            let baseTitle = game.title
            if let disc, disc.number > 0 || game.originalName.range(of: #"(?i)\b(?:disc|disk)[\s_-]*\d+\b"#, options: .regularExpression) != nil {
                game.separateDiscNumber = disc.number + 1
                game.title = game.titleIncludingDisc(baseTitle)
            }
            func matches(_ title: String, _ system: GameSystem, _ size: Int64, _ file: @autoclosure () -> URL) -> Bool {
                guard system == game.system, size == game.sizeBytes, title == game.title || title == baseTitle else { return false }
                if let disc, let existing = GameCubeDiscHeader(file()) {
                    return disc.gameID == existing.gameID && disc.revision == existing.revision && disc.number == existing.number
                }
                return true
            }
            var known = library.games.contains { matches($0.title, $0.system, $0.sizeBytes, library.fileURL(for: $0)) }
                || staged.contains { matches($0.title, $0.system, $0.sizeBytes, $0.primary) }
            // The sides and disks of one computer game share a title and a size, so those can't tell them apart: the
            // names do. A disk whose game is already here joins it.
            if game.root == nil {
                let holders = Self.diskHolders(in: library)
                    + staged.filter { $0.root == nil && !$0.isDuplicate }.map { FloppyDiskSet.Holder(id: $0.id, title: $0.title, system: $0.system, file: $0.primary) }
                switch FloppyDiskSet.fit(game.primary, system: game.system, among: holders) {
                case .notADisk: break
                case .alone: known = false
                case .present: known = true
                case .joins(let holder):
                    known = false
                    game.joinsGame = holder.title
                }
            }
            game.isDuplicate = known
            game.include = !known
            staged.append(game)
            checkNamesSoon()
            if !known && game.switchUpdateFor == nil && game.switchAddOn == nil { findCover(for: game.id) } else { setCoverState(.none, for: game.id) }
        }
        checkNames()
        // Manuals, matched against the library and every game in the review list (ManualImport).
        rematchManuals(library: library)
        if !manualFiles.isEmpty && !cancelled { await stageManuals(manualFiles, library: library) }
        scanningName = nil
    }

    // MARK: The same game under another name

    @MainActor
    private static func names(of library: LibraryStore) -> SameGame.Index {
        var index = SameGame.Index()
        for game in library.games where !game.isDemo {
            let disc = game.system == .gamecube ? GameCubeDiscHeader(library.fileURL(for: game)).map { $0.number + 1 } : nil
            let full = game.originalName ?? URL(fileURLWithPath: game.fileName).deletingPathExtension().lastPathComponent
            index.add(SameGame.name(title: game.title, custom: game.customTitle, full: full, disc: disc),
                      system: game.system.rawValue, shown: game.displayTitle, inLibrary: true)
        }
        return index
    }

    /// Looks for every game of the review list in the library and further up the list, by name. Run again when a game is
    /// recognised or its console changes. What the player chose to include or leave out stays so.
    private func checkNames() {
        var earlier = SameGame.Index()
        for index in staged.indices where staged[index].isOwnGame {
            let game = staged[index]
            let full = game.databaseName ?? game.originalName
            let key = "\(game.title)\n\(full)\n\(game.separateDiscNumber ?? 0)"
            let name = namesWorkedOut[key] ?? SameGame.name(title: game.title, full: full, disc: game.separateDiscNumber)
            namesWorkedOut[key] = name
            let match = libraryNames.find(name, system: game.system.rawValue) ?? earlier.find(name, system: game.system.rawValue)
            if match != game.sameAs { staged[index].sameAs = match }
            if !game.includeChosen, game.include != (match == nil) { staged[index].include = match == nil }
            if staged[index].include { earlier.add(name, system: game.system.rawValue, shown: game.title, inLibrary: false) }
        }
    }

    /// Games are recognised one after another, hundreds in a big import: one look at the list serves several.
    private func checkNamesSoon() {
        guard !nameCheckWaiting else { return }
        nameCheckWaiting = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            nameCheckWaiting = false
            checkNames()
        }
    }

    /// The library's computer games, which a disk added later may belong to.
    @MainActor
    private static func diskHolders(in library: LibraryStore) -> [FloppyDiskSet.Holder] {
        library.games.filter { $0.system.isComputer && !$0.isDemo }
            .map { FloppyDiskSet.Holder(id: $0.id, title: $0.displayTitle, system: $0.system, file: library.fileURL(for: $0)) }
    }

    /// Flattens folders into files, keeps game folders whole and lets each .cue claim the track files it names.
    private static func expand(_ urls: [URL]) -> [Unit] {
        let fm = FileManager.default
        var files: [URL] = []
        var folders: [Unit] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                collect(in: url, files: &files, folders: &folders)
            } else if url.lastPathComponent.lowercased() == "eboot.bin",
                      VitaContent.inFolder(url.deletingLastPathComponent()) != nil {
                folders.append(Unit(primary: url, root: url.deletingLastPathComponent()))
            } else {
                files.append(url)
            }
        }
        // 3DS seeds that come with a game ("00040000001BEF00.dat" next to an eShop .cia, or a seeddb.bin) go into
        // Texel's seeddb.bin, where decryption looks for them; they aren't games.
        files.removeAll { url in
            guard N3DSSeeds.singleSeedTitleID(url) != nil || url.lastPathComponent.lowercased() == "seeddb.bin" else { return false }
            _ = try? N3DSSeeds.add(from: url, to: SystemFile.n3dsSeedsFile)
            return true
        }
        // A lone .ncz is one part of a compressed Switch game, not a game; say so instead of skipping it silently.
        let parts = files.filter { $0.pathExtension.lowercased() == SwitchCompressed.partExtension }
            .map { Unit(primary: $0, problem: compressedSwitchPartMessage($0.lastPathComponent)) }
        // Game manuals go to the manual list; BIOS files with a known name are installed in System files (BIOSDrop).
        let manuals = files.filter(ManualMatcher.isManual).map { Unit(primary: $0, isManual: true) }
        files.removeAll(where: ManualMatcher.isManual)
        var installed: [Unit] = []
        files.removeAll { url in
            guard let note = BIOSDrop.install(url) else { return false }
            installed.append(Unit(primary: url, problem: note))
            return true
        }
        return installed + manuals + folders + parts + group(files).filter {
            RomIdentifier.isRom($0.primary) || SwitchCompressed.isContainer($0.primary) || ArchiveKind.detect($0.primary) != nil
        }
    }

    static func compressedSwitchPartMessage(_ source: String) -> String {
        String(format: "%@: an .ncz file is only one part of a compressed Switch game. Import the whole game as .nsz or .xcz.".localized, source)
    }

    /// Why an archive gave no games, naming what it held.
    static func nothingPlayable(in files: [URL], source: String) -> String {
        let extensions = files.map { $0.pathExtension.lowercased() }
        if extensions.contains(SwitchCompressed.partExtension) { return compressedSwitchPartMessage(source) }
        if files.isEmpty { return String(format: "%@: the archive has no files in it.".localized, source) }
        if extensions.contains(where: ArchiveExtractor.nestedExtensions.contains) {
            return String(format: "%@: the games are inside archives nested too deeply. Unpack it on a computer, then import the games.".localized, source)
        }
        let kinds = Set(extensions.filter { !$0.isEmpty }).sorted().prefix(4).map { "." + $0 }
        if kinds.isEmpty { return String(format: "%@: no supported game files inside.".localized, source) }
        return String(format: "%@: no supported game files inside (it holds %@ files).".localized, source, kinds.joined(separator: ", "))
    }

    /// Walks a folder. A folder that is itself a game is kept as one unit and not looked into.
    private static func collect(in folder: URL, files: inout [URL], folders: inout [Unit]) {
        // An old iPhone game unpacked (Game.app, or the Payload folder around it) is packed back into an .ipa, the one
        // form touchHLE, sync and the other apps take.
        if folder.pathExtension.lowercased() == "app" {
            if let ipa = packIPA(folder) { files.append(ipa) }
            return
        }
        if let launch = RomIdentifier.launchFile(inGameFolder: folder) {
            folders.append(Unit(primary: launch, root: folder))
            return
        }
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("sce_sys/param.sfo").path) {
            // Keep metadata, license and track-sized .bin files from becoming separate games.
            folders.append(Unit(primary: folder, problem: String(format: "%@: expected a Vita base game with readable metadata and eboot.bin.".localized, folder.lastPathComponent)))
            return
        }
        let items = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        for item in items where !item.path.contains("__MACOSX") {
            if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                collect(in: item, files: &files, folders: &folders)
            } else {
                files.append(item)
            }
        }
    }

    /// Zips an .app folder as Payload/<name>.app into a temporary <name>.ipa. Nil when it isn't an iPhone app.
    private static func packIPA(_ app: URL) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: app.appendingPathComponent("Info.plist").path) else { return nil }
        let folder = fm.temporaryDirectory.appendingPathComponent("ipa-" + UUID().uuidString, isDirectory: true)
        let payload = folder.appendingPathComponent("Payload", isDirectory: true)
        do {
            try fm.createDirectory(at: payload, withIntermediateDirectories: true)
            try fm.copyItem(at: app, to: payload.appendingPathComponent(app.lastPathComponent, isDirectory: true))
            let ipa = folder.appendingPathComponent(app.deletingPathExtension().lastPathComponent + ".ipa")
            try fm.zipItem(at: payload, to: ipa, shouldKeepParent: true)
            try? fm.removeItem(at: payload)
            return ipa
        } catch {
            try? fm.removeItem(at: folder)
            return nil
        }
    }

    /// Room kept free after an import so iOS and the game's own saves still have space.
    static let spaceMargin: Int64 = 300 * 1024 * 1024

    /// Space iOS will make available for files the player chose to keep (it may clear caches to find it).
    static func freeSpace(at url: URL) -> Int64? {
        #if DEBUG
        // Test hook: `-importFreeSpace <bytes>` pretends the device has only this much room.
        if let override = UserDefaults.standard.object(forKey: "importFreeSpace") as? Int64 { return override }
        #endif
        return (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    private static func isOutOfSpace(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError { return true }
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOSPC) { return true }
        return (ns.userInfo[NSUnderlyingErrorKey] as? Error).map(isOutOfSpace) ?? false
    }

    static func notEnoughSpace(_ source: String, needed: Int64, free: Int64) -> String {
        let format = { ByteCountFormatter.string(fromByteCount: max($0, 0), countStyle: .file) }
        return String(format: "%@: not enough space on this %@. It needs about %@ and %@ is free. Delete some apps, videos or games, then add it again.".localized,
                      source, UIDevice.current.model, format(needed + spaceMargin), format(free))
    }

    private static func folderSize(_ folder: URL, system: GameSystem) -> Int64 {
        var total: Int64 = 0
        // Finder metadata may be present in a Vita dump and absent in a VPK of the same game.
        let options: FileManager.DirectoryEnumerationOptions = system == .vita ? [.skipsHiddenFiles] : []
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey], options: options)
        while let item = walker?.nextObject() as? URL {
            total += Int64((try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    private static func group(_ files: [URL]) -> [Unit] {
        var claimed = Set<URL>()
        var units: [Unit] = []
        // Resolve playlists first so their cue sheets and tracks become one library game.
        for ext in ["m3u", "gdi", "cue", "ccd", "toc", "mds"] {
            for file in files where file.pathExtension.lowercased() == ext && !claimed.contains(file.standardizedFileURL) {
                do {
                    let companions = try DiscFiles.companions(of: file)
                    // Alcohol 120%: only Yabause (Saturn) opens the .mds; the PS1 and PS2 engines open the .mdf beside it.
                    if ext == "mds", let image = companions.first, !RomIdentifier.isSaturnDisc(image) {
                        units.append(Unit(primary: image, extras: [file]))
                    } else {
                        units.append(Unit(primary: file, extras: companions))
                    }
                    claimed.formUnion(companions)
                } catch {
                    units.append(Unit(primary: file, problem: error.localizedDescription))
                }
                claimed.insert(file.standardizedFileURL)
            }
        }
        for file in files where !claimed.contains(file.standardizedFileURL) {
            units.append(Unit(primary: file))
        }
        return units
    }

    /// Unpacks an archive, or copies a loose game, into the session's scratch folder and identifies what is there.
    private static func stage(_ unit: Unit, into folder: URL, password: String) -> Staged {
        let fm = FileManager.default
        var result = Staged()
        let source = unit.name
        var found: [Unit] = []

        // --- Arcade disc images (feature/arcade-chd) ---
        // A CHD an arcade set names (maddog.chd, cap-33s-2.chd, or any .chd in a folder named after the set) isn't a
        // console disc: it is saved where MAME looks for it (ArcadeDisks), without a scratch copy first.
        if unit.root == nil, let note = ArcadeSets.importDiskIfArcade(unit.primary) {
            result.problems.append(note)
            return result
        }
        // --- end arcade disc images ---

        if unit.primary.pathExtension.lowercased() == "pkg", VitaContent.inPackage(unit.primary) == nil {
            result.problems.append(String(format: "%@: this file is not a supported PlayStation Vita base game package.".localized, source))
            return result
        }
        if let problem = unit.problem {
            result.problems.append(problem)
            return result
        }
        // A NAOMI or Atomiswave BIOS set (naomi.zip, awbios.zip) or GD-ROM disc image (gdl-0001.chd): kept in System files.
        if unit.root == nil, let note = NaomiSets.importSupportFile(unit.primary) {
            result.problems.append(note)
            return result
        }
        // A MAME set the arcade core doesn't include (maddog.zip): say so, rather than unpacking its ROM chips as games.
        // NAOMI and Atomiswave sets run on Flycast (NaomiSets).
        if unit.root == nil, let other = ArcadeSets.otherSet(for: unit.primary), !other.isNeoGeo, !NaomiSets.drivers.contains(other.driver) {
            result.problems.append(ArcadeSets.notIncludedMessage(for: other, file: unit.primary))
            return result
        }
        var fromArchive = false
        // Check space before copying a large game: a full disk partway through a multi-gigabyte copy is slow to fail
        // and leaves the player guessing. Archives can unpack larger than they are, so they get twice their size.
        let sourceSize = unit.root.map { folderSize($0, system: .vita) }
            ?? ([unit.primary] + unit.extras).reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        // A compressed Switch game isn't copied: it is converted straight into the scratch folder, to its own size.
        let compressedSwitch = unit.root == nil && SwitchCompressed.isContainer(unit.primary)
        let needed = compressedSwitch ? ((try? SwitchCompressed.convertedSize(of: unit.primary)) ?? sourceSize * 2)
            : (unit.root == nil && !RomIdentifier.isRom(unit.primary) && ArchiveKind.detect(unit.primary) != nil) ? sourceSize * 2 : sourceSize
        if let free = freeSpace(at: folder.deletingLastPathComponent()), needed + spaceMargin > free {
            result.problems.append(notEnoughSpace(source, needed: needed, free: free))
            return result
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if let root = unit.root {
                // A game folder is copied whole; the file to open keeps its place inside it.
                let copy = folder.appendingPathComponent(root.lastPathComponent, isDirectory: true)
                try fm.copyItem(at: root, to: copy)
                let relative = unit.primary.pathComponents.dropFirst(root.pathComponents.count)
                found = [Unit(primary: relative.reduce(copy) { $0.appendingPathComponent($1) }, root: copy)]
            } else if compressedSwitch {
                found = [unit]
            } else if !RomIdentifier.isRom(unit.primary), let kind = ArchiveKind.detect(unit.primary) {
                try ArchiveExtractor.extract(unit.primary, kind: kind, to: folder, password: password)
                // Archives inside the archive (a ZIP of ZIPs) are opened too.
                let nested = try ArchiveExtractor.extractNested(in: folder, password: password)
                result.problems += nested.problems.map { source + " · " + $0 }
                var files: [URL] = []
                var folders: [Unit] = []
                collect(in: folder, files: &files, folders: &folders)
                fromArchive = true
                if unit.primary.pathExtension.lowercased() == "vpk" {
                    found = folders.filter { $0.problem != nil || $0.primary.lastPathComponent == "eboot.bin" }
                } else if folders.isEmpty, RomIdentifier.looksLikeArcadeROMSet(files) {
                    // ROM chips of one arcade board (an unknown or renamed MAME set): never one game per chip.
                    result.problems.append(String(format: "%@ looks like an arcade ROM set (its files are a board's ROM chips), but MAME 0.289 has no set by this name. Arcade sets must keep MAME's own name (sf2.zip).".localized, source))
                    return result
                } else {
                    found = folders + group(files).filter { RomIdentifier.isRom($0.primary) || SwitchCompressed.isContainer($0.primary) }
                }
                if found.isEmpty { result.problems.append(nothingPlayable(in: files, source: source)) }
            } else {
                var copied = Unit(primary: folder.appendingPathComponent(unit.primary.lastPathComponent))
                try fm.copyItem(at: unit.primary, to: copied.primary)
                for extra in unit.extras {
                    copied.extras.append(try DiscFiles.copy(extra, beside: unit.primary, into: folder))
                }
                found = [copied]
            }
        } catch ArchiveError.passwordRequired {
            result.needsPassword = true
            return result
        } catch {
            try? fm.removeItem(at: folder)
            if isOutOfSpace(error) {
                result.problems.append(notEnoughSpace(source, needed: needed, free: freeSpace(at: folder.deletingLastPathComponent()) ?? 0))
            } else {
                result.problems.append("\(source): \(error.localizedDescription)")
            }
            return result
        }

        for var item in found {
            if let problem = item.problem { result.problems.append(problem); continue }
            if item.root == nil, SwitchCompressed.isContainer(item.primary) {
                let converted = decompressSwitchGame(item.primary, into: folder, source: source)
                guard let url = converted.url else {
                    result.problems += converted.problem.map { [$0] } ?? []
                    continue
                }
                item.primary = url
            }
            do {
                for descriptor in [item.primary] + item.extras where descriptor.pathExtension.lowercased() == "cue" {
                    try DiscFiles.repairStagedCue(descriptor, under: folder)
                }
            } catch {
                result.problems.append(source + " · " + error.localizedDescription)
                continue
            }
            // --- Arcade disc images (feature/arcade-chd): one unpacked from an archive. ---
            if item.root == nil, let note = ArcadeSets.importDiskIfArcade(item.primary) {
                result.problems.append(note)
                continue
            }
            // --- end arcade disc images ---
            // An arcade BIOS or device set (neogeo.zip, qsound_hle.zip) isn't a game: it goes where the arcade core looks.
            if item.root == nil, ArcadeSets.isSupportFile(item.primary) {
                result.problems.append(ArcadeSets.installNote(for: item.primary))
                continue
            }
            // A game engine's folder is known by the folder as a whole (EngineGames); anything else by its file.
            let engine = item.root.flatMap(EngineGames.game(inFolder:)).map { RomIdentifier.Identification(system: $0.system, isGuess: false, choices: []) }
            guard let identified = engine ?? RomIdentifier.identify(item.primary) else {
                result.problems.append(String(format: "%@: Kestrel Lab can't tell which console %@ is for, and none of its engines can open it as it is.".localized,
                                              source, item.primary.lastPathComponent))
                continue
            }
            let system = identified.system
            // Inside an archive, a file named like a ROM chip is never filed under a console by guesswork.
            if fromArchive, identified.isGuess, RomIdentifier.looksLikeROMChip(item.primary) {
                result.problems.append(String(format: "%@ · %@: this looks like one ROM chip of an arcade board, not a console game, so it wasn't added.".localized,
                                              source, item.primary.lastPathComponent))
                continue
            }
            let size = item.root.map { folderSize($0, system: system) } ?? ([item.primary] + item.extras).reduce(Int64(0)) { total, file in
                total + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            let vita = system == .vita ? (item.root.flatMap(VitaContent.inFolder) ?? VitaContent.inPackage(item.primary)) : nil
            var updateFor: UInt64?
            var addOn: SwitchAddOn?
            if system == .nintendoSwitch, let kind = SwitchPackage.kind(of: item.primary) {
                switch kind {
                case .game: break
                case .update(let base): updateFor = base
                case .addOn(let base):
                    if let id = SwitchPackage.titleID(of: item.primary) { addOn = SwitchAddOn(id: id, base: base) }
                }
            }
            var packageFor: UInt64?
            // Arcade sets are named by MAME's short names ("sf2ce"); the game list has the real title.
            let arcade = system == .arcade ? ArcadeSets.set(for: item.primary) : nil
            // Neo Geo cartridges: MAME's title for a file named after its set (mslug.neo), else the .neo header's name.
            let neoGeoTitle = system == .neoGeo ? NeoGeo.title(of: item.primary) : nil
            let naomiTitle = system == .naomi || system == .atomiswave ? NaomiSets.title(of: item.primary) : nil
            // A game folder unpacked straight into the scratch folder (an engine game's ZIP holding its files at the top) is
            // named after the ZIP.
            let unpackedHere = item.root.map { $0.standardizedFileURL.path == folder.standardizedFileURL.path } == true
            let sourceName = URL(fileURLWithPath: source).deletingPathExtension().lastPathComponent
            var title = vita?.title ?? arcade?.title ?? neoGeoTitle ?? naomiTitle
                ?? (unpackedHere ? RomIdentifier.cleanTitle(from: URL(fileURLWithPath: source)) : item.root.map(RomIdentifier.cleanTitle(fromFolder:)))
                ?? RomIdentifier.cleanTitle(from: item.primary)
            if system == .nintendoSwitch, item.root == nil, SwitchPackage.isComplete(item.primary) == false {
                result.problems.append(String(format: "%@ is incomplete or damaged: it's shorter than its own header says. Copy it again, or dump it again.".localized, source))
                continue
            }
            if system == .n3ds, item.root == nil, N3DSPackage.isComplete(item.primary) == false {
                result.problems.append(String(format: "%@ is incomplete or damaged: it's shorter than its own header says. Copy it again, or dump it again.".localized, source))
                continue
            }
            if system == .n3ds, item.root == nil, let kind = N3DSPackage.kind(of: item.primary) {
                switch kind {
                case .game: break
                case .unusable:
                    result.problems.append(String(format: "%@ is a 3DS system title or theme, which Kestrel Lab can't play or install.".localized, source))
                    continue
                case .update(let base):
                    packageFor = base
                    title = String(format: "%@ · Update".localized, title)
                case .addOn(let base):
                    packageFor = base
                    title = String(format: "%@ · DLC".localized, title)
                }
            }
            if updateFor != nil { title = String(format: "%@ · Update".localized, title) }
            if addOn != nil { title = String(format: "%@ · DLC".localized, title) }
            result.games.append(StagedGame(
                title: title,
                // For arcade games, MAME's title: the cover art database names its pictures that way.
                originalName: vita?.title ?? arcade?.title ?? neoGeoTitle ?? (unpackedHere ? sourceName : item.root?.lastPathComponent)
                    ?? item.primary.deletingPathExtension().lastPathComponent,
                system: system, primary: item.primary, extras: item.extras, root: item.root, sizeBytes: size,
                source: source, isDuplicate: false, include: true, switchUpdateFor: updateFor, switchAddOn: addOn, n3dsPackageFor: packageFor,
                systemChoices: identified.choices))
        }
        return result
    }

    /// Turns an .nsz or .xcz into the .nsp or .xci the Switch engine opens, in its own folder inside `folder`.
    /// A copy that was unpacked from an archive is deleted afterwards; a file the player picked is left alone.
    private static func decompressSwitchGame(_ file: URL, into folder: URL, source: String) -> (url: URL?, problem: String?) {
        let fm = FileManager.default
        let name = file.lastPathComponent == source ? source : source + " · " + file.lastPathComponent
        let output = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let destination = output.appendingPathComponent(SwitchCompressed.convertedName(for: file))
        var size: Int64 = 0
        do {
            size = try SwitchCompressed.convertedSize(of: file)
            if let free = freeSpace(at: folder), size + spaceMargin > free {
                return (nil, notEnoughSpace(name, needed: size, free: free))
            }
            try fm.createDirectory(at: output, withIntermediateDirectories: true)
            try SwitchCompressed.convert(file, to: destination)
        } catch {
            try? fm.removeItem(at: output)
            guard let failure = error as? SwitchCompressed.Failure else {
                return (nil, isOutOfSpace(error) ? notEnoughSpace(name, needed: size, free: freeSpace(at: folder) ?? 0)
                    : "\(name): \(error.localizedDescription)")
            }
            switch failure.kind {
            case .damaged:
                return (nil, String(format: "%@: this compressed Switch game is damaged or incomplete, so Kestrel Lab can't convert it. Copy it again, or compress it again with nsz.".localized, name))
            case .unsupported:
                return (nil, String(format: "%@: this compressed Switch game uses a format Kestrel Lab can't convert yet. Decompress it to .nsp or .xci on a computer, then import that.".localized, name))
            case .noSpace:
                return (nil, notEnoughSpace(name, needed: size, free: freeSpace(at: folder) ?? 0))
            case .cancelled, .other:
                return (nil, String(format: "%@: the compressed Switch game couldn't be converted (%@).".localized, name, failure.detail))
            }
        }
        if file.resolvingSymlinksInPath().path.hasPrefix(folder.resolvingSymlinksInPath().path + "/") { try? fm.removeItem(at: file) }
        return (destination, nil)
    }

    // MARK: Covers

    private func setCoverState(_ state: StagedGame.CoverState, for id: StagedGame.ID) {
        guard let index = staged.firstIndex(where: { $0.id == id }) else { return }
        staged[index].coverState = state
    }

    /// Identifies the game from its contents where possible, then looks for its cover.
    private func findCover(for id: StagedGame.ID) {
        guard let game = staged.first(where: { $0.id == id }) else { return }
        recognising.insert(id)
        Task { @MainActor in
            var title = game.title
            var lookupName = game.originalName
            let recognised = await GameIdentifier.shared.identify(primary: game.primary, extras: game.extras, system: game.system)
            if let recognised, let index = staged.firstIndex(where: { $0.id == id }), staged[index].system == game.system {
                staged[index].databaseName = recognised
                lookupName = recognised
                // The database's title replaces the file-name guess unless the user already typed their own.
                if staged[index].title == game.title {
                    title = GameIdentifier.displayTitle(fromDatabaseName: recognised)
                    staged[index].title = game.titleIncludingDisc(title)
                }
                checkNamesSoon()
            }
            recognising.remove(id)

            let match = await CoverArt.shared.find(originalName: lookupName, title: title, system: game.system)
            guard let index = staged.firstIndex(where: { $0.id == id }), staged[index].system == game.system else { return }
            staged[index].coverData = match?.data
            if recognised == nil, let match, staged[index].title == game.title {
                // No content match, but a name match still gives the proper spelling.
                let canonical = game.titleIncludingDisc(GameIdentifier.displayTitle(fromDatabaseName: match.name))
                if CoverArt.key(canonical) == CoverArt.key(game.title) { staged[index].title = canonical }
            }
            staged[index].cover = match.flatMap { UIImage(data: $0.data) }
            staged[index].coverState = match == nil ? .none : .found
        }
    }

    // MARK: Commit

    /// Moves every selected game into the library. Returns how many were added.
    @MainActor
    func commit(into library: LibraryStore) async -> Int {
        isCommitting = true
        defer { isCommitting = false }
        // A game may only show which one it is once it's recognised: give that a moment before adding. One found to be
        // here already just now is left out, and the player is told, since the list is about to close.
        let leftOut = Set(staged.filter(\.leftOutAsCopy).map(\.id))
        for _ in 0..<30 where !recognising.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        checkNames()
        let foundNow = staged.filter { $0.leftOutAsCopy && !leftOut.contains($0.id) }
        let chosen = staged.filter { $0.include && !$0.isDuplicate }
        let gamesDirectory = library.gamesDirectory

        // Switch updates and DLC whose game is neither in the library nor among the games being added now.
        let switchGameFiles = library.games.filter { $0.system == .nintendoSwitch }.map { library.fileURL(for: $0) }
            + chosen.filter { $0.system == .nintendoSwitch && $0.switchUpdateFor == nil && $0.switchAddOn == nil }.map(\.primary)
        let withoutGame = chosen.filter { item in
            guard let base = item.switchUpdateFor ?? item.switchAddOn?.base else { return false }
            return SwitchPackage.libraryHasGame(base, switchGameFiles: switchGameFiles) == false
        }.map { (title: $0.title, source: $0.source) }

        let updates = chosen.filter { $0.switchUpdateFor != nil }
        let installed = await Task.detached(priority: .userInitiated) { () -> [String] in
            updates.compactMap { item in
                guard let base = item.switchUpdateFor else { return nil }
                return (try? SwitchPackage.installUpdate(item.primary, base: base)) == nil ? nil : item.source
            }
        }.value
        // Switch DLC goes into the core's DLC list for its game.
        let addOns = chosen.filter { $0.switchAddOn != nil }
        let addOnResults = await Task.detached(priority: .userInitiated) { () -> [(String, String?)] in
            addOns.map { item in
                guard let addOn = item.switchAddOn else { return (item.source, nil) }
                do {
                    try SwitchPackage.installAddOn(item.primary, titleID: addOn.id, base: addOn.base)
                    return (item.source, nil)
                } catch {
                    return (item.source, "\(item.title): \(error.localizedDescription)")
                }
            }
        }.value
        // 3DS updates and DLC go into the 3DS core's virtual SD card (decrypted first when needed).
        let packages = chosen.filter { $0.n3dsPackageFor != nil }
        let packageResults = await Task.detached(priority: .userInitiated) { () -> [(String, String?)] in
            packages.map { item in
                do {
                    try N3DSPackage.install(item.primary)
                    return (item.source, nil)
                } catch {
                    return (item.source, "\(item.title): \(error.localizedDescription)")
                }
            }
        }.value
        let installedPackages = packageResults.filter { $0.1 == nil }.map(\.0) + addOnResults.filter { $0.1 == nil }.map(\.0)
        commitProblems = (addOnResults + packageResults).compactMap(\.1)
        let installedNow = Set(installed + installedPackages)
        commitNotes = withoutGame.filter { installedNow.contains($0.source) }.map {
            String(format: "%@ is installed, but its game isn’t in your library yet. Add the game and it will use it.".localized, $0.title)
        }
        commitNotes += foundNow.map {
            String(format: "%@ wasn’t added: you already have this game. To add another copy, pick it again and choose Add anyway.".localized, $0.title)
        }
        let games = chosen.filter { $0.switchUpdateFor == nil && $0.switchAddOn == nil && $0.n3dsPackageFor == nil }
        // Disks of a game that is already here wait until the rest is in the library, then join it (below).
        var moved = await Self.move(games.filter { $0.joinsGame == nil }, to: gamesDirectory)
        library.add(moved.map { $0.0 })
        var addedGames: [StagedGame.ID: Game.ID] = [:]
        for entry in moved { addedGames[entry.3] = entry.0.id }
        var joinedSources: [String] = []
        for item in games where item.joinsGame != nil {
            switch FloppyDiskSet.fit(item.primary, system: item.system, among: Self.diskHolders(in: library)) {
            case .joins(let holder):
                let result = await Task.detached(priority: .userInitiated) {
                    Result { try FloppyDiskSet.join(item.primary, to: holder.file, system: item.system) }
                }.value
                switch result {
                case .success(let disks):
                    library.setDisks(of: holder.id, fileName: disks.fileName, sizeBytes: disks.sizeBytes)
                    addedGames[item.id] = holder.id
                    joinedSources.append(item.source)
                    commitNotes.append(String(format: "%@ now has all the disks you added. While playing, switch with Change disk in the game menu.".localized, holder.title))
                case .failure(let error):
                    commitProblems.append("\(item.title): \(error.localizedDescription)")
                }
            case .present:
                joinedSources.append(item.source)
            case .alone, .notADisk:
                // The game it would have joined wasn't added after all.
                let own = await Self.move([item], to: gamesDirectory)
                library.add(own.map { $0.0 })
                for entry in own { addedGames[entry.3] = entry.0.id }
                moved += own
            }
        }
        // Several disks for one game say so once.
        commitNotes = commitNotes.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        let attached = await attachManuals(added: addedGames, library: library)
        commitProblems += attached.problems
        commitNotes += attached.notes
        committedSources = Set(moved.map { $0.2 } + joinedSources + installed + installedPackages + attached.sources)
        for (game, cover, _, _) in moved {
            if let cover { library.setArt(cover, kind: .box, for: game.id) }
            // Wide, portrait and banner art arrive in the background after the game is in the library.
            Task { await library.fetchMissingArt(for: game) }
        }
        discard()
        return moved.count + joinedSources.count + installed.count + installedPackages.count + attached.sources.count
    }

    /// Moves unpacked games into library folders of their own. One that can't be moved is left out.
    @MainActor
    private static func move(_ games: [StagedGame], to gamesDirectory: URL) async -> [(Game, Data?, String, StagedGame.ID)] {
        await Task.detached(priority: .userInitiated) { () -> [(Game, Data?, String, StagedGame.ID)] in
            let fm = FileManager.default
            var done: [(Game, Data?, String, StagedGame.ID)] = []
            for item in games {
                let folderName = UUID().uuidString
                let folder = gamesDirectory.appendingPathComponent(folderName, isDirectory: true)
                do {
                    var fileName = item.primary.lastPathComponent
                    // MAME opens a set by its name in lower case (sf2ce.zip), whatever the copy was called.
                    // A MAME Neo Geo set filed under the Neo Geo is converted from that name too (NeoGeo).
                    if item.system == .arcade || (item.system == .neoGeo && fileName.lowercased().hasSuffix(".zip")) { fileName = fileName.lowercased() }
                    // A set recognised by its ROMs under another name ("Robotron 2084.zip") takes its MAME name, which the core opens.
                    if item.system == .arcade, item.root == nil, let set = ArcadeSets.name(of: item.primary) {
                        fileName = set + "." + item.primary.pathExtension.lowercased()
                    }
                    if let root = item.root {
                        // The game folder becomes the library folder; the file to open may sit deeper inside it.
                        try fm.createDirectory(at: gamesDirectory, withIntermediateDirectories: true)
                        try fm.moveItem(at: root, to: folder)
                        fileName = item.primary.pathComponents.dropFirst(root.pathComponents.count).joined(separator: "/")
                    } else {
                        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                        for file in item.extras {
                            _ = try DiscFiles.copy(file, beside: item.primary, into: folder)
                        }
                        try fm.moveItem(at: item.primary, to: folder.appendingPathComponent(fileName))
                    }
                    var game = Game(
                        title: item.title.isEmpty ? item.originalName : item.title, system: item.system,
                        folder: folderName, fileName: fileName, sizeBytes: item.sizeBytes)
                    game.originalName = item.databaseName ?? item.originalName
                    done.append((game, item.coverData, item.source, item.id))
                } catch {
                    try? fm.removeItem(at: folder)
                }
            }
            return done
        }.value
    }

    /// Clears the review list and deletes everything that was unpacked.
    func discard() {
        staged = []
        problems = []
        manuals = []
        try? FileManager.default.removeItem(at: scratch)
    }
}
