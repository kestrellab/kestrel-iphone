import CryptoKit
import Foundation
import ZIPFoundation

/// One MAME ROM set the arcade core can run, from `arcade_games.json` (made by Tools/arcade/make_game_list.py from
/// MAME's own game list for the drivers built into the core).
struct ArcadeSet: Decodable, Sendable {
    /// Title, year and maker, as MAME names them.
    let t: String
    let y: String?
    let m: String?
    /// The parent set this one is a clone of.
    let p: String?
    /// The BIOS set it runs on (neogeo).
    let b: String?
    /// "bios" or "device" for sets that are not games.
    let x: String?
    /// Screen rotation in degrees: 90 and 270 are upright (vertical) screens.
    let r: Int?
    /// Buttons per player and players.
    let k: Int?
    let n: Int?
    /// Driver status: g good, i imperfect, p preliminary.
    let s: String?
    /// 1 when MAME can save the game's state.
    let v: Int?
    /// Device sets with their own ROMs that the game needs (qsound_hle, namco51...).
    let d: String?
    /// CRC32s of the ROMs the set needs, space-separated.
    let c: String?
    /// CHD disk images the set needs (CPS3 discs).
    let h: String?
    /// Controls other than a joystick (dial, paddle, pedal, trackball, lightgun...).
    let i: String?
    /// Discs (from `h`) MAME has no dump of, and ones whose only dump is marked bad.
    let u: String?
    let q: String?

    var title: String { t }
    var isGame: Bool { x == nil }
    var isVertical: Bool { r == 90 || r == 270 }
    /// Buttons to show on screen: at least one, at most six (the core passes six to the game).
    var buttons: Int { min(max(k ?? 2, 1), 6) }
    var supportsSaveStates: Bool { v == 1 }
    var parent: String? { p }
    var bios: String? { b }
    var devices: [String] { d.map { $0.split(separator: " ").map(String.init) } ?? [] }
    var crcs: [UInt32] { c.map { $0.split(separator: " ").compactMap { UInt32($0, radix: 16) } } ?? [] }
    var disks: [String] { h.map { $0.split(separator: " ").map(String.init) } ?? [] }
    /// Title with year and maker, for the import list ("Street Fighter II (1991, Capcom)").
    var detail: String { [y, m].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ") }
}

/// The arcade core's game list and the folders where it finds ROM sets.
///
/// MAME opens a game by its set name (the zip's name) and looks for it, its parent set, its BIOS and its device ROMs
/// in the game's own folder, then in System/mame/bios and System/mame/roms (libretro MAME's retro_init.cpp). Each library
/// game lives in a folder of its own, so before a game starts every arcade set in the library gets a link in
/// System/mame/roms; BIOS and device sets (neogeo.zip, qsound_hle.zip...) are kept in System/mame/bios.
enum ArcadeSets {
    private struct Table: Decodable {
        let mame: String
        let sets: [String: ArcadeSet]
    }

    private static let table: Table = {
        guard let url = Bundle.main.url(forResource: "arcade_games", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode(Table.self, from: data) else { return Table(mame: "", sets: [:]) }
        return table
    }()

    /// The MAME version the core and its game list come from. ROM sets must match it.
    static var mameVersion: String { table.mame }

    static let extensions: Set<String> = ["zip", "7z"]

    /// The set a file is, by its name ("sf2ce.zip" is sf2ce), when the core knows it.
    /// A ZIP renamed after its game ("Robotron 2084.zip") is found by its ROMs' checksums instead (`setByContents`).
    static func name(of url: URL) -> String? {
        guard extensions.contains(url.pathExtension.lowercased()) else { return nil }
        var name = url.deletingPathExtension().lastPathComponent.lowercased()
        // Other names a set is often found under (the American Laser Games BIOS as algbios.zip); it is saved under MAME's.
        name = aliases[name] ?? name
        return table.sets[name] == nil ? setByContents(url) : name
    }

    /// Which ROM each CRC32 belongs to, over every set the core runs.
    private static let setsByCRC: [UInt32: [String]] = {
        var index: [UInt32: [String]] = [:]
        for (name, set) in table.sets { for crc in set.crcs { index[crc, default: []].append(name) } }
        return index
    }()

    private final class ContentsCache: @unchecked Sendable {
        let lock = NSLock()
        var results: [String: String] = [:]
        var misses: Set<String> = []
    }
    private static let contentsCache = ContentsCache()

    /// The files in a .zip or .7z set, with their CRC32s, read from the archive's directory (nothing is unpacked). A 7z
    /// file with no checksum (an empty one) gets 0. Nil when the archive can't be read.
    static func archiveFiles(_ url: URL) -> [(path: String, crc: UInt32)]? {
        switch url.pathExtension.lowercased() {
        case "zip":
            guard let archive = try? Archive(url: url, accessMode: .read) else { return nil }
            return archive.filter { $0.type == .file }.map { (path: $0.path, crc: $0.checksum) }
        case "7z":
            return SevenZipHeader.files(in: url)?.filter { !$0.isDirectory }.map { (path: $0.path, crc: $0.crc ?? 0) }
        default:
            return nil
        }
    }

    /// The set a ZIP or 7z holds by its files' checksums, whatever it is called: two or more files, at least half of them
    /// ROMs of that set, and nothing only a console uses. The set with the most matching ROMs wins.
    static func setByContents(_ url: URL) -> String? {
        guard extensions.contains(url.pathExtension.lowercased()) else { return nil }
        let key = url.standardizedFileURL.path
        let cache = contentsCache
        cache.lock.lock()
        if let hit = cache.results[key] { cache.lock.unlock(); return hit }
        if cache.misses.contains(key) { cache.lock.unlock(); return nil }
        cache.lock.unlock()
        var found: String?
        if let files = archiveFiles(url) {
            let consoleFile = files.contains { consoleOnlyExtensions.contains(($0.path as NSString).pathExtension.lowercased()) }
            if files.count >= 2, !consoleFile {
                var counts: [String: Int] = [:]
                for entry in files { for name in setsByCRC[entry.crc] ?? [] { counts[name, default: 0] += 1 } }
                // Most matching ROMs; on a tie a game before a BIOS set, then the shorter (parent) name.
                let best = counts.max { a, b in
                    if a.value != b.value { return a.value < b.value }
                    let aGame = table.sets[a.key]?.isGame == true, bGame = table.sets[b.key]?.isGame == true
                    if aGame != bGame { return !aGame }
                    return a.key.count > b.key.count
                }
                if let best, best.value >= 2, best.value * 2 >= files.count { found = best.key }
            }
        }
        cache.lock.lock()
        if let found { cache.results[key] = found } else { cache.misses.insert(key) }
        cache.lock.unlock()
        return found
    }

    /// A ROM of a set the core runs, by its CRC32.
    static func isArcadeROM(_ crc: UInt32) -> Bool { setsByCRC[crc] != nil }

    /// For the game page: how many of the ROMs the set needs (for MAME 0.289) are in neither its file nor its parent's
    /// or BIOS set's files in the library. Nil when nothing is missing or it can't be told.
    static func missingROMs(in url: URL) -> (missing: Int, total: Int)? {
        guard extensions.contains(url.pathExtension.lowercased()), let name = name(of: url), let set = table.sets[name],
              !set.crcs.isEmpty else { return nil }
        var present = Set<UInt32>()
        func add(_ file: URL) {
            for entry in archiveFiles(file) ?? [] { present.insert(entry.crc) }
        }
        add(url)
        for other in [set.parent, set.bios].compactMap({ $0 }) {
            for folder in [url.deletingLastPathComponent(), romsFolder, biosFolder] {
                for ext in extensions { add(folder.appendingPathComponent(other + "." + ext)) }
            }
        }
        let missing = set.crcs.filter { !present.contains($0) }.count
        return missing == 0 ? nil : (missing, set.crcs.count)
    }

    private static let aliases = ["algbios": "alg_bios"]

    static func set(named name: String) -> ArcadeSet? { table.sets[name.lowercased()] }

    /// Every set in the game list, by name (ArcadeDisks looks up which sets need a disc).
    static var listedSets: [String: ArcadeSet] { table.sets }

    static func set(for url: URL) -> ArcadeSet? { name(of: url).flatMap { table.sets[$0] } }

    /// A Neo Geo game: it, or the parent set it is a clone of, runs on the Neo Geo BIOS. Its buttons are A to D.
    static func runsOnNeoGeo(_ name: String) -> Bool {
        var next: String? = name.lowercased()
        for _ in 0..<8 {
            guard let current = next, let set = table.sets[current] else { return false }
            if set.bios == "neogeo" { return true }
            next = set.parent
        }
        return false
    }

    /// A ROM set the core knows: its name is a MAME set's, and (for a ZIP) it holds at least one of that set's ROMs, so
    /// a zipped console game that happens to share a set's name ("pacman.zip") is still unpacked as before.
    static func isArcadeFile(_ url: URL) -> Bool {
        guard let name = Self.name(of: url), let set = table.sets[name] else { return false }
        // A 7z whose directory can't be read (an encrypted header): its name decides, as before.
        guard let files = archiveFiles(url) else { return url.pathExtension.lowercased() != "zip" }
        // The set's own ROMs, or its clones' for a merged parent set.
        var known = Set(set.crcs)
        if known.isEmpty || set.isGame {
            for (_, other) in table.sets where other.parent == name { known.formUnion(other.crcs) }
        }
        if files.contains(where: { known.contains($0.crc) }) { return true }
        // Named after the set, but its ROMs come from another MAME version or dump: the name decides, as long as it holds
        // several files (a board's chips; a zipped console game is one file) and none only a console uses. ROMs that
        // differ from MAME 0.289's are reported on the game page (`missingROMs`).
        return files.count >= 2 && !files.contains { entry in
            let ext = (entry.path as NSString).pathExtension.lowercased()
            return consoleOnlyExtensions.contains(ext) || ["exe", "com", "bat"].contains(ext)
        }
    }

    // MARK: Sets the core can't run

    /// Any MAME arcade set, from `mame_all_sets.bin` (Tools/arcade/make_all_sets.py): every set of MAME 0.289 that takes
    /// coins, not only the drivers built into the core. Used to say so when a player adds a set the core can't run,
    /// instead of unpacking its ROM chips as console games.
    struct KnownSet: Sendable {
        let name: String
        /// MAME's driver file ("alg" for American Laser Games).
        let driver: String
        let title: String
        /// A Neo Geo game (it or its parent runs on the neogeo BIOS): Geolith can run it after conversion.
        let isNeoGeo: Bool
    }

    private static let allSets: [String: KnownSet] = {
        guard let url = Bundle.main.url(forResource: "mame_all_sets", withExtension: "bin"),
              let packed = try? Data(contentsOf: url),
              let data = try? (packed as NSData).decompressed(using: .zlib) as Data else { return [:] }
        var sets: [String: KnownSet] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false)
            guard fields.count == 4 else { continue }
            let name = String(fields[0])
            sets[name] = KnownSet(name: name, driver: String(fields[1]), title: String(fields[3]), isNeoGeo: fields[2] == "n")
        }
        return sets
    }()

    /// Any MAME set by its name, whether or not the core runs it (the NAOMI and Atomiswave sets, which Flycast runs).
    static func knownSet(named name: String) -> KnownSet? { allSets[name.lowercased()] }

    /// File types only console games use. A ZIP holding one of these is a ZIP of console games, whatever its name.
    private static let consoleOnlyExtensions: Set<String> = RomIdentifier.romExtensions
        .subtracting(["bin", "rom", "img", "prg", "int", "min", "cv", "col", "abs", "o", "sg", "ws", "gb", "md", "neo", "chd"])

    /// A MAME arcade set the core doesn't include: the file is named after a MAME set that isn't in `arcade_games.json`,
    /// and (for an archive) it holds no console game file. Nil for sets the core runs and for anything else.
    static func otherSet(for url: URL) -> KnownSet? {
        guard extensions.contains(url.pathExtension.lowercased()) else { return nil }
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        guard table.sets[name] == nil, let set = allSets[name] else { return nil }
        for entry in archiveFiles(url) ?? [] {
            if consoleOnlyExtensions.contains((entry.path as NSString).pathExtension.lowercased()) { return nil }
        }
        return set
    }

    /// What the importer says about a set the core can't run, and a tally of its driver (so the drivers players want
    /// can be seen: UserDefaults "kestrel.arcade.wantedDrivers", also in the log).
    static func notIncludedMessage(for set: KnownSet, file: URL) -> String {
        let key = "kestrel.arcade.wantedDrivers"
        var wanted = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        wanted[set.driver, default: 0] += 1
        UserDefaults.standard.set(wanted, forKey: key)
        NSLog("kestrel-arcade wanted driver %@ (set %@)", set.driver, set.name)
        return String(format: "%@ (%@) is an arcade game that Kestrel Lab's MAME doesn't include yet (driver %@).".localized,
                      set.title, file.lastPathComponent, set.driver)
    }

    /// A playable arcade game's file.
    static func isGame(_ url: URL) -> Bool { isArcadeFile(url) && set(for: url)?.isGame == true }

    /// A BIOS or device set: it isn't a game, the core reads it while running games that need it.
    static func isSupportFile(_ url: URL) -> Bool { isArcadeFile(url) && set(for: url)?.isGame == false }

    /// Saves a BIOS or device set the player imported with their games, and says so.
    static func installNote(for url: URL) -> String {
        do {
            let title = try installSupportFile(url)
            return String(format: "%@: saved for arcade games that need it (%@).".localized, url.lastPathComponent, title)
        } catch {
            return "\(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    // MARK: Folders

    private static var mameFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("System/mame", isDirectory: true)
    }

    /// BIOS and device sets the player added.
    static var biosFolder: URL { mameFolder.appendingPathComponent("bios", isDirectory: true) }

    /// Links to the arcade games in the library, so a clone finds its parent set.
    static var romsFolder: URL { mameFolder.appendingPathComponent("roms", isDirectory: true) }

    /// BIOS and device sets added so far, by file name.
    static var installedSupportFiles: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: biosFolder.path)) ?? [])
            .filter { extensions.contains(($0 as NSString).pathExtension.lowercased()) }.sorted()
    }

    /// Copies a BIOS or device set (neogeo.zip, qsound_hle.zip...) to where the core looks for it. Returns what it is.
    @discardableResult
    static func installSupportFile(_ url: URL) throws -> String {
        guard let name = Self.name(of: url), let set = table.sets[name], !set.isGame else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: String(
                format: "%@ isn't an arcade BIOS or device set this build knows (MAME %@ names, such as neogeo.zip or qsound_hle.zip).".localized,
                url.lastPathComponent, mameVersion)])
        }
        let fm = FileManager.default
        try fm.createDirectory(at: biosFolder, withIntermediateDirectories: true)
        let destination = biosFolder.appendingPathComponent(name + "." + url.pathExtension.lowercased())
        // One copy per set: a .zip replaces a .7z of the same set and the other way round.
        for ext in extensions { try? fm.removeItem(at: biosFolder.appendingPathComponent(name + "." + ext)) }
        try fm.copyItem(at: url, to: destination)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var file = destination
        try? file.setResourceValues(values)
        return set.title
    }

    static func removeSupportFiles() {
        for name in installedSupportFiles { try? FileManager.default.removeItem(at: biosFolder.appendingPathComponent(name)) }
    }

    /// Before an arcade game starts: links every arcade set in the library (in `gamesFolder`, one folder per game) into
    /// System/mame/roms, and drops links whose game is gone. Only links are touched; files the player put there stay.
    static func linkLibrary(gamesFolder: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: romsFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: biosFolder, withIntermediateDirectories: true)
        var wanted: [String: URL] = [:]
        for folder in (try? fm.contentsOfDirectory(at: gamesFolder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] {
            for file in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] {
                guard let name = Self.name(of: file) else { continue }
                wanted[name + "." + file.pathExtension.lowercased()] = file
            }
        }
        for item in (try? fm.contentsOfDirectory(atPath: romsFolder.path)) ?? [] {
            let link = romsFolder.appendingPathComponent(item)
            guard let target = try? fm.destinationOfSymbolicLink(atPath: link.path) else { continue }
            if wanted[item]?.path != target {
                try? fm.removeItem(at: link)
            } else {
                wanted[item] = nil
            }
        }
        for (item, file) in wanted where !fm.fileExists(atPath: romsFolder.appendingPathComponent(item).path) {
            try? fm.createSymbolicLink(at: romsFolder.appendingPathComponent(item), withDestinationURL: file)
        }
    }

    // MARK: Online rooms

    /// Where MAME keeps a game's NVRAM inside its save folder: "mame/nvram/<set>", flat, the set being the name the core
    /// opens the game by (its file's).
    static func nvramPath(of file: URL) -> String {
        let name = file.deletingPathExtension().lastPathComponent.lowercased()
        return "mame/nvram/" + (aliases[name] ?? name)
    }

    /// An arcade game in an online room (kestrel-android docs/online-cores.md, "arcade"): "mame:<set>:" and the lower-case
    /// SHA-256 of the CRC-32s MAME's list gives for the set and every set it reads (its parents, their BIOS, and its device
    /// sets with ROMs) that are among the player's files, sorted, each as eight lower-case hex digits and a line feed. So
    /// the same ROMs match however they are zipped or named, and another parent or BIOS gives another key, as on Android
    /// (ArcadeSets.onlineKey). Nil when the set's own file can't be read. Off the main thread.
    static func onlineKey(of file: URL) -> String? {
        guard let name = Self.name(of: file), let set = table.sets[name], let own = archiveFiles(file) else { return nil }
        var wanted = Set(set.crcs)
        var present = Set(own.map { $0.crc })
        for other in setsRead(by: name) {
            wanted.formUnion(table.sets[other]?.crcs ?? [])
            if let url = locateForKey(other, beside: file), let files = archiveFiles(url) { present.formUnion(files.map { $0.crc }) }
        }
        let lines = wanted.filter { present.contains($0) }.map { String(format: "%08x", $0) }.sorted().map { $0 + "\n" }.joined()
        let digest = SHA256.hash(data: Data(lines.utf8)).map { String(format: "%02x", $0) }.joined()
        return "mame:" + name + ":" + digest
    }

    /// Every other set a game reads ROMs from, as Android's ArcadeSets.needs: its parents (nearest first), the BIOS of it
    /// and each parent, and its device sets that have ROMs of their own.
    private static func setsRead(by name: String) -> [String] {
        var chain: [String] = []
        var next: String? = name
        while let current = next, !chain.contains(current), let set = table.sets[current] {
            chain.append(current)
            next = set.parent
        }
        let devices = (table.sets[name]?.devices ?? []).filter { table.sets[$0]?.crcs.isEmpty == false }
        var sets: [String] = []
        for other in Array(chain.dropFirst()) + chain.compactMap({ table.sets[$0]?.bios }) + devices where other != name && !sets.contains(other) {
            sets.append(other)
        }
        return sets
    }

    /// Where a set the key counts is: beside the game, in System/mame/bios or System/mame/roms (the library's sets), or
    /// for the Neo Geo BIOS the neogeo.zip in System that Neo Geo games use, as Android looks.
    private static func locateForKey(_ set: String, beside file: URL) -> URL? {
        for folder in [file.deletingLastPathComponent(), biosFolder, romsFolder] {
            for ext in extensions {
                let url = folder.appendingPathComponent(set + "." + ext)
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
        }
        if set == "neogeo" {
            let shared = mameFolder.deletingLastPathComponent().appendingPathComponent("neogeo.zip")
            if FileManager.default.fileExists(atPath: shared.path) { return shared }
        }
        return nil
    }

    // MARK: Why a game didn't start

    /// The files a set needs that aren't where the core looks, said for the player. Nil when nothing is missing that
    /// this check can see (then the set is probably from another MAME version, or damaged).
    static func missingFiles(for file: URL) -> String? {
        guard let name = Self.name(of: file), let game = table.sets[name] else { return nil }
        let folders = [file.deletingLastPathComponent(), biosFolder, romsFolder]
        func locate(_ set: String) -> URL? {
            for folder in folders {
                for ext in extensions {
                    let url = folder.appendingPathComponent(set + "." + ext)
                    if FileManager.default.fileExists(atPath: url.path) { return url }
                }
            }
            return nil
        }
        // The game, its parents and BIOS, and the device sets: every zip the core may read ROMs from.
        var chain: [String] = []
        var next: String? = name
        while let current = next, !chain.contains(current), chain.count < 8 {
            chain.append(current)
            let set = table.sets[current]
            if let bios = set?.bios, !chain.contains(bios) { chain.append(bios) }
            next = set?.parent
        }
        let devices = game.devices
        var available = Set<UInt32>()
        var absent: [String] = []
        var unreadable = false
        for set in chain + devices {
            guard let url = locate(set) else {
                if set != name { absent.append(set) }
                continue
            }
            guard let files = archiveFiles(url) else {
                unreadable = true
                continue
            }
            for entry in files { available.insert(entry.crc) }
        }
        // A BIOS set's own ROMs count too (alg_bios is one Kickstart ROM): a game zip never holds them.
        let biosROMs = chain.compactMap { table.sets[$0] }.filter { $0.x == "bios" }.flatMap(\.crcs)
        let required = Set(game.crcs + devices.flatMap { table.sets[$0]?.crcs ?? [] } + biosROMs)
        let missing = required.subtracting(available)
        var lines: [String] = []
        if !absent.isEmpty, !missing.isEmpty {
            let named = absent.map { set in
                return "\(set).zip (\(table.sets[set]?.title ?? set))"
            }
            lines.append(String(format: "It also needs %@. Add them like games: BIOS and device sets are kept for every arcade game.".localized,
                                named.joined(separator: ", ")))
        }
        if !missing.isEmpty, !unreadable {
            lines.append(String(format: "%lld of its %lld ROM files are missing or don't match MAME %@.".localized,
                                missing.count, required.count, mameVersion))
        }
        // Disc images (CPS3 CDs, laserdiscs): added with the games or from the game's page (ArcadeDisks).
        let disks = missingDisks(for: name, gameFolder: file.deletingLastPathComponent())
        if !disks.isEmpty, disks.allSatisfy({ game.undumpedDisks.contains($0) }) {
            lines.append("MAME has no good dump of this game's laserdisc yet, so it can't run.".localized)
        } else if !disks.isEmpty {
            lines.append(String(format: "It also needs its disc image, %@.chd. Add it with Add CHD on the game's page, or with your games.".localized,
                                disks.joined(separator: ".chd, ")))
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// The message for an arcade game the core couldn't start.
    static func loadProblem(for file: URL) -> String {
        let name = file.deletingPathExtension().lastPathComponent
        guard let game = set(for: file) else {
            return String(format: "MAME %@ doesn't know a game called %@. Arcade games are ZIP files named the way MAME names them (sf2.zip, mslug.zip).".localized,
                          mameVersion, file.lastPathComponent)
        }
        if let missing = missingFiles(for: file) {
            return String(format: "%@ (%@) couldn't start. %@".localized, game.title, name, missing)
        }
        return String(format: "%@ (%@) couldn't start. The ROM set may be from a different MAME version (this one runs %@ sets) or damaged.".localized,
                      game.title, name, mameVersion)
    }
}
