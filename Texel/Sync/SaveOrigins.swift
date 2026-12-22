import Foundation

/// Which of this device's save states another device made, as the last sync pass left them.
///
/// The sync journal already knows: each save's revision carries the name of the device that wrote it. The journal files
/// that under a hash of the game's files, which a screen listing saves can't afford to work out, so every pass also
/// writes this small summary keyed by the library's own game ids (`CloudSync.synchronize`).
struct SaveOrigins: Codable, Equatable {
    struct Origin: Codable, Equatable {
        /// The other device's name, as it appears in Settings › Cloud Sync.
        var device: String
        /// When that device made the save. Sync gives the installed file this date, so a slot saved over here no
        /// longer matches and stops naming the other device.
        var date: Date
    }

    /// Library game id → slot name ("manual-3", "auto-12") → where it came from.
    var games: [String: [String: Origin]] = [:]

    init() {}

    /// The save states in this device's sync journal that were written by another device.
    init(journal: SyncJournal, writer: UUID) {
        for (key, slots) in journal.seen {
            guard let game = journal.installed[key] else { continue }
            for (name, revision) in slots
            where SyncSlot.isState(name) && revision.writer != writer && !revision.files.isEmpty && !revision.deviceName.isEmpty {
                games[game.uuidString, default: [:]][name] = Origin(device: revision.deviceName, date: revision.date)
            }
        }
    }

    /// These, and the ones noted earlier for other saves. One that no longer fits its save is told by its date.
    func adding(_ earlier: SaveOrigins) -> SaveOrigins {
        var result = self
        for (game, slots) in earlier.games { result.games[game, default: [:]].merge(slots) { now, _ in now } }
        return result
    }

    /// The device `slot` came from: nil for a save made here, or one saved over here since it arrived.
    func device(for slot: SaveSlot) -> String? {
        guard let origin = games[slot.gameID.uuidString]?[slot.id],
              abs(origin.date.timeIntervalSince(slot.date)) < 1 else { return nil }
        return origin.device
    }

    // MARK: On disk

    static func url(support: URL = .applicationSupportDirectory) -> URL {
        support.appendingPathComponent("CloudSync", isDirectory: true).appendingPathComponent("SaveOrigins.json")
    }

    /// Nothing written yet reads as "every save was made here".
    static func load(support: URL = .applicationSupportDirectory) -> SaveOrigins {
        guard let data = try? Data(contentsOf: url(support: support)),
              let saved = try? JSONDecoder().decode(SaveOrigins.self, from: data) else { return SaveOrigins() }
        return saved
    }

    func save(support: URL = .applicationSupportDirectory) throws {
        let file = Self.url(support: support)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
