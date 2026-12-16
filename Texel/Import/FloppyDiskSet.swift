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

    private static func sideNumber(_ text: String) -> Int {
        let c = text.lowercased()
        if let n = Int(c) { return n }
        return Int((c.unicodeScalars.first?.value ?? 97) - 96)
    }

    private static func member(_ game: StagedGame) -> Member? {
        let name = game.primary.deletingPathExtension().lastPathComponent
        let range = NSRange(name.startIndex..., in: name)
        // The last disk tag in the name is the one that counts ("Disk Utility (Disk 2 of 2)").
        guard let match = tag.matches(in: name, range: range).last, let whole = Range(match.range, in: name) else { return nil }
        func group(_ i: Int) -> String? { Range(match.range(at: i), in: name).map { String(name[$0]) } }
        let disk = group(1).flatMap { Int($0) } ?? 1
        let side = (group(2) ?? group(3) ?? group(4)).map(sideNumber) ?? 0
        guard group(1) != nil || side > 0 else { return nil }
        let rest = name.replacingCharacters(in: whole, with: " ")
            .lowercased().split(whereSeparator: { $0 == " " || $0 == "_" }).joined(separator: " ")
        return Member(game: game, key: game.system.rawValue + "|" + game.primary.pathExtension.lowercased() + "|" + rest,
                      disk: disk, side: side)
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

    private static func makePlaylist(_ disks: [StagedGame], in scratch: URL) -> StagedGame? {
        let fm = FileManager.default
        let folder = scratch.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let first = disks[0]
        let range = NSRange(first.title.startIndex..., in: first.title)
        let stem = tag.stringByReplacingMatches(in: first.title, range: range, withTemplate: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -_·"))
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
