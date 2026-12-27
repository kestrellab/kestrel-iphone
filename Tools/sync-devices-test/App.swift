// Syncs with two other devices at once, over the real Wi-Fi protocol (server.py), and checks what each ends up with.
import SwiftUI

@main struct SyncDevicesApp: App {
    @State private var sync = CloudSync()
    @State private var library = LibraryStore()
    @State private var started = false
    var body: some Scene {
        WindowGroup {
            NavigationStack { CloudSyncView() }
                .environment(sync)
                .preferredColorScheme(.dark)
                .task {
                    guard !started else { return }
                    started = true
                    await Checks(sync: sync, library: library).run()
                }
        }
    }
}

/// Another device, as its folder shows it: it writes its own list and files there, as Kestrel Lab on it would.
struct Other {
    let name: String
    let root: URL
    let id = UUID()
    var catalog: SyncCatalog

    init(_ name: String, in folder: URL) {
        self.name = name
        root = folder.appendingPathComponent(name)
        catalog = SyncCatalog(writer: id)
        catalog.format = 2
    }

    func put(_ data: Data, at path: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    mutating func publish() throws {
        catalog.generation += 1
        try put(JSONEncoder().encode(catalog), at: SyncLayout.catalog(.main, deviceName: name, id: id))
    }

    /// The lists of every device in this folder.
    func lists() throws -> [SyncCatalog] {
        let folder = root.appendingPathComponent("Devices")
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).compactMap {
            try? JSONDecoder().decode(SyncCatalog.self, from: Data(contentsOf: $0.appendingPathComponent("catalog.json")))
        }
    }

    func heads() throws -> [SaveRevision] {
        SaveRevision.heads(try lists().compactMap { $0.saves[SyncSlot.consoleKey]?[Checks.slot] })
    }

    /// The player saves here, having synced (`knowing` what is in the folder) or not.
    mutating func play(_ text: String, knowing: Bool) throws {
        let data = Data(text.utf8), blob = Checks.blob(data)
        let mine = catalog.saves[SyncSlot.consoleKey]?[Checks.slot]
        var clock = SaveRevision.joinedClock(knowing ? try heads() + [mine].compactMap { $0 } : [mine].compactMap { $0 })
        clock[id, default: 0] += 1
        try put(data, at: SyncLayout.save(system: nil, title: "Console storage", slot: Checks.slot, file: "00000001/main", device: name, date: Date(), hash: blob.hash))
        catalog.saves[SyncSlot.consoleKey, default: [:]][Checks.slot] =
            SaveRevision(id: UUID(), writer: id, deviceName: name, clock: clock, date: Date(), files: ["00000001/main": blob])
        try publish()
    }

    /// From here on it says when its own lists change, as the current versions do.
    func tells() throws { try Data(id.uuidString.utf8).write(to: URL(fileURLWithPath: root.path + ".own")) }
    /// How often it was asked for its name.
    var asked: Int { (try? Data(contentsOf: URL(fileURLWithPath: root.path + ".asked")))?.count ?? 0 }

    func off(_ value: Bool) {
        let flag = URL(fileURLWithPath: root.path + ".off")
        if value { try? Data().write(to: flag) } else { try? FileManager.default.removeItem(at: flag) }
    }
}

@MainActor final class Checks {
    /// Omega Ruby's in-game save.
    nonisolated static let slot = "3ds/" + String(repeating: "0", count: 32) + "/" + String(repeating: "0", count: 32) + "/title/00040000/0011c400/data"
    let sync: CloudSync, library: LibraryStore
    var lines: [String] = [], failed = 0

    init(sync: CloudSync, library: LibraryStore) { self.sync = sync; self.library = library }

    nonisolated static func blob(_ data: Data) -> SyncBlob {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try! SyncBlob.read(url)
    }

    func check(_ what: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        lines.append((ok ? "ok    " : "FAIL  ") + what + (ok ? "" : ": " + detail()))
        if !ok { failed += 1 }
    }

    var file: URL {
        URL.applicationSupportDirectory.appendingPathComponent("System/Azahar/sdmc/Nintendo 3DS/" + Self.slot.dropFirst(4) + "/00000001/main")
    }
    var local: String { (try? String(contentsOf: file, encoding: .utf8)) ?? "none" }
    func save(_ text: String) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file, options: .atomic)
    }
    /// The one save in a device's folder, or how many there are to choose from.
    func there(_ other: Other, is text: String) -> Bool {
        guard let heads = try? other.heads(), !heads.isEmpty else { return false }
        return heads.allSatisfy { $0.files["00000001/main"] == Self.blob(Data(text.utf8)) }
    }

    func settled() async {
        try? await Task.sleep(for: .milliseconds(100))
        while sync.isWorking || sync.signingIn { try? await Task.sleep(for: .milliseconds(50)) }
    }
    func syncAll() async { sync.syncNow(); await settled() }

    func run() async {
        let environment = ProcessInfo.processInfo.environment
        let out = URL(fileURLWithPath: environment["SYNC_OUT"]!)
        let folder = URL(fileURLWithPath: environment["SYNC_FOLDER"]!)
        do {
            switch environment["SYNC_ROLE"] {
            case "host": try await host(folder)
            case "guest": try await guest(folder)
            default: try await scenario(folder)
            }
        } catch { check("the test ran", false, "\(error)") }
        lines.append(failed == 0 ? "All passed" : "\(failed) FAILED")
        try? (lines.joined(separator: "\n") + "\n").write(to: out, atomically: true, encoding: .utf8)
    }

    func scenario(_ folder: URL) async throws {
        // Settings from the version with one connection.
        let old = UUID()
        let settings = """
        {"connection":{"id":"\(old.uuidString)","service":"wifi","folderName":"OLDPC","host":"127.0.0.9"},"automatic":false,"lastSync":0,\
        "waitsToStart":false,"devices":[{"id":"\(old.uuidString)","name":"iPhone","games":3,"isThis":true}],"forgetting":["\(UUID().uuidString)"]}
        """
        let settingsFile = URL.applicationSupportDirectory.appendingPathComponent("CloudSync/settings.json")
        try FileManager.default.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(settings.utf8).write(to: settingsFile)
        let earlier = CloudSync()
        check("an existing pairing is kept", earlier.connections.map(\.id) == [old] && !earlier.waitsToStart && earlier.devices.count == 1,
              "\(earlier.connections) \(earlier.problem ?? "")")
        try FileManager.default.removeItem(at: settingsFile)

        sync.attach(library)
        sync.setAutomatic(false)
        var pc = Other("PC", in: folder), tablet = Other("Tablet", in: folder)
        // A game on the PC, with the time played there.
        let rom = Data("a small game".utf8), romBlob = Self.blob(rom)
        let game = SyncedGame(title: "Small Game", system: "snes", launch: "small.sfc", files: ["small.sfc": romBlob])
        try pc.put(rom, at: SyncLayout.game(system: "snes", title: "Small Game", file: "small.sfc", multiFile: false, hash: romBlob.hash))
        pc.catalog.games[game.key] = game
        for (other, seconds) in [(pc, 100.0), (tablet, 50.0)] {
            var play = SyncPlayCatalog(device: UUID())
            play.games[game.key] = SyncPlayRecord(lastPlayed: Date(timeIntervalSinceNow: -60), seconds: seconds)
            try other.put(JSONEncoder().encode(play), at: SyncLayout.deviceFolder(name: other.name, id: other.id) + "/" + play.name)
        }
        try pc.play("pc 1", knowing: false)
        try tablet.publish()

        await sync.connectPC(nil, address: "127.0.0.2", code: "ZZZZ9999")
        check("a wrong code doesn't pair", sync.connections.isEmpty && sync.problem != nil)
        await sync.connectPC(nil, address: "127.0.0.2", code: "abcd 2345")
        check("the PC pairs", sync.connections.compactMap(\.folderName) == ["PC"] && sync.waitsToStart, sync.problem ?? "")
        await syncAll()
        check("the PC's save arrives", local == "pc 1", local + " " + (sync.problem ?? ""))
        check("the PC's game arrives", library.games.map(\.title) == ["Small Game"])

        await sync.connectPC(nil, address: "127.0.0.3", code: "ABCD2345")
        check("the tablet is added beside it", sync.connections.compactMap(\.folderName) == ["PC", "Tablet"], sync.problem ?? "")
        check("only the tablet waits to start", sync.waiting == [sync.connections.last!.id])
        check("this device has an ID of its own with each", Set(sync.connections.map(\.id)).count == 2)
        await syncAll()
        check("the PC's save reaches the tablet", there(tablet, is: "pc 1"), sync.problem ?? "")
        check("the PC's game reaches the tablet", try tablet.lists().contains { $0.writer != tablet.id && $0.games[game.key] != nil })
        check("time played on both counts", library.games.first?.otherDevicesPlaySeconds == 150, "\(library.games.first?.otherDevicesPlaySeconds ?? -1)")
        check("no problem is shown", sync.problem == nil, sync.problem ?? "")

        try tablet.play("tablet 2", knowing: true)
        await syncAll()
        check("the tablet's save arrives", local == "tablet 2", local)
        check("and reaches the PC in the same sync", there(pc, is: "tablet 2"))
        check("with nothing to choose", sync.conflicts.isEmpty)

        try save("phone 3")
        await syncAll()
        check("a save made here reaches both", there(pc, is: "phone 3") && there(tablet, is: "phone 3"))

        let before = try (pc.lists() + tablet.lists()).map(\.generation)
        await syncAll()
        await syncAll()
        check("syncing again changes no list", try (pc.lists() + tablet.lists()).map(\.generation) == before)

        pc.off(true)
        try tablet.play("tablet 4", knowing: true)
        await syncAll()
        check("with the PC off, the tablet still syncs", local == "tablet 4", local)
        check("the PC shows as not reachable, without an error", sync.problem == nil && sync.placeNotes[sync.connections[0].id] != nil, sync.problem ?? "no note")
        pc.off(false)
        await syncAll()
        check("the PC catches up once it is back", there(pc, is: "tablet 4") && sync.placeNotes.isEmpty)
        pc.off(true); tablet.off(true)
        await syncAll()
        check("with both off, it says so", sync.problem?.contains("PC, Tablet") ?? false, sync.problem ?? "nothing")
        pc.off(false); tablet.off(false)

        try pc.play("pc 5", knowing: true)
        try tablet.play("tablet 5", knowing: true)
        await syncAll()
        check("saves made on both are left to the player", sync.conflicts.count == 1, "\(sync.conflicts.count)")
        if let conflict = sync.conflicts.first, let version = conflict.versions.first(where: { $0.deviceName == "Tablet" }) {
            sync.choose(conflict, version)
            await settled()
        }
        check("the chosen one is here and on both", local == "tablet 5" && there(pc, is: "tablet 5") && there(tablet, is: "tablet 5"), local)
        check("and nothing is left to choose", sync.conflicts.isEmpty)

        SyncDeviceName.chosen = "Sam/Blue: phone"
        try save("phone 6")
        await syncAll()
        let devices = pc.root.appendingPathComponent("Devices")
        let names = try FileManager.default.contentsOfDirectory(atPath: devices.path)
            .filter { FileManager.default.fileExists(atPath: devices.appendingPathComponent($0 + "/catalog.json").path) }
        check("the other devices see the name given here", names.contains { $0.hasPrefix("Sam Blue") } && names.count == 2, "\(names)")

        let reopened = CloudSync()
        check("both are kept after a restart", reopened.connections.map(\.id) == sync.connections.map(\.id) && !reopened.waitsToStart && reopened.problem == nil)

        let ids = sync.connections.map(\.id)
        await sync.connectPC(nil, address: "127.0.0.2", code: "ABCD2345")
        await settled()
        check("pairing the PC again keeps its place", sync.connections.map(\.id) == ids && sync.problem == nil, sync.problem ?? "")

        sync.disconnect(sync.connections[0])
        check("the PC can be removed alone", sync.connections.compactMap(\.folderName) == ["Tablet"])
        try tablet.play("tablet 7", knowing: true)
        await syncAll()
        check("the tablet still syncs after that", local == "tablet 7" && sync.problem == nil, sync.problem ?? local)
        await sync.connectPC(nil, address: "127.0.0.2", code: "ABCD2345")
        check("the PC comes back under the same ID", Set(sync.connections.map(\.id)) == Set(ids))
        await syncAll()
        // Its record of what it had seen there went with the pairing, so a save that differs is asked about, never replaced.
        check("a save that differs there is asked about", sync.conflicts.count == 1 && local == "tablet 7", "\(sync.conflicts.count) \(local)")
        if let conflict = sync.conflicts.first, let version = conflict.versions.first(where: { $0.files["00000001/main"] == Self.blob(Data("tablet 7".utf8)) }) {
            sync.choose(conflict, version)
            await settled()
        }
        check("and the chosen one is on both", there(pc, is: "tablet 7") && there(tablet, is: "tablet 7") && sync.conflicts.isEmpty && local == "tablet 7", local)

        // Automatic sync, with the app open: nothing below asks for a sync.
        func until(_ seconds: Double, _ done: () -> Bool) async -> Bool {
            let end = Date(timeIntervalSinceNow: seconds)
            while Date() < end { if done() { await settled(); return true }; try? await Task.sleep(for: .milliseconds(50)) }
            return done()
        }
        sync.watchInterval = 0.5
        sync.setAutomatic(true)
        sync.foreground(true)
        try? await Task.sleep(for: .seconds(3))
        await settled()
        let old2 = pc.asked
        try? await Task.sleep(for: .seconds(3))
        check("a version that doesn't say when it changed isn't asked again and again", pc.asked == old2, "\(pc.asked - old2)")
        try pc.tells(); try tablet.tells()
        await syncAll()
        try pc.play("pc 8", knowing: true)
        check("a game closed on the PC syncs by itself", await until(15) { local == "pc 8" }, local)
        check("and reaches the tablet", await until(5) { there(tablet, is: "pc 8") })
        try? await Task.sleep(for: .seconds(4))
        try tablet.play("tablet 9", knowing: true)
        check("a game closed on the tablet too", await until(15) { local == "tablet 9" && there(pc, is: "tablet 9") }, local)
        try? await Task.sleep(for: .seconds(4))
        let still = sync.lastSync
        try? await Task.sleep(for: .seconds(4))
        check("with nothing new it doesn't sync", sync.lastSync == still)

        let playing = UUID()
        sync.beginPlaying(playing)
        let quiet = pc.asked
        try pc.play("pc 10", knowing: true)
        try? await Task.sleep(for: .seconds(4))
        check("nothing happens during a game here", local == "tablet 9" && pc.asked == quiet, local)
        sync.endPlaying(playing)
        check("it arrives after the game", await until(15) { local == "pc 10" }, local)

        try? await Task.sleep(for: .seconds(4))
        tablet.off(true)
        await syncAll()
        try tablet.play("tablet 11", knowing: true)
        tablet.off(false)
        check("a device that comes back is noticed", await until(20) { local == "tablet 11" }, local)

        sync.foreground(false)
        await settled()
        let closed = pc.asked
        try pc.play("pc 12", knowing: true)
        try? await Task.sleep(for: .seconds(3))
        check("with the app put away nothing is asked", local == "tablet 11" && pc.asked == closed, local)
        sync.foreground(true)
        check("and it arrives when the app is opened", await until(15) { local == "pc 12" }, local)
        sync.setAutomatic(false)
        try? await Task.sleep(for: .seconds(2))
        await settled()
        try pc.play("pc 13", knowing: true)
        try? await Task.sleep(for: .seconds(3))
        check("with automatic sync off it stays as it is", local == "pc 12", local)
        check("no problem is shown at the end", sync.problem == nil && sync.conflicts.isEmpty, sync.problem ?? "\(sync.conflicts.count) to choose")
    }
}
