import CryptoKit
import Foundation

/// One pass, owned by a single task. Other devices always write different catalogs, so offline
/// edits can arrive in either order without replacing another player's account of what changed.
final class SyncEngine {
    private let storage: SyncStorage
    private let disk: SyncDisk
    private let writer: UUID
    private let deviceName: String
    private let fm = FileManager.default
    private let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("texel-sync-" + UUID().uuidString)
    private var objects: [String: CloudObject] = [:]
    /// Games in the cloud library that aren't on this device, found by the last run (for choosing which to download).
    private(set) var cloudOnly: [CloudGame] = []
    /// Other devices' games that are on this device too.
    private(set) var cloudHere: [CloudGame] = []
    /// Other devices' system files, the Switch's firmware as one.
    private(set) var cloudFiles: [CloudFile] = []
    /// The system files the player chose one by one (nil: all of them, when that kind is on).
    var files: SyncFileChoice?
    /// Every device with a sync list in the folder, this one included, for Settings › Cloud Sync › Devices.
    private(set) var devices: [SyncDevice] = []
    /// Problems that didn't stop the sync (a BIOS, pack or manual file that couldn't be sent), for the player.
    private(set) var warnings: [String] = []
    /// Told before anything is sent when the games here look like more than fits, so the player can act on it.
    var notice: (@MainActor (String) -> Void)?
    /// What still fits in the storage (nil: not known), and the games that don't.
    private var space: Int64?
    private var noRoom = Set<String>()
    /// Games and bytes sent or fetched in this pass, for the progress shown while syncing.
    let progress = SyncProgress()
    /// Blob paths by the SHA-256 their name carries (format 2 `… [hash].ext`, or format 1 `rom-<hash>` …).
    private var byHash: [String: Set<String>] = [:]
    /// Every catalog object seen, by kind and device, so this device can drop its own old copies after publishing.
    private var catalogObjects: [(kind: SyncLayout.CatalogKind, id: UUID, path: String)] = []
    /// This device's play-history files seen (format 1's flat name, or an earlier device folder).
    private var ownPlayObjects: [String] = []
    private var catalogs: [UUID: SyncCatalog] = [:]
    private var extdataCatalogs: [UUID: SyncCatalog] = [:]
    private var sidecars: [UUID: SyncCatalog] = [:]
    private var ownInlineMiis: SaveRevision?
    /// Every device's play history (SyncPlay), by device ID.
    private var playCatalogs: [UUID: SyncPlayCatalog] = [:]
    private let playDevice = SyncPlayCatalog.thisDevice
    private var own: SyncCatalog
    /// The small files beside the catalogs (SyncOnRequest): the newest of each device's, and where this device's are.
    private var wants: [UUID: SyncWants] = [:]
    private var offers: [UUID: SyncOffers] = [:]
    private var heldSaves: [UUID: SyncHeldSaves] = [:]
    private var ownSides: [(kind: SyncLayout.SideKind, path: String)] = []
    /// This device's saves.json as it was before this pass.
    private var ownHeld: SyncHeldSaves?
    /// Games here that are offered and not sent, and system files the same.
    private var offeredGames: [String: SyncedGame] = [:]
    private var offeredFiles: [String: SyncBlob] = [:]
    /// Whether files are held back until another device asks for them.
    private var holding = false
    /// Devices whose version doesn't know how to ask, so everything chosen is uploaded for them.
    private(set) var olderDevices: [String] = []
    /// A device's offers haven't all arrived: what it offered before may be missing from the lists.
    private(set) var offersLate = false
    /// A save changed here after it was looked at (one imported or restored meanwhile): it was left alone, and the next
    /// pass records it before anything takes its place.
    private(set) var savesChanged = false
    /// Something from another device was put in place here: a save, a game or a system file.
    private(set) var changedHere = false
    /// Play history other connections know of (CloudSync.reports), which counts toward the totals here.
    var playElsewhere: [UUID: SyncPlayCatalog] = [:]
    /// The other devices' play history in this folder.
    var playOfOthers: [UUID: SyncPlayCatalog] { playCatalogs.filter { $0.key != playDevice } }

    init(storage: SyncStorage, disk: SyncDisk, writer: UUID, deviceName: String) {
        self.storage = storage
        self.disk = disk
        self.writer = writer
        self.deviceName = deviceName
        own = SyncCatalog(writer: writer)
    }

    private func temp() -> URL { scratch.appendingPathComponent(UUID().uuidString) }
    /// Where a blob's bytes are in the folder, found by its hash wherever it is (all parts present), preferring a
    /// format-2 path over a format-1 name. Nil when it hasn't been uploaded.
    private func locate(_ blob: SyncBlob) -> String? {
        let complete = (byHash[blob.hash] ?? []).filter { base in
            let parts = SyncParts(name: base, blob: blob)
            return (0..<parts.count).allSatisfy { objects[parts.name($0)] != nil }
        }
        return complete.sorted { (SyncLayout.isLegacy($0) ? 1 : 0, $0) < (SyncLayout.isLegacy($1) ? 1 : 0, $1) }.first
    }

    private func register(_ object: CloudObject) {
        objects[object.name] = object
        let base = SyncLayout.base(object.name).base
        if let hash = SyncLayout.hash(in: base) { byHash[hash, default: []].insert(base) }
    }

    private func missing(_ blob: SyncBlob) -> Bool { locate(blob) == nil }

    /// Whether a game's files still fit, counting them as sent if so. A little is kept for saves and lists.
    private func fits(_ files: [String: SyncBlob], as game: SyncedGame, key: String, taken: Set<String>) -> Bool {
        guard let space else { return true }
        if noRoom.contains(key) { return false }
        var counted = Set<String>(), need: Int64 = 0
        for (file, blob) in files where missing(blob) && !taken.contains(blob.hash) && counted.insert(blob.hash).inserted {
            let parts = SyncParts(name: gameNaming(game)(file, blob), blob: blob)
            for i in 0..<parts.count where objects[parts.name(i)] == nil { need += parts.length(i) }
        }
        guard need <= max(0, space - (200 << 20)) else { noRoom.insert(key); return false }
        self.space = space - need
        return true
    }

    /// Names a new file: `key` is the file's key in its game or slot.
    private typealias Naming = (_ key: String, _ blob: SyncBlob) -> String

    private func gameNaming(_ game: SyncedGame) -> Naming {
        { key, blob in SyncLayout.game(system: game.system, title: game.title, file: key, multiFile: game.files.count > 1, hash: blob.hash) }
    }

    private func saveNaming(key: String, slot: String, date: Date) -> Naming {
        let game = key == SyncSlot.consoleKey ? nil : (own.games[key] ?? offeredGames[key] ?? catalogs.values.lazy.compactMap { $0.games[key] }.first)
        let device = deviceName
        return { file, blob in
            SyncLayout.save(system: game?.system, title: game?.title ?? "Console storage", slot: slot, file: file,
                            device: device, date: date, hash: blob.hash)
        }
    }

    private var partials: URL { disk.stateFile.deletingLastPathComponent().appendingPathComponent("Transfers-" + writer.uuidString) }

    private func readCatalogs() async throws {
        for object in try await storage.list() {
            try Task.checkCancellation()
            // Names from a provider are untrusted. Only generated names become paths or catalog IDs.
            if let device = SyncPlayCatalog.device(fromName: object.name) {
                if device == playDevice { ownPlayObjects.append(object.name) }
                // Play history is a convenience: a file that can't be read is skipped, never a reason to stop syncing.
                let file = temp()
                if (try? await storage.download(object, to: file)) != nil,
                   let data = try? Data(contentsOf: file),
                   let catalog = try? JSONDecoder().decode(SyncPlayCatalog.self, from: data),
                   catalog.valid(named: object.name, device: device) {
                    playCatalogs[device] = catalog
                }
                try Task.checkCancellation()
                objects[object.name] = object
                continue
            }
            if let (kind, id) = SyncLayout.parseSide(object.name) {
                if id == writer { ownSides.append((kind, object.name)) }
                switch kind {
                case .wants: if let file: SyncWants = try await readSide(object, from: id, newerThan: wants[id]) { wants[id] = file }
                case .offers: if let file: SyncOffers = try await readSide(object, from: id, newerThan: offers[id]) { offers[id] = file }
                case .saves: if let file: SyncHeldSaves = try await readSide(object, from: id, newerThan: heldSaves[id]) { heldSaves[id] = file }
                }
            }
            if let (kind, id) = SyncLayout.parseCatalog(object.name) {
                catalogObjects.append((kind, id, object.name))
                let file = temp()
                try await storage.download(object, to: file)
                let catalog: SyncCatalog
                do { catalog = try JSONDecoder().decode(SyncCatalog.self, from: Data(contentsOf: file)) }
                catch let error as DecodingError {
                    // Never skipped: files it names could be cleaned away. Name the device so the player knows which to update.
                    SyncLog.write("unreadable catalog \(object.name): \(error)")
                    let device = object.name.split(separator: "/").dropFirst().first.map(String.init) ?? object.name
                    throw SyncProblem(String(format: "Kestrel Lab couldn’t read the sync list from “%@”. Update Kestrel Lab on that device, then sync again.".localized, device))
                }
                try catalog.validate(kind: kind, id: id)
                // A retried Drive creation, or a renamed device's earlier folder, can leave two copies.
                // The latest generation wins; equal generations must be identical.
                switch kind {
                case .extdata:
                    if try catalog.isNewer(than: extdataCatalogs[id]) { extdataCatalogs[id] = catalog }
                case .miis:
                    if try catalog.isNewer(than: sidecars[id]) { sidecars[id] = catalog }
                case .main:
                    if try catalog.isNewer(than: catalogs[id]) { catalogs[id] = catalog }
                }
            }
            register(object)
        }
        // A list that is gone because the player forgot that device (here or on another device) isn't waited for.
        // `run` keeps the saves that only that list named.
        let forgotten = catalogs.values.compactMap(\.forgotten).reduce(into: disk.journal.forgotten ?? [:]) { $0.merge($1, uniquingKeysWith: max) }
        for (text, last) in forgotten {
            guard let id = UUID(uuidString: text), let known = disk.journal.generations[id], known <= last,
                  (catalogs[id]?.generation ?? 0) < known else { continue }
            disk.journal.generations[id] = nil
            disk.journal.miiGenerations?[id] = nil
            disk.journal.extdataGenerations?[id] = nil
            SyncLog.write("a forgotten device's list is gone: \(text)")
        }
        for (id, generation) in disk.journal.generations where (catalogs[id]?.generation ?? 0) < generation {
            throw SyncListMissing(device: disk.journal.names?[id], gone: id != writer && catalogs[id] == nil ? id : nil, text: "The cloud provider is still catching up with a previous sync. Try again shortly.")
        }
        devices = catalogs.values.map { catalog in
            let path = catalogObjects.first { $0.kind == .main && $0.id == catalog.writer }?.path ?? ""
            return SyncDevice(id: catalog.writer, name: SyncLayout.deviceName(in: path), games: catalog.games.count,
                              isThis: catalog.writer == writer)
        }
        .sorted { ($0.isThis ? 0 : 1, $0.name) < ($1.isThis ? 0 : 1, $1.name) }
        disk.journal.names = (disk.journal.names ?? [:]).merging(devices.map { ($0.id, $0.name) }) { $1 }
        try joinSides()
        for (id, catalog) in catalogs { disk.journal.generations[id] = catalog.generation }
        for (id, generation) in disk.journal.miiGenerations ?? [:] where (sidecars[id]?.generation ?? 0) < generation {
            throw SyncListMissing(device: disk.journal.names?[id], text: "The cloud provider is still catching up with Wii Mii changes. Try again shortly.")
        }
        ownInlineMiis = catalogs[writer]?.miis
        for (id, sidecar) in sidecars {
            // Early versions stored the revision in the main catalog. A newer revision from
            // either representation wins, including a deletion with an empty file map.
            let inline = catalogs[id]?.miis.map { SyncCatalog(miis: $0) }
            if try sidecar.isNewer(than: inline) {
                catalogs[id, default: SyncCatalog(writer: id)].saves[SyncSlot.consoleKey, default: [:]][SyncSlot.wiiMiis] = sidecar.miis
            }
        }
        if !sidecars.isEmpty { disk.journal.miiGenerations = sidecars.mapValues(\.generation) }
        for (id, generation) in disk.journal.extdataGenerations ?? [:] where (extdataCatalogs[id]?.generation ?? 0) < generation {
            throw SyncListMissing(device: disk.journal.names?[id], text: "The cloud provider is still catching up with Nintendo 3DS extra data. Try again shortly.")
        }
        for (id, catalog) in extdataCatalogs {
            catalogs[id, default: SyncCatalog(writer: id)].saves[SyncSlot.consoleKey, default: [:]].merge(catalog.extdata) { _, latest in latest }
        }
        if !extdataCatalogs.isEmpty { disk.journal.extdataGenerations = extdataCatalogs.mapValues(\.generation) }
        if let previous = catalogs[writer] { own = previous }
        if let ownHeld { own.saves = SyncHeldSaves.join(own.saves, ownHeld.saves, writer: writer) }
        if let mine = disk.journal.forgotten { own.forgotten = (own.forgotten ?? [:]).merging(mine, uniquingKeysWith: max) }
    }

    /// Reads one of the small files. One that can't be read counts as missing; an older copy of one already read is skipped.
    private func readSide<File: SyncSideFile>(_ object: CloudObject, from id: UUID, newerThan known: File?) async throws -> File? {
        let copy = temp()
        guard (try? await storage.download(object, to: copy)) != nil, let data = try? Data(contentsOf: copy),
              let file = try? JSONDecoder().decode(File.self, from: data), file.format == 1, file.writer == id, file.valid else {
            try Task.checkCancellation()
            SyncLog.write("couldn't read \(object.name)")
            return nil
        }
        if let known, known.generation >= file.generation { return nil }
        return file
    }

    /// Fits the small files to the catalogs they go with. Only the saves hold a sync up: comparing versions without them
    /// could go wrong. Called with the main catalogs read and before the sidecars join them.
    private func joinSides() throws {
        for (id, catalog) in catalogs where id != writer {
            guard let numbers = catalog.onRequest else {
                olderDevices.append(name(of: id))
                wants[id] = nil
                offers[id] = nil
                continue
            }
            if let number = numbers.saves {
                guard let file = heldSaves[id], file.generation >= number else {
                    throw SyncListMissing(device: disk.journal.names?[id], text: "The cloud provider is still catching up with a previous sync. Try again shortly.")
                }
                catalogs[id]?.saves = SyncHeldSaves.join(catalog.saves, file.saves, writer: id)
            }
            if let number = numbers.wants, (wants[id]?.generation ?? 0) < number { wants[id] = nil }
            // Offers that are late show as last seen.
            if let number = numbers.offers, (offers[id]?.generation ?? 0) < number { offersLate = true }
        }
        for id in Set(wants.keys).union(offers.keys) where id != writer && catalogs[id] == nil {
            wants[id] = nil
            offers[id] = nil
        }
        olderDevices = Set(olderDevices).sorted()
        // With no list but this device's, everything chosen is uploaded: whoever joins later may not know how to ask.
        holding = files != nil && olderDevices.isEmpty && catalogs.keys.contains { $0 != writer }
        ownHeld = [heldSaves[writer], disk.journal.held].compactMap { $0 }.filter { $0.writer == writer }
            .max { $0.generation < $1.generation }
    }

    /// Whether another device asks for this game, or for this file with these bytes.
    private func isWanted(_ game: String) -> Bool {
        wants.contains { id, list in id != writer && list.games.contains(game) }
    }

    private func isWanted(_ path: String, _ blob: SyncBlob) -> Bool {
        wants.contains { id, list in id != writer && list.bios[path] == blob.hash }
    }

    /// Whether the player sent this system file from here on purpose.
    private func isSent(_ path: String) -> Bool { files?.sentFiles.contains(SyncExtraKind.group(path)) ?? false }

    /// System files another device sent here that haven't been in place yet.
    private func sentHere(_ bios: [String: SyncBlob], by device: UUID) -> [String: SyncBlob] {
        let sends = offers[device]?.sends.bios ?? [:]
        return bios.filter { path, blob in
            SyncExtraKind.bios.includes(path) && sends[path] == blob.hash && !(disk.journal.received?.contains(path + "#" + blob.hash) ?? false)
        }
    }

    /// Space on this device that a sync may fill with what another device sent: some is left for everything else.
    private var room: Int64 {
        let free = (try? disk.support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
        return free - (1 << 30)
    }

    /// The other devices' offers, always in the same order.
    private var otherOffers: [SyncOffers] {
        offers.values.filter { $0.writer != writer }.sorted { $0.writer.uuidString < $1.writer.uuidString }
    }

    private func name(of device: UUID) -> String { devices.first { $0.id == device }?.name ?? "" }

    /// Looks again at what is in the folder, before sending something another device may have sent meanwhile.
    private func lookAgain() async throws {
        for object in try await storage.list() where objects[object.name] == nil && !object.name.hasPrefix(SyncLayout.devices + "/") {
            register(object)
        }
    }

    /// Publishes one of this device's small files if it has changed, is missing, or is older than its catalog says.
    /// Returns the generation that is in the folder.
    private func publishSide<File: SyncSideFile>(_ new: File, was: File?, number: UInt64?) async throws -> UInt64 {
        let path = SyncLayout.deviceFolder(name: deviceName, id: writer) + "/" + File.kind.file
        var file = new
        if let was, ownSides.contains(where: { $0.path == path }), was.generation >= number ?? 0 {
            file.generation = was.generation
            if file == was { return was.generation }
        }
        let last = disk.journal.sideGenerations?[File.kind.rawValue] ?? 0
        file.generation = max(last, was?.generation ?? 0, number ?? 0, own.generation) + 1
        try await publish(file, named: path)
        if !ownSides.contains(where: { $0.path == path }) { ownSides.append((File.kind, path)) }
        var generations = disk.journal.sideGenerations ?? [:]
        generations[File.kind.rawValue] = file.generation
        disk.journal.sideGenerations = generations
        if let held = file as? SyncHeldSaves { disk.journal.held = held }
        try disk.saveJournal()
        return file.generation
    }

    /// What this device asks for: what the player picked, or with everything syncing, all that the others only offer.
    /// `here`: the games on this device.
    private func ownWants(here: Set<String>, allow: Set<String>?, restoreRemoved: Bool) -> SyncWants {
        var result = SyncWants(writer: writer)
        var games = Set<String>()
        if let allow { games = allow.subtracting(here) } else {
            for offer in otherOffers {
                for (key, game) in offer.games where !here.contains(key) && GameSystem(rawValue: game.system) != nil {
                    if restoreRemoved || disk.journal.installed[key] == nil { games.insert(key) }
                }
            }
        }
        result.games = games.sorted()
        guard syncs(.bios) else { return result }
        // The firmware whole, from one device: one whose files are all in the folder, if there is one.
        var firmware: [[String: SyncBlob]] = []
        for catalog in catalogs.values.sorted(by: { $0.writer.uuidString < $1.writer.uuidString }) where catalog.writer != writer {
            let listed = catalog.extras?.bios ?? [:], offered = offers[catalog.writer]?.extras.bios ?? [:]
            var set: [String: SyncBlob] = [:]
            for (path, blob) in listed.merging(offered, uniquingKeysWith: { first, _ in first }) where SyncExtraKind.bios.includes(path) {
                if let files, !files.get.contains(SyncExtraKind.group(path)) { continue }
                if SyncExtraKind.isSwitchFirmware(path) { set[path] = blob }
                else if result.bios[path] == nil, !fm.fileExists(atPath: SyncExtraKind.bios.localURL(path).path) { result.bios[path] = blob.hash }
            }
            if !set.isEmpty { firmware.append(set) }
        }
        if !SyncExtraKind.hasSwitchFirmware {
            let ready = firmware.first { set in set.values.allSatisfy { !missing($0) } }
            for (path, blob) in ready ?? firmware.first ?? [:] { result.bios[path] = blob.hash }
        }
        return result
    }

    private func publish<Catalog: Encodable>(_ catalog: Catalog, named name: String) async throws {
        let file = temp()
        try JSONEncoder().encode(catalog).write(to: file, options: .atomic)
        objects[name] = try await storage.upload(file, name: name, replacing: objects[name])
    }

    /// Publishes one of this device's catalogs in its device folder, then removes this device's earlier copies (format
    /// 1's flat name, or the folder of an earlier device name). Every device writes and removes only its own.
    private func publish(_ catalog: SyncCatalog, kind: SyncLayout.CatalogKind) async throws {
        var catalog = catalog
        catalog.format = SyncCatalog.currentFormat
        let name = SyncLayout.catalog(kind, deviceName: deviceName, id: writer)
        try await publish(catalog, named: name)
        for old in catalogObjects where old.kind == kind && old.id == writer && old.path != name {
            if let object = objects[old.path] { try await storage.remove(object); objects[old.path] = nil }
        }
        catalogObjects.removeAll { $0.kind == kind && $0.id == writer }
        catalogObjects.append((kind, writer, name))
    }

    /// Format 1 left files under flat names: this device's own saves and the games it has move into the readable
    /// folders (a move within the folder: nothing is uploaded). Other devices find them by hash either way.
    private func moveIntoPlace(_ files: [String: SyncBlob], naming: Naming) async throws {
        for (key, blob) in files {
            try Task.checkCancellation()
            guard let base = locate(blob), SyncLayout.isLegacy(base) else { continue }
            let parts = SyncParts(name: base, blob: blob), moved = SyncParts(name: naming(key, blob), blob: blob)
            for i in 0..<parts.count {
                guard let object = objects[parts.name(i)] else { continue }
                // A storage that keeps flat names (the account storages) doesn't move anything.
                guard let result = try await storage.move(object, to: moved.name(i)) else { return }
                objects[parts.name(i)] = nil
                register(result)
            }
            byHash[blob.hash]?.remove(base)
        }
    }

    /// Publishes this device's play history for the games it has, then gives each local game the merged history.
    private func syncPlay(store: LibraryStore, games: [Game], ids: [String: UUID]) async throws {
        let byID = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let previous = playCatalogs[playDevice]
        var mine = SyncPlayCatalog(device: playDevice)
        // Games this device no longer has keep their record, so the time comes back if the game is added again.
        mine.games = previous?.games ?? [:]
        for (key, id) in ids {
            guard let game = byID[id] else { continue }
            let earlier = mine.games[key]
            let seconds = max(game.playSeconds ?? 0, earlier?.seconds ?? 0)
            let last = [game.lastPlayedAt, earlier?.lastPlayed].compactMap { $0 }.max()
            if seconds > 0 || last != nil { mine.games[key] = SyncPlayRecord(lastPlayed: last, seconds: seconds) }
        }
        let name = SyncLayout.deviceFolder(name: deviceName, id: writer) + "/" + mine.name
        if mine != previous || ownPlayObjects != [name], !mine.games.isEmpty {
            try await publish(mine, named: name)
            playCatalogs[playDevice] = mine
            for old in ownPlayObjects where old != name {
                if let object = objects[old] { try await storage.remove(object); objects[old] = nil }
            }
            ownPlayObjects = [name]
        }
        try await applyPlay(to: store, ids: ids)
    }

    private func applyPlay(to store: LibraryStore, ids: [String: UUID]) async throws {
        var updates: [UUID: SyncPlayUpdate] = [:]
        let others = playOfOthers.merging(playElsewhere.filter { $0.key != playDevice }) { $0.joined(with: $1) }
        for (key, id) in ids {
            let own = playCatalogs[playDevice]?.games[key]
            var update = SyncPlayUpdate(ownSeconds: own?.seconds ?? 0, otherSeconds: 0, lastPlayed: own?.lastPlayed)
            for catalog in others.values {
                guard let record = catalog.games[key] else { continue }
                update.otherSeconds += record.seconds
                if let date = record.lastPlayed, date > (update.lastPlayed ?? .distantPast) { update.lastPlayed = date }
            }
            updates[id] = update
        }
        guard !updates.isEmpty else { return }
        let ready = updates
        try await MainActor.run {
            try Task.checkCancellation()
            try store.applySyncedPlay(ready)
        }
    }

    /// A file as it was when its turn came, removed once everything that reads it is done.
    private final class Snapshot {
        let url: URL
        init(of file: URL, at url: URL) throws {
            self.url = url
            try FileManager.default.copyItem(at: file, to: url)
        }
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    /// One request's worth of a file: all of it, or one 32 MB part.
    private struct Piece {
        let name: String
        let file: Snapshot
        let offset: Int64
        let length: Int64
        /// The whole file's SHA-256 when this is all of it.
        let hash: String?
    }

    /// What has to be sent of the files not already in the folder (under any name: the same bytes are stored once), named
    /// by `naming`. `taken`: hashes already being sent.
    private func pieces(_ files: [String: SyncBlob], urls: [String: URL], naming: Naming, taken: inout Set<String>) async throws -> [Piece] {
        var result: [Piece] = []
        for (key, blob) in files {
            try Task.checkCancellation()
            guard missing(blob), !taken.contains(blob.hash) else { continue }
            let parts = SyncParts(name: naming(key, blob), blob: blob)
            guard let url = urls[key] else { throw SyncProblem("A local sync file is missing.") }
            let file = try Snapshot(of: url, at: temp())
            taken.insert(blob.hash)
            if parts.count == 1 {
                result.append(Piece(name: parts.name, file: file, offset: 0, length: blob.size, hash: blob.hash))
                continue
            }
            // Checked whole before its first part goes. A file sent in one piece is checked just before it is sent.
            guard try SyncBlob.read(file.url) == blob else { throw SyncProblem("A file changed during sync. Try again.") }
            if try await storage.keepWhole(file.url, as: parts) {
                for i in 0..<parts.count { register(CloudObject(name: parts.name(i), id: parts.name(i), revision: nil)) }
                await progress.add(blob.size)
                continue
            }
            for i in 0..<parts.count {
                if objects[parts.name(i)] != nil { await progress.add(parts.length(i), skipped: true); continue }
                result.append(Piece(name: parts.name(i), file: file, offset: Int64(i) * SyncParts.size, length: parts.length(i), hash: nil))
            }
        }
        return result
    }

    /// Sends one piece. Uses nothing of the engine's, so several can run side by side.
    private static func send(_ piece: Piece, to storage: SyncStorage, part: URL) async throws -> CloudObject {
        if let hash = piece.hash {
            guard try SyncBlob.read(piece.file.url).hash == hash else { throw SyncProblem("A file changed during sync. Try again.") }
            return try await storage.upload(piece.file.url, name: piece.name, hash: hash)
        }
        defer { try? FileManager.default.removeItem(at: part) }
        try Data().write(to: part)
        let input = try FileHandle(forReadingFrom: piece.file.url)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: part)
        defer { try? output.close() }
        try input.seek(toOffset: UInt64(piece.offset))
        var hash = SHA256()
        try SyncParts.copy(piece.length, from: input, to: output) { hash.update(data: $0) }
        try output.close()
        return try await storage.upload(part, name: piece.name, hash: SyncBlob.hex(hash.finalize()))
    }

    /// Uploads the files not already in the folder, as many side by side as the storage takes.
    private func upload(_ files: [String: SyncBlob], urls: [String: URL], naming: Naming) async throws {
        var taken = Set<String>()
        let all = try await pieces(files, urls: urls, naming: naming, taken: &taken)
        let storage = self.storage
        try await withThrowingTaskGroup(of: (CloudObject, Int64).self) { group in
            for (index, piece) in all.enumerated() {
                if index >= storage.atOnce, let (object, bytes) = try await group.next() {
                    register(object)
                    await progress.add(bytes)
                }
                let part = temp()
                group.addTask { (try await Self.send(piece, to: storage, part: part), piece.length) }
            }
            while let (object, bytes) = try await group.next() {
                register(object)
                await progress.add(bytes)
            }
        }
    }

    private func fetch(_ parts: SyncParts, index: Int, to url: URL) async throws {
        guard let object = objects[parts.name(index)] else {
            throw SyncProblem("Some cloud files have not arrived yet. Sync again when the provider has finished transferring them.")
        }
        try await storage.download(object, to: url)
        await progress.add(parts.length(index))
    }

    private func assemble(_ parts: SyncParts, to destination: URL) async throws {
        try fm.createDirectory(at: partials, withIntermediateDirectories: true)
        let file = partials.appendingPathComponent(parts.blob.hash) // the blob's name can have folders
        if !fm.fileExists(atPath: file.path) { try Data().write(to: file) }
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        let bytes = try output.seekToEnd()
        if bytes != UInt64(parts.blob.size) {
            let completed = bytes > UInt64(parts.blob.size) ? 0 : Int(bytes / UInt64(SyncParts.size))
            let offset = UInt64(completed) * UInt64(SyncParts.size)
            try output.truncate(atOffset: offset)
            try output.seek(toOffset: offset)
            for i in completed..<parts.count {
                let part = temp()
                defer { try? fm.removeItem(at: part) }
                try await fetch(parts, index: i, to: part)
                guard try part.resourceValues(forKeys: [.fileSizeKey]).fileSize == Int(parts.length(i)) else {
                    throw SyncProblem("A cloud transfer part has an unexpected size.")
                }
                let input = try FileHandle(forReadingFrom: part)
                defer { try? input.close() }
                try SyncParts.copy(parts.length(i), from: input, to: output)
            }
        }
        try output.close()
        guard try SyncBlob.read(file) == parts.blob else {
            try fm.removeItem(at: file)
            throw SyncProblem("A downloaded file failed its checksum. The local copy was kept.")
        }
        // In this device's own shared folder, one copy does for the parts too.
        do { _ = try await storage.keepWhole(file, as: parts) } catch { SyncLog.write("kept in parts: \(SyncLog.describe(error))") }
        try fm.moveItem(at: file, to: destination)
    }

    private func download(_ files: [String: SyncBlob]) async throws -> URL {
        let folder = temp()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for (path, blob) in files {
            try Task.checkCancellation()
            guard SyncedGame.safePath(path) else { throw SyncProblem("Invalid file path in the cloud library.") }
            let url = folder.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Found by hash wherever it is: format 2's folders, or format 1's rom-/save- names (Mii data included).
            guard let base = locate(blob) else {
                throw SyncProblem("Some cloud files have not arrived yet. Sync again when the provider has finished transferring them.")
            }
            let parts = SyncParts(name: base, blob: blob)
            if parts.count > 1 { try await assemble(parts, to: url) }
            else {
                try await fetch(parts, index: 0, to: url)
                guard try SyncBlob.read(url) == blob else { throw SyncProblem("A downloaded file failed its checksum. The local copy was kept.") }
            }
        }
        return folder
    }

    /// BIOS, texture packs and manuals (SyncExtras): lists this device's files of each kind that is on and uploads those
    /// the folder doesn't have yet (the same bytes are stored once). A kind that is off lists nothing.
    /// Sends each kind's files one by one. A file that can't be sent is left out of the list (with its earlier entry,
    /// if it had one) and named in `warnings` and the log; the others are still sent and listed.
    private func publishExtras(status: @MainActor (String) -> Void) async throws {
        var extras = SyncExtras()
        let earlier = own.extras
        for kind in SyncExtraKind.allCases where syncs(kind) {
            var files: SyncFiles
            do { files = try disk.extras(kind) }
            catch is CancellationError { throw CancellationError() }
            catch {
                warn(String(format: "%@ weren't synced: %@".localized, kind.title.localized, error.localizedDescription))
                if let kept = earlier?[kind] { extras[kind] = kept }
                continue
            }
            // Files the player left out aren't sent. One that is already listed stays listed: a file no list names is
            // removed from the folder, and leaving a file out must not take it from the other devices.
            var kept: [String: SyncBlob] = [:]
            if kind == .bios, let send = self.files?.send {
                for path in files.blobs.keys where !send.contains(SyncExtraKind.group(path)) {
                    files.blobs[path] = nil
                    kept[path] = earlier?.bios[path]
                }
            }
            // System files aren't held back as offers: they go with every sync (the owner's rule).
            if kind == .bios, holding, !(self.files?.getsAll ?? false) {
                for (path, blob) in files.blobs where missing(blob) && !isWanted(path, blob) && !isSent(path) {
                    files.blobs[path] = nil
                    offeredFiles[path] = blob
                    // An earlier version of this file that is listed stays so, as for one left out.
                    kept[path] = earlier?.bios[path]
                }
                if files.blobs.values.contains(where: { missing($0) }) { try await lookAgain() }
            }
            let waiting = files.blobs.filter { missing($0.value) }
            let switchFiles = files.blobs.keys.filter { $0.hasPrefix(SyncExtraKind.switchPrefix) }.count
            SyncLog.write("extras: \(kind.rawValue) \(files.blobs.count) files (\(switchFiles) Switch), \(waiting.count) to send")
            if !waiting.isEmpty { await status(String(format: "Uploading %@".localized, kind.title.localized)) }
            var listed = files.blobs
            var failed: [String] = []
            for (path, blob) in files.blobs.sorted(by: { $0.key < $1.key }) {
                do {
                    try await upload([path: blob], urls: files.urls) { path, blob in SyncLayout.extra(kind, path: path, hash: blob.hash) }
                } catch {
                    try Task.checkCancellation()
                    SyncLog.write("extras: couldn't send \(path): \(error.localizedDescription)")
                    failed.append((path as NSString).lastPathComponent + " (" + error.localizedDescription + ")")
                    listed[path] = earlier?[kind][path]
                }
            }
            if !failed.isEmpty {
                let shown = failed.prefix(3).joined(separator: ", ") + (failed.count > 3 ? String(format: " and %d more".localized, failed.count - 3) : "")
                warn(String(format: "Some %@ files weren't synced: %@".localized, kind.title.localized, shown))
            }
            extras[kind] = listed.merging(kept) { sent, _ in sent }
        }
        own.extras = extras.isEmpty ? nil : extras
    }

    /// With system files chosen one by one, the choice counts and not that kind's switch.
    private func syncs(_ kind: SyncExtraKind) -> Bool { kind == .bios && files != nil ? true : kind.isOn }

    private func warn(_ text: String) {
        warnings.append(text)
        SyncLog.write("warning: " + text)
    }

    /// Gets each file of the kinds that are on that another device lists and this one doesn't have. Never replaces a
    /// local file; a file that hasn't arrived in the folder yet waits for the next sync.
    private func installExtras(status: @MainActor (String) -> Void) async throws {
        // Files this device already has, by contents, whatever their path: one wanted under another path (a texture pack
        // in a differently named folder, a manual named differently on the PC) is copied from here, never downloaded.
        // On APFS the copy is a clone, so the bytes aren't stored twice either.
        var here: [String: URL] = [:]
        for kind in SyncExtraKind.allCases {
            for (path, blob) in own.extras?[kind] ?? [:] where kind.includes(path) { here[blob.hash] = kind.localURL(path) }
        }
        for kind in SyncExtraKind.allCases where syncs(kind) {
            let have = own.extras?[kind] ?? [:]
            var wanted: [String: SyncBlob] = [:]
            for catalog in catalogs.values.sorted(by: { $0.writer.uuidString < $1.writer.uuidString }) where catalog.writer != writer {
                for (path, blob) in catalog.extras?[kind] ?? [:] where have[path] == nil && wanted[path] == nil { wanted[path] = blob }
            }
            if kind == .bios, let get = files?.get {
                let getsAll = files?.getsAll ?? false, declined = files?.declined ?? []
                var chosen = wanted.filter {
                    let group = SyncExtraKind.group($0.key)
                    return get.contains(group) || (getsAll && !declined.contains(group))
                }
                var left = room
                for catalog in catalogs.values.sorted(by: { $0.writer.uuidString < $1.writer.uuidString }) where catalog.writer != writer {
                    let sent = sentHere(catalog.extras?.bios ?? [:], by: catalog.writer)
                    // Firmware counts as one, and only when that device's whole set is in the folder.
                    let firmware = sent.filter { SyncExtraKind.isSwitchFirmware($0.key) }
                    let size = firmware.values.reduce(0) { $0 + $1.size }
                    if !firmware.isEmpty, !SyncExtraKind.hasSwitchFirmware, hasWholeFirmware(catalog) {
                        if size <= left { chosen.merge(firmware) { first, _ in first }; left -= size }
                        else { warn("Not enough space on this device for the Switch firmware that was sent to it.".localized) }
                    }
                    for (path, blob) in sent where firmware[path] == nil && have[path] == nil && chosen[path] == nil && !missing(blob) {
                        if blob.size <= left { chosen[path] = blob; left -= blob.size }
                        else { warn(String(format: "Not enough space on this device for %@, which was sent to it.".localized, (path as NSString).lastPathComponent)) }
                    }
                }
                wanted = chosen
            }
            // Switch firmware is a set: taken whole from one device, and only when this one has none installed (mixing two
            // versions' files would break both). It's put in place once every file of it is here.
            let firmware = wanted.keys.filter(SyncExtraKind.isSwitchFirmware)
            if kind == .bios, !firmware.isEmpty {
                for path in firmware { wanted[path] = nil }
                try await installSwitchFirmware(have: have)
            }
            for (path, blob) in wanted.sorted(by: { $0.key < $1.key }) {
                try Task.checkCancellation()
                guard kind.includes(path), !fm.fileExists(atPath: kind.localURL(path).path) else { continue }
                if let source = here[blob.hash], source != kind.localURL(path),
                   let size = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(size) == blob.size {
                    let staged = scratch.appendingPathComponent(UUID().uuidString)
                    if (try? fm.copyItem(at: source, to: staged)) != nil {
                        try disk.installExtra(kind, path: path, staged: staged)
                        try? fm.removeItem(at: staged)
                        SyncLog.write("extras: \(path) copied from this device's own copy, not downloaded")
                        continue
                    }
                }
                guard locate(blob) != nil else { continue }
                await status(String(format: "Downloading %@".localized, (path as NSString).lastPathComponent))
                let folder = try await download(["file": blob])
                defer { try? fm.removeItem(at: folder) }
                try disk.installExtra(kind, path: path, staged: folder.appendingPathComponent("file"))
            }
        }
    }

    /// What the other devices have of the player's system files, as things to choose: the Switch's firmware is one, as one
    /// device has it. Files that haven't reached the folder yet are left out.
    private func listCloudFiles() -> [CloudFile] {
        var sizes: [String: Int64] = [:], here: [String: Bool] = [:], from: [String: String] = [:]
        var seen = Set<String>(), firmwareDone = false
        for catalog in catalogs.values.sorted(by: { $0.writer.uuidString < $1.writer.uuidString }) where catalog.writer != writer {
            let bios = (catalog.extras?.bios ?? [:]).filter { SyncExtraKind.bios.includes($0.key) }
            let offered = (offers[catalog.writer]?.extras.bios ?? [:]).filter { SyncExtraKind.bios.includes($0.key) }
            let all = bios.merging(offered, uniquingKeysWith: { first, _ in first })
            let firmware = all.filter { SyncExtraKind.isSwitchFirmware($0.key) }
            if !firmwareDone, !firmware.isEmpty {
                let installed = SyncExtraKind.hasSwitchFirmware
                let ready = firmware.values.allSatisfy { locate($0) != nil }
                if installed || ready || firmware.allSatisfy({ locate($0.value) != nil || offered[$0.key] != nil }) {
                    if !installed, !ready { from[SyncExtraKind.firmwareGroup] = name(of: catalog.writer) }
                    sizes[SyncExtraKind.firmwareGroup] = firmware.values.reduce(0) { $0 + $1.size }
                    here[SyncExtraKind.firmwareGroup] = installed
                    firmwareDone = true
                }
            }
            for (path, blob) in all where firmware[path] == nil && !seen.contains(path) {
                let installed = fm.fileExists(atPath: SyncExtraKind.bios.localURL(path).path)
                if installed || locate(blob) != nil {
                    // One that is in the folder is better than one that has to be asked for.
                    from[path] = nil
                    seen.insert(path)
                } else {
                    guard offered[path] != nil, from[path] == nil else { continue }
                    from[path] = name(of: catalog.writer)
                }
                sizes[path] = blob.size
                here[path] = installed
            }
        }
        return sizes.map { CloudFile(id: $0.key, size: $0.value, here: here[$0.key] ?? false, from: from[$0.key]) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Whether another device's firmware is all in the folder, with none of it still only offered.
    private func hasWholeFirmware(_ catalog: SyncCatalog) -> Bool {
        guard catalog.writer != writer else { return false }
        let set = (catalog.extras?.bios ?? [:]).filter { SyncExtraKind.isSwitchFirmware($0.key) }
        let offered = offers[catalog.writer]?.extras.bios.keys.contains(where: SyncExtraKind.isSwitchFirmware) ?? false
        return !set.isEmpty && !offered && set.values.allSatisfy { locate($0) != nil }
    }

    private func installSwitchFirmware(have: [String: SyncBlob]) async throws {
        guard !have.keys.contains(where: SyncExtraKind.isSwitchFirmware) else { return }
        let registered = SyncExtraKind.bios.localURL(String(SyncExtraKind.firmwarePrefix.dropLast()))
        if let installed = try? fm.contentsOfDirectory(atPath: registered.path), installed.contains(where: { $0.hasSuffix(".nca") }) { return }
        guard let source = catalogs.values.sorted(by: { $0.writer.uuidString < $1.writer.uuidString })
            .first(where: { hasWholeFirmware($0) }),
              let files = source.extras?.bios.filter({ SyncExtraKind.isSwitchFirmware($0.key) }) else { return }
        let staging = registered.deletingLastPathComponent().appendingPathComponent("kestrel-sync-firmware", isDirectory: true)
        try? fm.removeItem(at: staging)
        defer { try? fm.removeItem(at: staging) }
        progress.begin("Downloading %@", games: 1, bytes: files.values.reduce(0) { $0 + $1.size })
        await progress.next("Switch firmware".localized)
        for (path, blob) in files {
            try Task.checkCancellation()
            let folder = try await download(["file": blob])
            defer { try? fm.removeItem(at: folder) }
            let target = staging.appendingPathComponent(String(path.dropFirst(SyncExtraKind.firmwarePrefix.count)))
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: folder.appendingPathComponent("file"), to: target)
        }
        await progress.end()
        try fm.createDirectory(at: registered.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: registered)
        try fm.moveItem(at: staging, to: registered)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = registered
        try? folder.setResourceValues(values)
    }

    private func heads(_ key: String, _ slot: String) -> [SaveRevision] {
        let others = catalogs.values.filter { $0.writer != writer }.compactMap { $0.saves[key]?[slot] }
        return SaveRevision.heads(others + [own.saves[key]?[slot]].compactMap { $0 })
    }

    /// A native VMU is identified by its Maple port. Each writer keeps v1 filenames on the wire,
    /// and this client compares the revisions under the filenames its own Flycast session opens.
    private func matchDreamcastVMUs(to games: [String: SyncedGame]) {
        for (id, catalog) in catalogs {
            for (key, group) in catalog.saves {
                guard let target = games[key], let local = target.dreamcastELFName,
                      let remote = (catalog.games[key] ?? offers[id]?.games[key])?.dreamcastELFName, remote != local else { continue }
                var slots = group
                for port in ["A1", "A2", "B1", "B2", "C1", "C2", "D1", "D2"] {
                    let old = "dc-vmu/" + remote + "." + port + ".bin"
                    let new = "dc-vmu/" + local + "." + port + ".bin"
                    // A legacy backup may already contain both names. Preserve both histories.
                    if slots[new] == nil, let revision = slots.removeValue(forKey: old) { slots[new] = revision }
                }
                guard slots != group else { continue }
                catalogs[id]?.saves[key] = slots
                if id == writer {
                    own.saves[key] = slots
                    if own.games[key] != nil { own.games[key] = target }
                }
            }
        }
    }

    private func record(_ files: [String: SyncBlob], date: Date, key: String, slot: String, parents: [SaveRevision]) -> SaveRevision {
        var clock = SaveRevision.joinedClock(parents)
        clock[writer] = max(clock[writer, default: 0], own.saves[key]?[slot]?.clock[writer] ?? 0) + 1
        return SaveRevision(id: UUID(), writer: writer, deviceName: deviceName, clock: clock, date: date, files: files)
    }

    /// `skip`: games on this device the player left out of sync (not uploaded, their saves untouched).
    /// What a sync left behind when iOS closed the app in the middle of it. One sync runs at a time, so none of it is in
    /// use. Transfers-<id> stays: the next sync carries on from it, and it goes once one has finished.
    private func removeLeftovers() {
        for file in (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        where file.lastPathComponent.hasPrefix("texel-sync-") { try? fm.removeItem(at: file) }
        let registered = SyncExtraKind.bios.localURL(String(SyncExtraKind.firmwarePrefix.dropLast()))
        try? fm.removeItem(at: registered.deletingLastPathComponent().appendingPathComponent("kestrel-sync-firmware"))
    }

    /// Lists the new games whose files have all arrived while the rest are still being sent, so another device can take
    /// them during a long first sync, and an interrupted one leaves a list behind. The full list comes at the end as
    /// always.
    private func publishSoFar(_ scans: [(game: Game, entry: SyncedGame, files: SyncFiles)], library: [String: SyncedGame],
                              original: SyncCatalog) async throws {
        // An early version's list still holds the Mii data, which moves to its own file at the end of this pass.
        guard ownInlineMiis == nil else { return }
        let new = scans.filter { scan in
            library[scan.entry.key] == nil && own.games[scan.entry.key] == nil && !scan.files.blobs.values.contains(where: { missing($0) })
        }
        guard !new.isEmpty else { return }
        if own.onRequest == nil {
            // Without its small files this device would look like one with an older version.
            var numbers = SyncRequestNumbers()
            numbers.offers = try await publishSide(SyncOffers(writer: writer), was: offers[writer], number: nil)
            numbers.wants = try await publishSide(SyncWants(writer: writer), was: wants[writer], number: nil)
            own.onRequest = numbers
        }
        for scan in new {
            let key = scan.entry.key
            own.games[key] = scan.entry
            if disk.journal.installed[key] != scan.game.id { disk.journal.seen[key] = nil }
            disk.journal.installed[key] = scan.game.id
        }
        // Only games are added: the saves stay as the folder has them until this pass reaches them.
        var listed = own
        listed.saves = original.saves
        own.generation += 1
        listed.generation = own.generation
        try await publish(listed.ordinary, kind: .main)
        disk.journal.generations[writer] = own.generation
        try disk.saveJournal()
        SyncLog.write("listed \(new.count) more games while sending")
    }

    /// `allowDownload`: when the player chooses games, the cloud games to download here (nil: all of them).
    func run(store: LibraryStore, games: [Game], skip: Set<UUID> = [], allowDownload: Set<String>? = nil,
             restoreRemoved: Bool, choice: SyncChoice?, installed: @MainActor (UUID) -> Void,
             status: @MainActor (String) -> Void) async throws -> [SyncConflict] {
        removeLeftovers()
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        try await readCatalogs()
        // What the folder holds now: a forgotten device added just above still has to be published.
        let original = catalogs[writer] ?? SyncCatalog(writer: writer)
        var library = catalogs.values.sorted { $0.writer.uuidString < $1.writer.uuidString }
            .reduce(into: [String: SyncedGame]()) { $0.merge($1.games) { first, _ in first } }
        var ids: [String: UUID] = [:]
        var local: [String: [String: SyncFiles]] = [:]
        let existing = Set(games.map(\.id))
        // Every game is checked first, so the sending below knows how many games and bytes it has to go.
        var scans: [(game: Game, entry: SyncedGame, files: SyncFiles)] = []
        var claimed = Set<String>()
        var checksSaved = ContinuousClock.now
        let storage = self.storage
        let sentGames = self.files?.sentGames ?? []
        let toCheck = games.filter { !$0.isDemo && !skip.contains($0.id) }.count
        var checked = 0, moving = 0, early: Int64 = 0
        var listedAt = ContinuousClock.now
        var taken = Set<String>(), last = ""
        space = await storage.freeSpace()
        if let space, !holding, let notice {
            // An estimate, before the games are read: all of them, less what is already stored.
            let total = games.filter { !$0.isDemo && !skip.contains($0.id) }.reduce(Int64(0)) { $0 + $1.sizeBytes }
            let size = total - objects.values.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
            if size > space {
                await notice(String(format: "Your games won't all fit in your Google Drive: %@ left to send, %@ free. The smallest go first, and saves always sync. To fit the rest, free up space or add storage.".localized,
                                    ByteCountFormatter.string(fromByteCount: size, countStyle: .file), ByteCountFormatter.string(fromByteCount: space, countStyle: .file)))
            }
        }
        func report() async {
            await status(String(format: "Uploading %@ · %@ sent · checked %lld of %lld games".localized, last,
                                ByteCountFormatter.string(fromByteCount: early, countStyle: .file), checked, toCheck))
        }
        try await withThrowingTaskGroup(of: (CloudObject, Int64).self) { group in
        // Smallest first: on a slow network most of the library has arrived before the first big disc holds it up.
        for game in games.sorted(by: { $0.sizeBytes < $1.sizeBytes }) where !game.isDemo && !skip.contains(game.id) {
            checked += 1
            if last.isEmpty { await status(String(format: "Checking %@".localized, game.title)) } else { await report() }
            let (scanned, files) = try disk.rom(game)
            if ContinuousClock.now - checksSaved > .seconds(15) {
                try? disk.saveFingerprints()
                checksSaved = ContinuousClock.now
            }
            var entry = scanned
            // Independent imports match by contents. Preserve a deliberate second library entry
            // and its separate battery/slot namespace when this device has two copies of one ROM.
            entry.copyID = game.syncCopyID
            let reserved = disk.journal.installed[entry.key].map { $0 != game.id && existing.contains($0) } ?? false
            if claimed.contains(entry.key) || reserved {
                entry.copyID = game.id
            }
            if let copyID = entry.copyID, copyID != game.syncCopyID {
                try await MainActor.run {
                    try Task.checkCancellation()
                    try store.markSyncCopy(copyID, for: game.id)
                }
            }
            claimed.insert(entry.key)
            scans.append((game, entry, files))
            // Where uploads can run side by side, a game goes as soon as it is checked, while the next ones are. What is
            // only offered stays (below), and the pass over every game below finishes whatever is left.
            let offered = holding && library[entry.key] == nil && !isWanted(entry.key) && !sentGames.contains(game.id)
            guard storage.atOnce > 1, !offered, files.blobs.values.contains(where: { missing($0) && !taken.contains($0.hash) }) else { continue }
            guard fits(files.blobs, as: entry, key: entry.key, taken: taken) else { continue }
            if holding { try await lookAgain() }
            for piece in try await pieces(files.blobs, urls: files.urls, naming: gameNaming(entry), taken: &taken) {
                if moving >= storage.atOnce, let (object, bytes) = try await group.next() {
                    register(object)
                    moving -= 1
                    early += bytes
                    if ContinuousClock.now - listedAt > .seconds(300) {
                        try await publishSoFar(scans, library: library, original: original)
                        listedAt = ContinuousClock.now
                    }
                }
                last = game.title
                await report()
                let part = temp()
                group.addTask { (try await Self.send(piece, to: storage, part: part), piece.length) }
                moving += 1
            }
        }
        while let (object, bytes) = try await group.next() {
            register(object)
            early += bytes
            await report()
        }
        }
        // With every other device able to ask, a game that isn't in the folder is offered until one of them wants it.
        var elsewhere = Set<String>()
        for catalog in catalogs.values where catalog.writer != writer { elsewhere.formUnion(catalog.games.keys) }
        for offer in otherOffers { elsewhere.formUnion(offer.games.keys) }
        if holding {
            for scan in scans where library[scan.entry.key] == nil && !isWanted(scan.entry.key) && !sentGames.contains(scan.game.id) {
                if scan.files.blobs.values.contains(where: { missing($0) }) { offeredGames[scan.entry.key] = scan.entry }
            }
        }
        // What didn't fit is offered instead: the other devices see it, and the next sync tries again.
        for scan in scans where offeredGames[scan.entry.key] == nil && scan.files.blobs.values.contains(where: { missing($0) })
            && !fits(scan.files.blobs, as: scan.entry, key: scan.entry.key, taken: []) && library[scan.entry.key] == nil {
            offeredGames[scan.entry.key] = scan.entry
        }
        if !noRoom.isEmpty {
            let left = scans.filter { noRoom.contains($0.entry.key) }
            let size = left.reduce(Int64(0)) { $0 + $1.files.blobs.values.filter { missing($0) }.reduce(0) { $0 + $1.size } }
            let names = left.prefix(3).map(\.entry.title).joined(separator: ", ")
            warn(String(format: "Your Google Drive is too full for %lld more games (%@): %@. Their saves are synced. Free up space or add storage, then sync again.".localized,
                        left.count, ByteCountFormatter.string(fromByteCount: size, countStyle: .file), names + (left.count > 3 ? "…" : "")))
        }
        let sending = scans.filter { !noRoom.contains($0.entry.key) && offeredGames[$0.entry.key] == nil && $0.files.blobs.values.contains(where: { missing($0) }) }
        progress.begin("Uploading %@", games: sending.count,
                       bytes: sending.reduce(0) { $0 + $1.files.blobs.values.filter { missing($0) }.reduce(0) { $0 + $1.size } })
        for (game, entry, files) in scans {
            let key = entry.key
            let offered = offeredGames[key] != nil
            if !offered {
                if !noRoom.contains(key), files.blobs.values.contains(where: { missing($0) }) {
                    await progress.next(entry.title)
                    if holding { try await lookAgain() }
                    try await upload(files.blobs, urls: files.urls, naming: gameNaming(entry))
                }
                try await moveIntoPlace(files.blobs, naming: gameNaming(entry))
                if library[key] == nil {
                    own.games[key] = entry
                    library[key] = entry
                }
                // Its saves were listed beside the catalog while it was only offered: they go with it now.
                if own.games[key] == nil, own.saves[key] != nil { own.games[key] = library[key] }
            }
            if entry.dreamcastELFName != nil, !offered { library[key] = entry }
            if disk.journal.installed[key] != game.id { disk.journal.seen[key] = nil }
            ids[key] = game.id
            disk.journal.installed[key] = game.id
            // The saves of a game no other device has stay here with it until one asks for the game.
            // Those of a game that didn't fit go without it.
            if !offered || elsewhere.contains(key) || noRoom.contains(key) { local[key] = try disk.slots(for: game.id) }
        }
        await progress.end()
        try disk.saveJournal()
        var downloads: [String: SyncedGame] = [:]
        var cloudOnly: [CloudGame] = []
        // What another device sent on purpose comes without being picked, while there is room for it. One this device has
        // had before is in `installed`, so it doesn't come back after the player removed it.
        var sentKeys = Set<String>(), tooBig: [String] = [], left = room
        for key in Set(otherOffers.flatMap { $0.sends.games }).sorted() {
            guard let entry = library[key], ids[key] == nil, disk.journal.installed[key] == nil, GameSystem(rawValue: entry.system) != nil,
                  !(allowDownload?.contains(key) ?? true), entry.files.values.allSatisfy({ !missing($0) }) else { continue }
            let size = entry.files.values.reduce(0) { $0 + $1.size }
            if size > left { tooBig.append(entry.title); continue }
            left -= size
            sentKeys.insert(key)
        }
        if !tooBig.isEmpty {
            warn(String(format: "Not enough space on this device for what was sent to it: %@. Free up space and sync again, or pick it later under From your other devices.".localized,
                        tooBig.prefix(3).joined(separator: ", ") + (tooBig.count > 3 ? String(format: " and %d more".localized, tooBig.count - 3) : "")))
        }
        for (key, entry) in library where ids[key] == nil {
            // A console this version can't play (a PC-only one sent from Kestrel Lab on Windows) is left in the cloud.
            if GameSystem(rawValue: entry.system) == nil { continue }
            // A game here that the player left out of sync is still here: never downloaded again beside it.
            if let installed = disk.journal.installed[key], existing.contains(installed), skip.contains(installed) { continue }
            if disk.journal.installed[key] == nil {
                cloudOnly.append(CloudGame(key: key, entry: entry))
            }
            if disk.journal.installed[key] != nil && !restoreRemoved { continue }
            if let allowDownload, !allowDownload.contains(key), !sentKeys.contains(key), !restoreRemoved { continue }
            downloads[key] = entry
            if let previous = disk.journal.installed[key], !existing.contains(previous) {
                local[key] = try disk.slots(for: previous)
            } else {
                disk.journal.seen[key] = nil
                local[key] = [:]
            }
        }
        var listedOnly = Set(cloudOnly.map(\.key))
        for offer in otherOffers {
            for (key, entry) in offer.games where library[key] == nil && ids[key] == nil && disk.journal.installed[key] == nil {
                guard GameSystem(rawValue: entry.system) != nil, listedOnly.insert(key).inserted else { continue }
                cloudOnly.append(CloudGame(key: key, entry: entry, from: name(of: offer.writer)))
            }
        }
        self.cloudOnly = cloudOnly.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        matchDreamcastVMUs(to: library.merging(offeredGames, uniquingKeysWith: { first, _ in first }))
        local[SyncSlot.consoleKey] = try disk.consoleSlots()
        var allSlots: [String: Set<String>] = [:]
        for (key, slots) in local {
            var names = Set(slots.keys)
            if let listed = own.saves[key] { names.formUnion(listed.keys) }
            for catalog in catalogs.values { if let remote = catalog.saves[key] { names.formUnion(remote.keys) } }
            if let previous = disk.journal.seen[key] { names.formUnion(previous.keys) }
            allSlots[key] = names
            for name in names.sorted() {
                try Task.checkCancellation()
                let current = slots[name] ?? SyncFiles()
                let naming = saveNaming(key: key, slot: name, date: current.date)
                let base = disk.journal.seen[key]?[name]
                let versions = heads(key, name)
                let published = own.saves[key]?[name]
                if published?.files == current.blobs, current.blobs.values.contains(where: { missing($0) }) {
                    try await upload(current.blobs, urls: current.urls, naming: naming)
                }
                let alreadyPublished = published.map { revision in
                    revision.files == current.blobs && !(base?.includes(revision) ?? false)
                } ?? false
                // The save here came from a device whose list is gone (it was forgotten), and no list left knows of it. It
                // is listed again as following that version, or an older save still in the folder would replace it.
                let known = SaveRevision.joinedClock(versions)
                let unlisted = base.map { base in
                    !base.clock.allSatisfy { known[$0.key, default: 0] >= $0.value } && !(versions.isEmpty && current.blobs.isEmpty)
                } ?? false
                // An interrupted older build can leave an empty state marker. Keep it
                // distinct from a deletion so a valid cloud copy can restore this slot.
                if current.blobs != base?.files || unlisted, SyncSlot.valid(name, files: current.blobs, game: key),
                   !current.blobs.isEmpty || base != nil,
                   !alreadyPublished, !versions.contains(where: { $0.files == current.blobs }) {
                    await status(String(format: "Uploading %@".localized, SyncSlot.title(name)))
                    try await upload(current.blobs, urls: current.urls, naming: naming)
                    if offeredGames[key] == nil { own.games[key] = library[key] }
                    own.saves[key, default: [:]][name] = record(current.blobs, date: current.blobs.isEmpty ? Date() : current.date,
                                                              key: key, slot: name, parents: [base].compactMap { $0 })
                }
                if let choice, choice.conflict.game == key, choice.conflict.slot == name {
                    let versions = heads(key, name)
                    guard Set(versions.map(\.id)) == choice.conflict.heads,
                          let selected = versions.first(where: { $0.id == choice.versionID }) else { continue }
                    // The chosen version's files stay where they are: this catalog now names their hashes too, and a
                    // file is removed only once no device's catalog names it.
                    if offeredGames[key] == nil { own.games[key] = library[key] }
                    own.saves[key, default: [:]][name] = record(selected.files, date: selected.date, key: key, slot: name, parents: versions)
                }
            }
        }
        // All referenced objects exist before publishing. An interrupted pass can safely retry.
        func legacyCatalog(_ kind: SyncLayout.CatalogKind) -> Bool {
            catalogObjects.contains { $0.kind == kind && $0.id == writer && $0.path != SyncLayout.catalog(kind, deviceName: deviceName, id: writer) }
        }
        if let revision = own.miis, sidecars[writer]?.miis != revision || legacyCatalog(.miis) {
            // A writer upgrading an existing inline backup may have only its old cloud copy.
            // Protect it from an older build retiring an ordinary save with the same digest.
            if revision.files.values.contains(where: { missing($0) }) {
                throw SyncProblem("Some cloud files have not arrived yet. Sync again when the provider has finished transferring them.")
            }
            let catalog = SyncCatalog(miis: revision)
            try await publish(catalog, kind: .miis)
            if disk.journal.miiGenerations == nil { disk.journal.miiGenerations = [:] }
            disk.journal.miiGenerations?[writer] = catalog.generation
            try disk.saveJournal()
        }
        if !own.extdata.isEmpty, own.extdata != extdataCatalogs[writer]?.extdata || legacyCatalog(.extdata) {
            let previous = extdataCatalogs[writer]?.generation ?? 0
            guard previous < UInt64.max - 1 else { throw SyncProblem("This device's Nintendo 3DS catalog is full.") }
            let catalog = own.extdataCatalog(generation: previous + 1)
            try await publish(catalog, kind: .extdata)
            if disk.journal.extdataGenerations == nil { disk.journal.extdataGenerations = [:] }
            disk.journal.extdataGenerations?[writer] = catalog.generation
            try disk.saveJournal()
        }
        // BIOS, texture packs and manuals never hold back saves: on a failure the catalog keeps its earlier list.
        do { try await publishExtras(status: status) } catch {
            try Task.checkCancellation()
            own.extras = original.extras
            warn(String(format: "BIOS, texture packs and manuals weren't synced: %@".localized, error.localizedDescription))
        }
        // Format 1 left this device's saves under flat names: into the readable folders before publishing.
        for (key, slots) in own.saves {
            for (slot, revision) in slots where revision.writer == writer {
                try await moveIntoPlace(revision.files, naming: saveNaming(key: key, slot: slot, date: revision.date))
            }
        }
        // The small files, then the catalog last: the others take its arrival as the end of this sync. A save whose game
        // has just moved into the catalog stays beside it until that catalog is in the folder.
        var listed = own, held = SyncHeldSaves(writer: writer)
        listed.saves = own.saves.filter { key, _ in key == SyncSlot.consoleKey || own.games[key] != nil }
        held.saves = own.saves.filter { key, _ in key != SyncSlot.consoleKey && own.games[key] == nil }
        for (key, slots) in ownHeld?.saves ?? [:] where held.saves[key] == nil {
            let moving = slots.filter { slot, _ in original.saves[key]?[slot] == nil }
            if !moving.isEmpty { held.saves[key] = moving }
        }
        var numbers = SyncRequestNumbers()
        let before = original.onRequest
        if !held.saves.isEmpty { numbers.saves = try await publishSide(held, was: heldSaves[writer], number: before?.saves) }
        var offering = SyncOffers(writer: writer)
        offering.games = offeredGames
        offering.extras.bios = offeredFiles
        offering.sends.games = scans.filter { sentGames.contains($0.game.id) }.map { $0.entry.key }.sorted()
        offering.sends.bios = (own.extras?.bios ?? [:]).filter { isSent($0.key) }.mapValues(\.hash)
        numbers.offers = try await publishSide(offering, was: offers[writer], number: before?.offers)
        let present = Set(ids.keys).union(disk.journal.installed.filter { existing.contains($0.value) }.keys)
        let asking = ownWants(here: present, allow: allowDownload, restoreRemoved: restoreRemoved)
        numbers.wants = try await publishSide(asking, was: wants[writer], number: before?.wants)
        SyncLog.write("on request: holding \(holding), offers \(offeredGames.count) games and \(offeredFiles.count) files, asks for \(asking.games.count) and \(asking.bios.count), \(held.saves.count) games' saves beside the list")
        own.onRequest = numbers
        listed.onRequest = numbers
        if listed.ordinary != original.ordinary || ownInlineMiis != nil || (catalogs[writer] != nil && original.format != SyncCatalog.currentFormat) || legacyCatalog(.main) {
            own.generation += 1
            listed.generation = own.generation
            try await publish(listed.ordinary, kind: .main)
            disk.journal.generations[writer] = own.generation
            try disk.saveJournal()
        }
        // Small files in an earlier folder of this device, and a saves.json with nothing left in it, go once no catalog
        // counts on them.
        let ownFolder = SyncLayout.deviceFolder(name: deviceName, id: writer) + "/"
        for side in ownSides where side.path != ownFolder + side.kind.file || (side.kind == .saves && held.saves.isEmpty) {
            if let object = objects[side.path] { try await storage.remove(object); objects[side.path] = nil }
        }
        if held.saves.isEmpty, disk.journal.held != nil {
            disk.journal.held = nil
            try disk.saveJournal()
        }
        // Play history never holds back saves: a failure here is left for the next pass.
        do { try await syncPlay(store: store, games: games, ids: ids) } catch { try Task.checkCancellation() }
        let installedBefore = Set(ids.keys)
        var conflicts: [SyncConflict] = []
        // Apply progress for installed games first. A missing or very large remote disc cannot
        // hold back the publication of a battery save the player just made on this device.
        let keys = allSlots.keys.sorted { (downloads[$0] == nil ? 0 : 1, $0) < (downloads[$1] == nil ? 0 : 1, $1) }
        progress.begin("Downloading %@", games: downloads.count,
                       bytes: downloads.values.reduce(0) { $0 + $1.files.values.reduce(0) { $0 + $1.size } })
        defer { Task { await progress.end() } }
        for key in keys {
            if let entry = downloads[key] {
                await progress.next(entry.title)
                let staging = try await download(entry.files)
                let previous = disk.journal.installed[key]
                let game = try await MainActor.run {
                    try Task.checkCancellation()
                    return try store.installSyncedGame(entry, from: staging, reusing: previous)
                }
                changedHere = true
                ids[key] = game.id
                disk.journal.installed[key] = game.id
                try disk.saveJournal()
                await installed(game.id)
            }
            for name in allSlots[key, default: []].sorted() {
                try Task.checkCancellation()
                let versions = heads(key, name)
                guard var winner = versions.first else { continue }
                let current = local[key]?[name]?.blobs ?? [:]
                if !versions.allSatisfy({ $0.files == winner.files }) {
                    let title = (library[key] ?? offeredGames[key])?.title ?? "Console storage"
                    conflicts.append(SyncConflict(game: key, slot: name, title: title, versions: versions))
                    if let match = versions.first(where: { $0.files == current }) { disk.journal.seen[key, default: [:]][name] = match }
                    continue
                }
                winner.clock = SaveRevision.joinedClock(versions)
                // A Switch save can only go into a save folder this device's game has made, and sync never deletes one.
                // Until then the slot is left as unseen, so it isn't taken for a local deletion.
                if key == SyncSlot.consoleKey, name.hasPrefix("switch/"), winner.files != current,
                   winner.files.isEmpty || SwitchSaves.folder(for: String(name.dropFirst("switch/".count)), in: disk.support) == nil {
                    continue
                }
                if winner.files != current {
                    await status(String(format: "Restoring %@".localized, SyncSlot.title(name)))
                    let staging = try await download(winner.files)
                    defer { try? fm.removeItem(at: staging) }
                    let id = ids[key]
                    let version = winner
                    let placed = try await MainActor.run {
                        try Task.checkCancellation()
                        // The save is still the one this pass looked at and recorded. One that can't be read is being written.
                        guard let now = try? disk.slot(name, for: id), now == current else { return false }
                        try disk.installSlot(name, gameID: id, revision: version, staged: staging)
                        return true
                    }
                    guard placed else {
                        SyncLog.write("left alone, changed during the sync: \(name)")
                        savesChanged = true
                        continue
                    }
                    changedHere = true
                    disk.journal.seen[key, default: [:]][name] = winner
                    try disk.saveJournal()
                } else { disk.journal.seen[key, default: [:]][name] = winner }
            }
        }
        do { try await installExtras(status: status) } catch {
            try Task.checkCancellation()
            if files != nil { warn(String(format: "Some system files weren't added: %@".localized, error.localizedDescription)) }
        }
        for (device, catalog) in catalogs where device != writer {
            for (path, blob) in sentHere(catalog.extras?.bios ?? [:], by: device) where fm.fileExists(atPath: SyncExtraKind.bios.localURL(path).path) {
                disk.journal.received = (disk.journal.received ?? []).union([path + "#" + blob.hash])
            }
        }
        // What the other devices have, as it stands after this pass: what just arrived is here now.
        self.cloudOnly.removeAll { ids[$0.key] != nil }
        let everything = otherOffers.reduce(into: library) { $0.merge($1.games) { first, _ in first } }
        cloudHere = everything.filter { key, entry in
            elsewhere.contains(key) && GameSystem(rawValue: entry.system) != nil
                && (ids[key] != nil || disk.journal.installed[key].map(existing.contains) ?? false)
        }
        .map { CloudGame(key: $0.key, entry: $0.value) }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        cloudFiles = listCloudFiles()
        // Games that arrived in this pass get their play history too.
        do { try await applyPlay(to: store, ids: ids.filter { !installedBefore.contains($0.key) }) } catch { try Task.checkCancellation() }
        disk.finishScan()
        try disk.saveJournal()
        // Retire save data this device no longer uses, after publishing its replacement: only save files (games are
        // shared and kept), and only bytes no device's catalog names any more (a file can serve several devices).
        func hashes(_ catalog: SyncCatalog) -> Set<String> {
            Set(catalog.saves.values.flatMap { slots in slots.values.flatMap { $0.files.values.map(\.hash) } })
        }
        var previous = hashes(original).union(original.extras?.hashes ?? [])
        previous.formUnion(ownHeld?.hashes ?? [])
        if let inline = ownInlineMiis { previous.formUnion(inline.files.values.map(\.hash)) }
        var used = hashes(own).union(own.extras?.hashes ?? [])
        for (id, catalog) in catalogs where id != writer {
            used.formUnion(hashes(catalog))
            used.formUnion(catalog.extras?.hashes ?? [])
            used.formUnion(catalog.games.values.flatMap { $0.files.values.map(\.hash) })
        }
        for (id, file) in heldSaves where id != writer { used.formUnion(file.hashes) }
        for catalog in sidecars.values.map({ $0 }) + extdataCatalogs.values.map({ $0 }) { used.formUnion(hashes(catalog)) }
        let retired = previous.subtracting(used)
        for object in Array(objects.values) {
            try Task.checkCancellation()
            let base = SyncLayout.base(object.name).base
            guard let hash = SyncLayout.hash(in: base), retired.contains(hash), SyncLayout.isSave(base) || SyncLayout.isExtra(base),
                  // Format 1 names carry their writer: only this device's own.
                  !SyncLayout.isLegacy(base) || base.contains(writer.uuidString) else { continue }
            try await storage.remove(object)
        }
        if objects[SyncLayout.readMe] == nil {
            let file = temp()
            try Data(SyncLayout.readMeText.utf8).write(to: file)
            _ = try? await storage.upload(file, name: SyncLayout.readMe, replacing: nil)
        }
        try? fm.removeItem(at: partials)
        // Games and system files are in the library now: no second copy of them here.
        await storage.freeLocalCopies(of: objects.values.filter { object in
            object.name.hasPrefix(SyncLayout.games + "/") || SyncLayout.isExtra(SyncLayout.base(object.name).base)
        })
        return conflicts.sorted { ($0.title, $0.slot) < ($1.title, $1.slot) }
    }
}

/// A game in the cloud library that isn't on this device.
/// One device's sync list in the folder.
/// A device's list, or one of its small files, that was in the sync folder before and isn't now (or an older copy is).
/// A cloud brings it back by itself after a while; over Wi-Fi nothing does.
struct SyncListMissing: LocalizedError {
    let device: String?
    /// The other device, when its whole list is gone: the player can choose to carry on without it.
    var gone: UUID?
    let text: String
    var errorDescription: String? { text.localized }

    var overWiFi: String {
        guard let device, !device.isEmpty else {
            return "A device's sync list is missing on the other device, so syncing can't go on. If this keeps happening, tap Disconnect below, then pair the two again. Your games and saves stay.".localized
        }
        return String(format: "The sync list of “%@” is missing on the other device, so syncing can't go on. If this keeps happening, tap Disconnect below, then pair the two again. Your games and saves stay.".localized, device)
    }
}

struct SyncDevice: Codable, Hashable, Identifiable {
    let id: UUID
    let name: String
    let games: Int
    let isThis: Bool
}

struct CloudGame: Codable, Hashable, Identifiable {
    let key: String
    let title: String
    let system: String
    let size: Int64
    /// The device that has it, while its files aren't in the folder. Nil once they are.
    var from: String?
    var id: String { key }
}

extension CloudGame {
    init(key: String, entry: SyncedGame, from: String? = nil) {
        self.init(key: key, title: entry.title, system: entry.system, size: entry.files.values.reduce(0) { $0 + $1.size }, from: from)
    }
}

/// A system file another device has, or the Switch's firmware as one.
struct CloudFile: Codable, Hashable, Identifiable {
    let id: String
    let size: Int64
    let here: Bool
    /// The device that has it, while it isn't in the folder.
    var from: String?
    var title: String { SyncExtraKind.title(id) }
}

/// Something another device has, to choose: a game or a system file.
struct SyncOffer: Identifiable, Hashable {
    let id: String
    let key: String
    let isFile: Bool
    let title: String
    let size: Int64
    /// Nil for a system file whose console its name doesn't tell.
    let system: GameSystem?
    /// Already on this device.
    let here: Bool
    /// The device that has to send it first. Nil when it is in the folder.
    let from: String?

    init(_ game: CloudGame, here: Bool) {
        (id, key, isFile, title, size) = ("game:" + game.key, game.key, false, game.title, game.size)
        system = GameSystem(rawValue: game.system)
        self.here = here
        from = game.from
    }

    init(_ file: CloudFile) {
        (id, key, isFile, title, size) = ("file:" + file.id, file.id, true, file.title, file.size)
        system = SyncExtraKind.system(of: file.id)
        here = file.here
        from = file.from
    }
}

/// How far a sync's game transfers are: which game of how many, how many bytes, and a rough time left from the speed
/// so far. Only games count; saves are small and quick.
final class SyncProgress {
    /// The line to show (nil: keep the current one) and how far along, 0...1 (nil: no bar).
    var report: (@MainActor (String?, Double?) -> Void)?
    private var format = "", title = ""
    private var games = 0, game = 0
    private var total: Int64 = 0, done: Int64 = 0, moved: Int64 = 0
    private var start = Date()
    private var active = false

    func begin(_ format: String, games: Int, bytes: Int64) {
        self.format = format
        self.games = games
        game = 0
        total = bytes
        done = 0
        moved = 0
        start = Date()
        active = games > 0
    }

    func next(_ title: String) async {
        guard active else { return }
        game = min(game + 1, games)
        self.title = title
        await send()
    }

    /// `skipped`: bytes already in place (an earlier sync sent them), which count as done but not toward the speed.
    func add(_ bytes: Int64, skipped: Bool = false) async {
        guard active else { return }
        done += bytes
        if !skipped { moved += bytes }
        await send()
    }

    func end() async {
        guard active else { return }
        active = false
        await report?(nil, nil)
    }

    private func send() async {
        let sizes = ByteCountFormatter()
        sizes.countStyle = .file
        var parts = [String(format: format.localized, title),
                     String(format: "game %lld of %lld".localized, game, games)]
        if total > 0 { parts.append(String(format: "%@ of %@".localized, sizes.string(fromByteCount: done), sizes.string(fromByteCount: total))) }
        let elapsed = Date().timeIntervalSince(start)
        if moved > 4 << 20, elapsed > 5, total > done {
            let left = Double(total - done) / (Double(moved) / elapsed)
            if left < 60 { parts.append("less than a minute left".localized) } else {
                let time = DateComponentsFormatter()
                time.unitsStyle = .short
                time.allowedUnits = left >= 3600 ? [.hour, .minute] : [.minute]
                time.maximumUnitCount = 2
                parts.append(String(format: "about %@ left".localized, time.string(from: left) ?? ""))
            }
        }
        let fraction = total > 0 ? min(1, Double(done) / Double(total)) : nil
        await report?(parts.joined(separator: " · "), fraction)
    }
}
