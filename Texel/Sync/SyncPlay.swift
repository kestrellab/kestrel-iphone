import Foundation

/// Play history in the cloud library: each installation writes only its own `play-<device>.json`, listing, for every
/// game it has (by the game's sync key, so it matches the same ROM on every device), when the game was last played
/// and how long it has been played on that installation.
///
/// Nothing is ever merged inside one file, so two devices can't overwrite each other:
/// - Last played on any device = the latest date in all the files.
/// - Total play time = the sum over devices of each device's own time. Each device only reports time it counted
///   itself, so nothing is counted twice. (Taking the largest would lose time played on the other devices.)
/// The device ID is kept apart from the sync connection, so disconnecting and connecting again doesn't count the same
/// time under a second name. After a reinstall the device gets a new ID and starts from zero; its old file still counts.
///
/// Earlier builds skip `.json` files they don't recognise, and never delete them.
struct SyncPlayCatalog: Codable, Equatable {
    var format = 1
    let device: UUID
    var games: [String: SyncPlayRecord] = [:]

    static let prefix = "play-"
    var name: String { Self.prefix + device.uuidString + ".json" }

    /// The device ID in a play file's name, or nil when the name isn't one. Format 1 keeps it at the top of the folder,
    /// format 2 in the device's folder (`Devices/<device> [<UUID>]/play-<UUID>.json`).
    static func device(fromName path: String) -> UUID? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || (parts.count == 3 && parts[0] == SyncLayout.devices && SyncLayout.parseCatalog(parts[0] + "/" + parts[1] + "/catalog.json") != nil)
        else { return nil }
        let name = String(parts.last!)
        guard name.hasPrefix(prefix), name.hasSuffix(".json"),
              let id = UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(5))),
              name == prefix + id.uuidString + ".json" else { return nil }
        return id
    }

    /// Whether a downloaded file is one this build understands, with sane values. Others are ignored, not fatal.
    func valid(named path: String, device: UUID) -> Bool {
        guard format == 1, device == self.device, path.split(separator: "/").last.map(String.init) == name else { return false }
        return games.allSatisfy { key, record in
            key.utf8.count == 64 && key.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
                && record.seconds.isFinite && record.seconds >= 0 && record.seconds < 1e9
        }
    }

    /// Two copies of one device's history, from two sync folders. Its times only grow, so the larger is the later.
    func joined(with other: Self) -> Self {
        var result = self
        result.games.merge(other.games) { first, second in
            SyncPlayRecord(lastPlayed: [first.lastPlayed, second.lastPlayed].compactMap { $0 }.max(), seconds: max(first.seconds, second.seconds))
        }
        return result
    }

    /// This installation's play-history ID, made on first use.
    static var thisDevice: UUID {
        let key = "cloudSync.playDevice"
        if let text = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: text) { return id }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }
}

struct SyncPlayRecord: Codable, Equatable {
    var lastPlayed: Date?
    var seconds: Double
}

/// What one sync learned about a local game's play history (LibraryStore.applySyncedPlay).
struct SyncPlayUpdate: Equatable {
    /// This device's own time, as the cloud remembers it.
    var ownSeconds: Double
    /// The sum of every other device's time.
    var otherSeconds: Double
    /// The latest play on any device.
    var lastPlayed: Date?
}
