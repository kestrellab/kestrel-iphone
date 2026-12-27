// Two iPhones syncing with each other: the app's own sync code on both sides, in two simulators. They take turns through
// files in a folder both can see.
import SwiftUI

extension Checks {
    nonisolated static func bytes(_ count: Int, _ seed: UInt8) -> Data {
        var value = UInt64(seed) + 1
        var data = Data(capacity: count + 8)
        while data.count < count {
            value = value &* 6364136223846793005 &+ 1442695040888963407
            withUnsafeBytes(of: value) { data.append(contentsOf: $0) }
        }
        return data.prefix(count)
    }

    func add(_ title: String, _ data: Data) throws {
        let game = Game(title: title, system: .snes, folder: UUID().uuidString, fileName: title + ".sfc", sizeBytes: Int64(data.count))
        let folder = library.gamesDirectory.appendingPathComponent(game.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent(game.fileName))
        library.games.append(game)
    }
    func has(_ title: String, _ data: Data) -> Bool {
        guard let game = library.games.first(where: { $0.title == title }) else { return false }
        return (try? Data(contentsOf: library.gamesDirectory.appendingPathComponent(game.folder).appendingPathComponent(game.fileName))) == data
    }

    private func until(_ seconds: Double, _ done: () -> Bool) async -> Bool {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end { if done() { return true }; try? await Task.sleep(for: .milliseconds(100)) }
        return done()
    }
    private func say(_ step: String, _ text: String = "x", in folder: URL) throws {
        try Data(text.utf8).write(to: folder.appendingPathComponent(step), options: .atomic)
    }
    private func hear(_ step: String, in folder: URL) async throws -> String {
        let file = folder.appendingPathComponent(step)
        guard await until(120, { FileManager.default.fileExists(atPath: file.path) }) else { throw SyncProblem("the other one never got to “\(step)”") }
        return try String(contentsOf: file, encoding: .utf8)
    }

    private static let big = 70 << 20

    func host(_ folder: URL) async throws {
        let small = Self.bytes(5000, 1), big = Self.bytes(Self.big, 2), back = Self.bytes(Self.big + 1, 3)
        sync.watchInterval = 0.5
        sync.attach(library)
        sync.foreground(true)
        try add("Small", small)
        try add("Big", big)
        try save("host 1")
        check("nobody can connect until it is turned on", !WifiShare.shared.isOpen)
        sync.setSharing(true)
        check("sharing opens", WifiShare.shared.isOpen && sync.share != nil && sync.others.isEmpty, sync.problem ?? WifiShare.shared.problem ?? "")
        try? await Task.sleep(for: .seconds(2))
        check("nothing goes into the folder by itself", SharedSyncFolder.shared.names().isEmpty && sync.waitsToStart)
        await syncAll()
        check("the first sync works", sync.problem == nil, sync.problem ?? "")
        let names = SharedSyncFolder.shared.names()
        check("a big game shows as parts", names.filter { $0.contains("Big") }.count == 3, "\(names)")
        let loose = (FileManager.default.enumerator(atPath: SharedSyncFolder.shared.root.path)?.allObjects as? [String] ?? []).filter { $0.contains(".part-") }
        check("but is kept whole", loose.isEmpty, "\(loose)")
        WifiShare.shared.newCode()
        try say("picture", in: folder)
        _ = try await hear("pictured", in: folder)
        try say("ready", WifiShare.shared.name + "\n" + (WifiShare.shared.code ?? "none"), in: folder)

        _ = try await hear("guest-sent", in: folder)
        check("the other one is paired", WifiShare.shared.phones.count == 1 && WifiShare.shared.code == nil)
        check("its save arrives by itself", await until(30) { local == "guest 2" }, local)
        check("and its big game", await until(30) { has("Back", back) })
        await settled()
        let left = (FileManager.default.enumerator(atPath: SharedSyncFolder.shared.root.path)?.allObjects as? [String] ?? []).filter { $0.contains(".part-") }
        check("which isn't kept twice", left.isEmpty, "\(left)")
        check("the sync shows on the phone's row", WifiShare.shared.phones.first?.lastSync != nil)
        try save("host 3")
        await syncAll()
        try say("host-saved", in: folder)
        _ = try await hear("guest-got-it", in: folder)

        let playing = UUID()
        sync.beginPlaying(playing)
        check("a game here closes the door", !WifiShare.shared.isOpen)
        try say("playing", in: folder)
        _ = try await hear("guest-tried", in: folder)
        sync.endPlaying(playing)
        check("which opens again after it", WifiShare.shared.isOpen)
        try say("played", in: folder)
        _ = try await hear("guest-back", in: folder)
        check("the save made meanwhile arrives", await until(30) { local == "guest 4" }, local)
        await settled()
        let reopened = CloudSync()
        check("it is still on after a restart", reopened.share?.id == sync.share?.id && !reopened.waitsToStart)
        // Changes on both settle: neither keeps setting the other off.
        try? await Task.sleep(for: .seconds(8))
        await settled()
        let last = sync.lastSync
        try? await Task.sleep(for: .seconds(8))
        check("with nothing new neither syncs", sync.lastSync == last)
        check("no problem is shown", sync.problem == nil && sync.conflicts.isEmpty, sync.problem ?? "\(sync.conflicts.count) to choose")
        WifiShare.shared.forget(WifiShare.shared.phones[0])
        try say("forgotten", in: folder)
        _ = try await hear("guest-refused", in: folder)
        await settled()
        sync.setSharing(false)
        check("off again", sync.share == nil && !WifiShare.shared.isOpen && WifiShare.shared.phones.isEmpty)
        check("the folder is gone, the games aren't", SharedSyncFolder.shared.names().isEmpty && has("Big", big) && has("Back", back) && local == "guest 4")
        try say("over", in: folder)
    }

    func guest(_ folder: URL) async throws {
        let small = Self.bytes(5000, 1), big = Self.bytes(Self.big, 2), back = Self.bytes(Self.big + 1, 3)
        sync.watchInterval = 0.5
        sync.attach(library)
        sync.foreground(true)
        let ready = try await hear("ready", in: folder).components(separatedBy: "\n")
        let found = await WifiSync.browse()
        check("the other iPhone is found by its name", found.contains { $0.name == ready[0] }, "\(found.map(\.name)) without \(ready[0])")
        await sync.connectPC(nil, address: "127.0.0.1", code: "ZZZZ9999")
        check("a wrong code doesn't pair", sync.connections.isEmpty && sync.problem != nil)
        await sync.connectPC(found.first { $0.name == ready[0] }, address: "127.0.0.1", code: ready[1].lowercased())
        check("the right one does", sync.connections.map(\.folderName) == [ready[0]], sync.problem ?? "")
        await syncAll()
        check("the save arrives", local == "host 1", local + " " + (sync.problem ?? ""))
        check("the games arrive whole", has("Small", small) && has("Big", big), "\(library.games.map(\.title)) \(sync.problem ?? "")")

        try add("Back", back)
        try save("guest 2")
        await syncAll()
        check("sending works", sync.problem == nil, sync.problem ?? "")
        try say("guest-sent", in: folder)
        _ = try await hear("host-saved", in: folder)
        check("a save made there arrives by itself", await until(30) { local == "host 3" }, local)
        try say("guest-got-it", in: folder)

        _ = try await hear("playing", in: folder)
        await settled()
        try save("guest 4")
        await syncAll()
        check("while a game runs there, it says it can't be reached", sync.problem?.contains(ready[0]) ?? false, sync.problem ?? "nothing")
        try say("guest-tried", in: folder)
        _ = try await hear("played", in: folder)
        await syncAll()
        check("afterwards it syncs again", sync.problem == nil, sync.problem ?? "")
        try say("guest-back", in: folder)
        _ = try await hear("forgotten", in: folder)
        await syncAll()
        check("once removed there it can't sync", sync.problem?.contains("no longer knows") ?? false, sync.problem ?? "nothing")
        check("its games stay", has("Big", big) && has("Back", back) && local == "guest 4", local)
        try say("guest-refused", in: folder)
        _ = try await hear("over", in: folder)
    }
}
