import Foundation

/// A computer game that came on several floppy disks (Ultima IV (Disk 1 of 4).dsk, ... (Disk 2 Side B).woz) is added
/// as one game: a playlist of its disks, which the core's disk control swaps between (Change disk in the game menu).
/// Only files whose names say which disk they are, with nothing else in the name different, are joined.
enum FloppyDiskSet {
    /// "(Disk 2 of 4)", "Disk 2", "(Disk 1 Side B)", "(Side A)", "Side 2", "_disk2", "- Disk 3", and a disk's own side
    /// after a disk tag ("(Disk 1 of 2)(Side B)").
    private static let tag = try! NSRegularExpression(pattern:
        #"(?i)[\s_.-]*[(\[]?\s*(?:(?<![a-z0-9])(?:disk|disc|dsk)\s*0*(\d+)(?:\s*of\s*\d+)?(?:[\s,_-]*side\s*([a-d1-4])(?![a-z0-9]))?|(?<![a-z0-9])side\s*([a-d1-4])(?![a-z0-9]))\s*[)\]]?(?:\s*[(\[]\s*side\s*([a-d1-4])\s*[)\]])?"#)

    private struct Member {
        let game: StagedGame
        let key: String
        let disk: Int
        let side: Int
    }

    /// Where a disk belongs in its set.
    private struct Place: Hashable, Comparable {
        let disk: Int
        let side: Int
        static func < (a: Place, b: Place) -> Bool { (a.disk, a.side) < (b.disk, b.side) }
    }

    private static func sideNumber(_ text: String) -> Int {
        let c = text.lowercased()
        if let n = Int(c) { return n }
        return Int((c.unicodeScalars.first?.value ?? 97) - 96)
    }

    private static func member(_ game: StagedGame) -> Member? {
        guard let (key, place) = identify(game.primary, system: game.system) else { return nil }
        return Member(game: game, key: key, disk: place.disk, side: place.side)
    }

    /// The set a disk's name puts it in, and which of its disks it is. Nil when the name doesn't say.
    private static func identify(_ file: URL, system: GameSystem) -> (key: String, place: Place)? {
        let name = file.deletingPathExtension().lastPathComponent
        let range = NSRange(name.startIndex..., in: name)
        // The last disk tag in the name is the one that counts ("Disk Utility (Disk 2 of 2)").
        guard let match = tag.matches(in: name, range: range).last, let whole = Range(match.range, in: name) else { return nil }
        func group(_ i: Int) -> String? { Range(match.range(at: i), in: name).map { String(name[$0]) } }
        let disk = group(1).flatMap { Int($0) } ?? 1
        let side = (group(2) ?? group(3) ?? group(4)).map(sideNumber) ?? 0
        guard group(1) != nil || side > 0 else { return nil }
        let rest = name.replacingCharacters(in: whole, with: " ")
            .lowercased().split(whereSeparator: { $0 == " " || $0 == "_" }).joined(separator: " ")
        return (system.rawValue + "|" + file.pathExtension.lowercased() + "|" + rest, Place(disk: disk, side: side))
    }

    /// The floppy computers whose cores open an .m3u of disks. DOS games are folders and CD images, not disk sets.
    private static func joins(_ system: GameSystem) -> Bool {
        system.isComputer && system != .dos && RomIdentifier.coreExtensions[system]?.contains("m3u") == true
    }

    static func combine(_ games: [StagedGame], in scratch: URL) -> [StagedGame] {
        let members = games.filter { joins($0.system) && $0.root == nil && $0.extras.isEmpty }.compactMap(member)
        var replacements: [UUID: StagedGame] = [:]
        var consumed: Set<UUID> = []
        for set in Dictionary(grouping: members, by: \.key).values where set.count > 1 {
            let ordered = set.sorted { ($0.disk, $0.side) < ($1.disk, $1.side) }
            // Two copies of the same disk leave the files to be reviewed one by one.
            guard Set(ordered.map { "\($0.disk).\($0.side)" }).count == ordered.count,
                  let combined = makePlaylist(ordered.map(\.game), in: scratch) else { continue }
            replacements[ordered[0].game.id] = combined
            consumed.formUnion(ordered.dropFirst().map(\.game.id))
        }
        return games.compactMap { consumed.contains($0.id) ? nil : replacements[$0.id] ?? $0 }
    }

    // MARK: A disk added after the rest of its game

    /// A game whose disks may be joined by more: one in the library, or one further up the review list.
    struct Holder {
        let id: UUID
        let title: String
        let system: GameSystem
        let file: URL
    }

    enum Fit {
        /// Not a numbered floppy disk: nothing here applies.
        case notADisk
        /// No game holds other disks of this set.
        case alone
        /// A game already holds every one of these disks.
        case present
        /// This game holds other disks of the set, and these belong with it.
        case joins(Holder)
    }

    /// The disks of one game: the file itself, or the ones its playlist lists. Nil when a name doesn't say which disk
    /// it is, or for a playlist with more in it than disk names (labels, save disks), which is left as its maker wrote it.
    private static func disks(of file: URL, system: GameSystem) -> (key: String, files: [Place: URL])? {
        guard joins(system) else { return nil }
        var images = [file]
        if file.pathExtension.lowercased() == "m3u" {
            guard let text = try? String(contentsOf: file, encoding: .utf8),
                  let listed = try? DiscFiles.companions(of: file), !listed.isEmpty else { return nil }
            let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard lines == listed.map(\.lastPathComponent) else { return nil }
            images = listed
        }
        var key: String?
        var files: [Place: URL] = [:]
        for image in images {
            guard let (own, place) = identify(image, system: system), key == nil || key == own, files[place] == nil else { return nil }
            key = own
            files[place] = image
        }
        guard let key else { return nil }
        return (key: key, files: files)
    }

    static func fit(_ file: URL, system: GameSystem, among holders: [Holder]) -> Fit {
        guard let new = disks(of: file, system: system) else { return .notADisk }
        let places = Set(new.files.keys)
        let related = holders.filter { $0.system == system }.compactMap { holder -> (holder: Holder, places: Set<Place>)? in
            guard let own = disks(of: holder.file, system: system), own.key == new.key else { return nil }
            return (holder, Set(own.files.keys))
        }
        if related.contains(where: { places.isSubset(of: $0.places) }) { return .present }
        // Sides added as games of their own by earlier versions: the one with the first disk takes the rest.
        guard let first = related.min(by: { ($0.places.min() ?? Place(disk: .max, side: 0)) < ($1.places.min() ?? Place(disk: .max, side: 0)) })
        else { return .alone }
        return .joins(first.holder)
    }

    /// Copies the disks `existing` lacks from `added` into its folder and lists them all, in order, in a playlist there.
    /// The disks already there stay as they are, so the game's own copies of them (its saves) still match. The playlist
    /// is written last: if anything fails, the game is as it was.
    static func join(_ added: URL, to existing: URL, system: GameSystem) throws -> (fileName: String, sizeBytes: Int64) {
        let fm = FileManager.default
        guard let old = disks(of: existing, system: system), let new = disks(of: added, system: system), old.key == new.key
        else { throw CocoaError(.fileReadCorruptFile) }
        let folder = existing.deletingLastPathComponent()
        var all = old.files
        var copied: [URL] = []
        do {
            for (place, file) in new.files where all[place] == nil {
                let target = folder.appendingPathComponent(file.lastPathComponent)
                try fm.copyItem(at: file, to: target) // Never replaces a file: it throws if one has this name.
                copied.append(target)
                all[place] = target
            }
            let ordered = all.sorted { $0.key < $1.key }.map(\.value)
            var playlist = existing
            if existing.pathExtension.lowercased() != "m3u" {
                let title = untagged(existing.deletingPathExtension().lastPathComponent)
                playlist = folder.appendingPathComponent((title.isEmpty ? "Disks" : title) + ".m3u")
                guard !fm.fileExists(atPath: playlist.path) else { throw CocoaError(.fileWriteFileExists) }
            }
            let text = ordered.map(\.lastPathComponent).joined(separator: "\n") + "\n"
            let size = ordered.reduce(Int64(text.utf8.count)) { total, file in
                total + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            try text.write(to: playlist, atomically: true, encoding: .utf8)
            return (playlist.lastPathComponent, size)
        } catch {
            copied.forEach { try? fm.removeItem(at: $0) }
            throw error
        }
    }

    /// A title without the part that says which disk it is.
    static func untagged(_ title: String) -> String {
        tag.stringByReplacingMatches(in: title, range: NSRange(title.startIndex..., in: title), withTemplate: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -_·"))
    }

    private static func makePlaylist(_ disks: [StagedGame], in scratch: URL) -> StagedGame? {
        let fm = FileManager.default
        let folder = scratch.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let first = disks[0]
        let stem = untagged(first.title)
        let title = stem.isEmpty ? first.title : stem
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            var files: [URL] = []
            for disk in disks {
                // The disks keep their own names, so the game menu and the core show which one is in the drive.
                let file = folder.appendingPathComponent(disk.primary.lastPathComponent)
                // Both locations belong to this import's staging area on the same volume.
                do { try fm.linkItem(at: disk.primary, to: file) }
                catch { try fm.copyItem(at: disk.primary, to: file) }
                files.append(file)
            }
            let playlist = folder.appendingPathComponent(title.replacingOccurrences(of: "/", with: "-") + ".m3u")
            let text = files.map(\.lastPathComponent).joined(separator: "\n") + "\n"
            try text.write(to: playlist, atomically: true, encoding: .utf8)
            return StagedGame(title: title, originalName: title, system: first.system, primary: playlist,
                              extras: files, sizeBytes: disks.reduce(Int64(text.utf8.count)) { $0 + $1.sizeBytes },
                              source: first.source, isDuplicate: false, include: true)
        } catch {
            try? fm.removeItem(at: folder)
            return nil
        }
    }
}
