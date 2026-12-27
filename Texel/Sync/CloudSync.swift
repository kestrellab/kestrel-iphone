import AuthenticationServices
import BackgroundTasks
import Observation
import UIKit

extension Notification.Name {
    static let texelLibraryContentsChanged = Notification.Name("TexelLibraryContentsChanged")
}

@MainActor @Observable
final class CloudSync {
    /// What this device syncs with: one cloud service or folder, or any number of devices over Wi-Fi. Each has a sync
    /// folder of its own, so this device has its own lists and journal in each and carries saves from one to the next.
    private(set) var connections: [SyncConnection] = []
    var connection: SyncConnection? { connections.first }
    private(set) var lastSync: Date?
    /// What the last sync with each of them found there, by connection.
    private(set) var reports: [UUID: SyncReport] = [:]
    /// Why the last sync left one of several devices out ("Not reachable").
    private(set) var placeNotes: [UUID: String] = [:]
    /// The one the running sync is with.
    private(set) var current: UUID?
    /// This device's ID with each device it has paired with, by that device's name: pairing again finds the same one.
    @ObservationIgnored private var identities: [String: UUID] = [:]
    private(set) var automatic = true
    private(set) var isWorking = false
    private(set) var signingIn = false
    private(set) var status = ""
    /// How far the games being sent or fetched are, 0...1, while there are some (nil: no bar)
    private(set) var fraction: Double?
    private(set) var problem: String? { didSet { if problem == nil { missing = nil } } }
    /// Wi-Fi sync stopped because this device's list is gone: the player can carry on without it.
    private(set) var missing: SyncDevice?
    @ObservationIgnored private var missingPlace: UUID?
    /// What the last finished sync sent and received, so a sync that moved nothing doesn't pass for one that did.
    private(set) var lastResult: String?
    /// Why the running sync is being stopped, when it isn't the player's own Stop: shown if it ends early.
    @ObservationIgnored private var stopReason: String?
    @ObservationIgnored private var loggedStep = ""

    private func note(_ step: String) {
        guard step != loggedStep else { return }
        loggedStep = step
        SyncLog.write("step: " + step)
    }
    /// Saves to choose between, by connection.
    private var openConflicts: [UUID: [SyncConflict]] = [:]
    /// One at a time for each save: the same one can be open with two devices, and choosing settles both.
    var conflicts: [SyncConflict] {
        var seen = Set<String>()
        return connections.flatMap { openConflicts[$0.id] ?? [] }.filter { seen.insert($0.id).inserted }
    }
    /// Off: every game syncs. On: only the games the player picks (chosenGames here, chosenCloud to download).
    private(set) var chooseGames = false
    /// Connected, and nothing synced yet: the player starts the first sync, so a whole library isn't sent by surprise.
    var waitsToStart: Bool { !waiting.isEmpty }
    /// The connections that wait for that.
    private(set) var waiting: Set<UUID> = []
    private(set) var chosenGames: Set<UUID> = []
    private(set) var chosenCloud: Set<String> = []
    /// Cloud games not on this device, as the last sync found them.
    private(set) var cloudGames: [CloudGame] = []
    /// Games other devices have that are on this device too, and the system files they have.
    private(set) var cloudHere: [CloudGame] = []
    private(set) var cloudFiles: [CloudFile] = []
    /// System files to get from the other devices, and the ones sent from here (nil: the player hasn't chosen yet, so all
    /// of them when BIOS sync is on).
    private(set) var chosenFiles: Set<String> = []
    /// System files the player took back: they don't come by themselves until picked again.
    @ObservationIgnored private var declinedFiles: Set<String> = []
    private(set) var sentFiles: Set<String>?
    /// Sent on purpose: the other devices add these by themselves. Games by ID, system files as in `sentFiles`.
    private(set) var pushedGames: Set<UUID> = []
    private(set) var pushedFiles: Set<String> = []
    /// Devices the player forgot whose lists are still in the folder: the next sync that reaches it takes them out.
    /// By connection.
    private var forgetting: [UUID: Set<UUID>] = [:]
    /// Devices with an older version, for which everything shared is uploaded straight away.
    private(set) var olderDevices: [String] = []
    /// Marked in the lists but not added yet (SyncOffer.id). Kept from one console's page to the next.
    private(set) var marks: Set<String> = []
    @ObservationIgnored private var sendingChanged = false
    @ObservationIgnored private var again = false
    /// The sync running now follows one that found a save changed under it: that happens once in a row.
    @ObservationIgnored private var followsChange = false
    /// The devices with a sync list in the folder, as the last sync found them.
    private(set) var devices: [SyncDevice] = []

    /// Everything the other devices have, to choose from.
    var offers: [SyncOffer] {
        cloudFiles.map { SyncOffer($0) } + cloudGames.map { SyncOffer($0, here: false) } + cloudHere.map { SyncOffer($0, here: true) }
    }
    /// iCloud (automatic) on this device: nil until checked.
    private(set) var icloud: ICloudContainer.Status?
    private(set) var checkingICloud = false
    /// Once, for a player who syncs through a chosen folder: offer to move to iCloud (automatic). Never switched silently.
    var offerICloud = false
    @ObservationIgnored private weak var library: LibraryStore?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// The system task that keeps a game transfer going in the background (iOS 26), while one runs.
    @ObservationIgnored private var background: AnyObject?
    @ObservationIgnored private var backgroundAsked = false
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    /// Seconds between looks at the paired devices. The test asks more often.
    @ObservationIgnored var watchInterval = 10.0
    @ObservationIgnored private var players = Set<UUID>() { didSet { openShare() } }
    @ObservationIgnored private var active = false
    @ObservationIgnored private var retry = false
    @ObservationIgnored private let signIn = CloudSignIn()
    /// A first launch: no sync settings and nothing recorded by the onboarding or What's New.
    @ObservationIgnored private var freshInstall = false
    private static let defaultKey = "kestrel.icloudDefault.v1"
    private static let offerKey = "kestrel.icloudOffer.v1"

    private struct Settings: Codable {
        var connection: SyncConnection?
        var automatic: Bool
        var lastSync: Date?
        var chooseGames: Bool?
        var waitsToStart: Bool?
        var chosenGames: Set<UUID>?
        var chosenCloud: Set<String>?
        var cloudGames: [CloudGame]?
        var lastResult: String?
        var devices: [SyncDevice]?
        var cloudHere: [CloudGame]?
        var cloudFiles: [CloudFile]?
        var chosenFiles: Set<String>?
        var sentFiles: Set<String>?
        var pushedGames: Set<UUID>?
        var pushedFiles: Set<String>?
        var forgetting: Set<UUID>?
        var declinedFiles: Set<String>?
        /// The connections after the first, which stays in `connection` for older builds.
        var moreConnections: [SyncConnection]?
        var reports: [UUID: SyncReport]?
        var waiting: Set<UUID>?
        var forgettingAt: [UUID: Set<UUID>]?
        var identities: [String: UUID]?
    }

    private static var settingsURL: URL {
        URL.applicationSupportDirectory.appendingPathComponent("CloudSync/settings.json")
    }

    init() {
        guard FileManager.default.fileExists(atPath: Self.settingsURL.path) else {
            let defaults = UserDefaults.standard
            freshInstall = !defaults.bool(forKey: Self.defaultKey) && !defaults.bool(forKey: "onboarding.done")
                && defaults.string(forKey: "whatsNew.lastShownVersion") == nil
            return
        }
        do {
            let saved = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: Self.settingsURL))
            connections = [saved.connection].compactMap { $0 } + (saved.moreConnections ?? [])
            automatic = saved.automatic
            lastSync = saved.lastSync
            chooseGames = saved.chooseGames ?? false
            waiting = saved.waiting ?? (saved.waitsToStart == true ? Set(connections.map(\.id)) : [])
            chosenGames = saved.chosenGames ?? []
            chosenCloud = saved.chosenCloud ?? []
            cloudGames = saved.cloudGames ?? []
            devices = saved.devices ?? []
            cloudHere = saved.cloudHere ?? []
            cloudFiles = saved.cloudFiles ?? []
            chosenFiles = saved.chosenFiles ?? []
            sentFiles = saved.sentFiles
            pushedGames = saved.pushedGames ?? []
            pushedFiles = saved.pushedFiles ?? []
            forgetting = saved.forgettingAt ?? connections.first.flatMap { first in
                saved.forgetting.map { $0.isEmpty ? [:] : [first.id: $0] }
            } ?? [:]
            identities = saved.identities ?? [:]
            for place in connections where place.service == .wifi && place.hosted != true {
                if let name = place.folderName { identities[name] = place.id }
            }
            // Settings from a version with one connection: what it found belongs to that one.
            reports = saved.reports ?? connections.first.flatMap { first in
                saved.lastSync.map { [first.id: SyncReport(lastSync: $0, cloudGames: cloudGames, cloudHere: cloudHere, cloudFiles: cloudFiles, devices: devices)] }
            } ?? [:]
            declinedFiles = saved.declinedFiles ?? []
            lastResult = saved.lastResult
        } catch { problem = error.localizedDescription }
    }

    private func persist() throws {
        var directory = Self.settingsURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let settings = Settings(connection: connection, automatic: automatic, lastSync: lastSync, chooseGames: chooseGames, waitsToStart: waitsToStart,
                                chosenGames: chosenGames, chosenCloud: chosenCloud, cloudGames: cloudGames,
                                lastResult: lastResult, devices: devices, cloudHere: cloudHere, cloudFiles: cloudFiles,
                                chosenFiles: chosenFiles, sentFiles: sentFiles, pushedGames: pushedGames, pushedFiles: pushedFiles,
                                forgetting: connections.first.flatMap { forgetting[$0.id] },
                                declinedFiles: declinedFiles, moreConnections: Array(connections.dropFirst()), reports: reports,
                                waiting: waiting, forgettingAt: forgetting, identities: identities)
        try JSONEncoder().encode(settings).write(to: Self.settingsURL, options: .atomic)
    }

    func attach(_ library: LibraryStore) {
        self.library = library
        WifiShare.shared.synced = { [weak self] in self?.guestSynced() }
        WifiShare.shared.isSyncing = { [weak self] in self?.isWorking ?? false }
        openShare()
        let fresh = freshInstall && library.games.isEmpty
        freshInstall = false
        schedule()
        Task {
            await refreshICloud()
            if fresh {
                // New installs sync through iCloud (automatic) when it's available. Otherwise the player chooses later.
                UserDefaults.standard.set(true, forKey: Self.defaultKey)
                if icloud == .available, connection == nil {
                    do { try connect(SyncConnection(service: .icloud)) } catch { problem = error.localizedDescription }
                }
            } else if connection?.service == .folder, icloud == .available, players.isEmpty,
                      !UserDefaults.standard.bool(forKey: Self.offerKey) {
                offerICloud = true
            }
        }
    }
    func foreground(_ value: Bool) {
        active = value
        openShare()
        if value { schedule(); Task { await refreshICloud() } } else { scheduled?.cancel() }
        watcher?.cancel()
        watcher = value ? Task { await watch() } : nil
    }

    /// While the app is open and no game is, asks the paired devices whether their saves have changed, and syncs when one's
    /// have: closing a game on the PC or on Android is enough for its save to arrive here, and on the others.
    private func watch() async {
        /// Devices that didn't answer are asked less often: each try waits a few seconds.
        var later: [UUID: Date] = [:]
        var quiet = Date.distantPast, last = Date.distantPast, gap = watchInterval
        while true {
            do { try await Task.sleep(for: .seconds(watchInterval)) } catch { return }
            guard canWatch, Date() >= quiet else { continue }
            for place in connections where place.service == .wifi && !waiting.contains(place.id) {
                guard let host = place.host, later[place.id] ?? .distantPast < Date() else { continue }
                let seen = WifiSeen.shared[place.id]
                // Its version doesn't say when something changes. It isn't asked again until another sync finds that it does.
                if let seen, seen.changed == nil { continue }
                let hello = await WifiSync.greet(host)
                guard !Task.isCancelled else { return }
                guard canWatch else { break }
                guard let hello, hello.name == place.folderName else { later[place.id] = Date(timeIntervalSinceNow: watchInterval * 6); continue }
                later[place.id] = nil
                guard let changed = hello.changed else { WifiSeen.shared[place.id] = .init(changed: nil); continue }
                guard changed != seen?.changed else { continue }
                // Two devices that kept setting each other off would never stop syncing: each one straight after another waits longer.
                gap = Date().timeIntervalSince(last) < gap * 3 ? min(gap * 2, 300) : watchInterval
                last = Date()
                quiet = last.addingTimeInterval(gap)
                SyncLog.write("something changed on \(hello.name)")
                syncNow(automatic: true)
                break
            }
        }
    }

    // MARK: Other iPhones syncing with this one

    /// The folder this device keeps for them, as one of the places it syncs with.
    var share: SyncConnection? { connections.first { $0.hosted == true } }
    /// The devices this one goes to itself.
    var others: [SyncConnection] { connections.filter { $0.hosted != true } }

    /// They can connect while the app is open and no game is.
    private func openShare() {
        guard share != nil, library != nil else { return }
        if active, players.isEmpty { WifiShare.shared.open() } else { WifiShare.shared.close(after: active ? 0 : 20) }
    }

    func setSharing(_ on: Bool) {
        guard on != (share != nil) else { return }
        do {
            if on {
                guard canAddDevice else { throw SyncProblem("Disconnect the current service before choosing another.") }
                try connect(SyncConnection(id: WifiShare.shared.writer, service: .wifi, folderName: "Shared from this device".localized, hosted: true))
                openShare()
            } else if let share {
                disconnect(share)
                if self.share == nil { WifiShare.shared.turnOff() }
            }
        } catch { problem = error.localizedDescription }
    }

    /// One of them has sent its changes: they go into the library here, and on to the other devices.
    private func guestSynced() {
        guard automatic, active, players.isEmpty else { return }
        if work == nil { syncNow(automatic: true) } else { again = true }
    }

    private var canWatch: Bool { active && automatic && players.isEmpty && work == nil && !signingIn }

    /// Whether iCloud (automatic) can be used on this device right now.
    func refreshICloud() async {
        icloud = await ICloudContainer.check()
    }

    func beginPlaying(_ id: UUID) {
        players.insert(id)
        scheduled?.cancel()
        if work != nil { stopReason = "a game was opened".localized; SyncLog.write("stopping: a game was opened") }
        work?.cancel()
    }
    func endPlaying(_ id: UUID) { players.remove(id); schedule() }
    /// Whether a game is open, so nothing else takes over the screen.
    var isPlaying: Bool { !players.isEmpty }
    func libraryChanged() {
        if work != nil { SyncLog.write("restarting: the library changed") }
        work?.cancel()
        schedule()
    }

    func setAutomatic(_ value: Bool) {
        automatic = value
        do { try persist() } catch { problem = error.localizedDescription }
        if value { schedule() } else { scheduled?.cancel() }
    }

    private func schedule() {
        scheduled?.cancel()
        guard active, automatic, connections.contains(where: { !waiting.contains($0.id) }), players.isEmpty else { return }
        scheduled = Task {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            if work != nil { retry = true } else { syncNow(automatic: true) }
        }
    }

    func chooseFolder(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else { problem = "Files did not grant access to that folder."; return }
        defer { url.stopAccessingSecurityScopedResource() }
        do {
            let path = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
            guard !path.starts(with: URL.documentsDirectory.resolvingSymlinksInPath().pathComponents) else {
                throw SyncProblem("Choose a cloud folder outside Kestrel Lab’s local game library.")
            }
            let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            try connect(SyncConnection(service: .folder, bookmark: bookmark, folderName: url.lastPathComponent))
        } catch { problem = error.localizedDescription }
    }

    /// iCloud Sync: the same folder sync, in Kestrel Lab's own iCloud container, so there is no folder to choose.
    func connectICloud() {
        guard !checkingICloud else { return }
        checkingICloud = true
        Task {
            await refreshICloud()
            checkingICloud = false
            guard usableICloud() else { return }
            do { try connect(SyncConnection(service: .icloud)) } catch { problem = error.localizedDescription }
        }
    }

    /// Moves a folder-sync player to iCloud (automatic). Games and saves stay on this device and in the old folder,
    /// which the player can delete once every device has switched.
    func switchToICloud() {
        guard connection?.service == .folder, !checkingICloud else { return }
        offerICloud = false
        UserDefaults.standard.set(true, forKey: Self.offerKey)
        checkingICloud = true
        Task {
            await refreshICloud()
            checkingICloud = false
            guard usableICloud() else { return }
            guard work == nil else { problem = "Wait for the current sync to finish, then switch to iCloud."; return }
            disconnect()
            guard connection == nil else { return }
            do { try connect(SyncConnection(service: .icloud)) } catch { problem = error.localizedDescription }
        }
    }

    func declineICloudOffer() {
        offerICloud = false
        UserDefaults.standard.set(true, forKey: Self.offerKey)
    }

    private func usableICloud() -> Bool {
        switch icloud {
        case .available: return true
        case .notSetUp: problem = ICloudContainer.notSetUpMessage
        case .unavailable, nil: problem = ICloudContainer.unavailableMessage
        }
        return false
    }

    func connectAccount(_ service: SyncService) async {
        guard !signingIn, !isWorking else { return }
        signingIn = true
        defer { signingIn = false }
        do {
            let new = try await signIn.connect(service)
            do { try connect(new) } catch { SyncCredentials.forget(new.id); throw error }
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
        } catch { problem = error.localizedDescription }
    }

    /// Moves a Google Drive connection from the app's hidden folder to an ordinary one in My Drive. Everything is sent
    /// again from this device (Drive can't move files out of the hidden folder), whose copy stays until it is deleted.
    func showDriveFolder() async {
        guard let old = connection, old.service == .google, old.visible != true, !signingIn, work == nil else { return }
        signingIn = true
        defer { signingIn = false }
        do {
            var new = try await signIn.connect(.google, scope: SyncConnection.visibleScope + " " + SyncConnection.hiddenScope)
            new.hiddenCopy = true
            // A sync may have started by itself while Google's page was open.
            guard work == nil else {
                SyncCredentials.forget(new.id)
                throw SyncProblem("Wait for the current sync to finish, then try again.")
            }
            disconnect()
            guard connection == nil else { SyncCredentials.forget(new.id); return }
            do { try connect(new) } catch { SyncCredentials.forget(new.id); throw error }
            syncNow()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
        } catch { problem = error.localizedDescription }
    }

    /// Deletes everything in the app's hidden Google Drive folder, once the player has confirmed it.
    func deleteHiddenCopy() {
        guard let current = connection, current.visible == true, current.hiddenCopy == true, work == nil else { return }
        scheduled?.cancel()
        isWorking = true
        problem = nil
        stopReason = nil
        status = "Deleting the hidden copy"
        work = Task {
            defer {
                isWorking = false
                fraction = nil
                work = nil
                status = ""
                if again { again = false; syncNow(automatic: true) }
            }
            do {
                var hidden = current
                hidden.visible = false
                let storage = AccountSyncStorage(hidden)
                let objects = try await storage.list()
                SyncLog.write("deleting the hidden copy: \(objects.count) files")
                var done = 0
                for object in objects {
                    try Task.checkCancellation()
                    try await storage.remove(object)
                    done += 1
                    fraction = Double(done) / Double(objects.count)
                }
                SyncLog.write("hidden copy deleted")
                if !connections.isEmpty { connections[0].hiddenCopy = nil }
                try persist()
            } catch {
                SyncLog.write("deleting the hidden copy stopped: \(SyncLog.describe(error))")
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    /// Whether another device can be added: Wi-Fi devices go together, a cloud service stays the only one.
    var canAddDevice: Bool { connections.allSatisfy { $0.service == .wifi } }

    /// Wi-Fi sync: pairs with a PC or an Android device found on the network (or typed in by address) using the code it
    /// shows. One that is paired already gets a new key and keeps its place.
    func connectPC(_ found: WifiSync.Found?, address: String?, code: String) async {
        guard !signingIn, canAddDevice else { return }
        signingIn = true
        defer { signingIn = false }
        do {
            let host: String
            if let found { host = try await WifiSync.resolve(found.endpoint) }
            else if let address = address?.trimmingCharacters(in: .whitespaces), !address.isEmpty { host = address }
            else { throw SyncProblem("Choose the other device or type its address.") }
            // Its name first: which ID this device uses there depends on it. It says that itself: Bonjour may show another
            // when two devices share one.
            var name = await WifiSync.hello(host)
            if name == nil { name = found?.name }
            guard let name else {
                throw SyncProblem("Kestrel Lab didn't answer at that address. Check the address, and that Wi-Fi sync is on there.")
            }
            if share != nil, name == WifiShare.shared.name { throw SyncProblem("That is this device. Choose the other one.") }
            let id = identity(for: name)
            let result = try await WifiSync.pair(host: host, code: code, phone: id, name: SyncDeviceName.current)
            try SyncCredentials.save(result.key.base64EncodedString(), id: id)
            if let index = connections.firstIndex(where: { $0.id == id }) {
                connections[index].host = host
                placeNotes[id] = nil
                try persist()
                problem = nil
                if work == nil { syncNow(automatic: true) } else { again = true }
                return
            }
            do { try connect(SyncConnection(id: id, service: .wifi, folderName: name, host: host)) }
            catch { SyncCredentials.forget(id); throw error }
        } catch { problem = error.localizedDescription }
    }

    /// The ID this device goes by with one paired device. They have to differ: each one's folder has its own lists, and
    /// what was seen in one says nothing about another.
    private func identity(for name: String) -> UUID {
        if let paired = connections.first(where: { $0.service == .wifi && $0.folderName == name }) { return paired.id }
        if let known = identities[name] { return known }
        let own = SyncDeviceID.current
        if !identities.values.contains(own), !connections.contains(where: { $0.id == own }) { return own }
        return SyncDeviceID.id(for: name)
    }

    private func connect(_ new: SyncConnection) throws {
        let adding = !connections.isEmpty
        guard adding ? new.service == .wifi && canAddDevice : work == nil else {
            throw SyncProblem("Disconnect the current service before choosing another.")
        }
        connections.append(new)
        if !adding {
            lastSync = nil
            lastResult = nil
        }
        if new.service == .wifi, new.hosted != true, let name = new.folderName { identities[name] = new.id }
        // iCloud is the automatic one: it starts by itself, as its switch says.
        if new.service != .icloud { waiting.insert(new.id) }
        do { try persist() } catch {
            connections.removeAll { $0.id == new.id }
            waiting.remove(new.id)
            throw error
        }
        problem = nil
        if !waitsToStart { syncNow() }
    }

    /// Stops syncing with one of the connections, or the only one.
    func disconnect(_ place: SyncConnection? = nil) {
        guard let old = place ?? connections.first, connections.contains(where: { $0.id == old.id }), work == nil else { return }
        scheduled?.cancel()
        let before = (connections, waiting, reports, forgetting, lastSync, chosenCloud, chosenFiles)
        connections.removeAll { $0.id == old.id }
        waiting.remove(old.id)
        reports[old.id] = nil
        forgetting[old.id] = nil
        if connections.isEmpty {
            lastSync = nil
            // Cloud picks belong to that folder: a new connection starts with none.
            chosenCloud = []
            chosenFiles = []
        }
        merge()
        do { try persist() } catch {
            (connections, waiting, reports, forgetting, lastSync, chosenCloud, chosenFiles) = before
            merge()
            problem = error.localizedDescription; return
        }
        SyncCredentials.forget(old.id)
        try? FileManager.default.removeItem(at: Self.settingsURL.deletingLastPathComponent().appendingPathComponent(old.id.uuidString + ".json"))
        try? FileManager.default.removeItem(at: Self.settingsURL.deletingLastPathComponent().appendingPathComponent("Transfers-" + old.id.uuidString))
        openConflicts[old.id] = nil
        placeNotes[old.id] = nil
        marks = connections.isEmpty ? [] : marks.intersection(offers.filter { !$0.here }.map(\.id))
        problem = nil
        status = ""
        schedule()
    }

    /// What all the connections have, as one list. A game that is here, whichever of them says so, isn't one to add.
    private func merge() {
        let all = connections.compactMap { place in reports[place.id].map { (place.id, $0) } }
        var here: [String: CloudGame] = [:], games: [String: CloudGame] = [:], files: [String: CloudFile] = [:]
        for (_, report) in all { here.merge(report.cloudHere.map { ($0.key, $0) }) { first, _ in first } }
        for (_, report) in all {
            // One whose files are in a folder already comes before one that is only offered.
            for game in report.cloudGames where here[game.key] == nil && (games[game.key] == nil || (games[game.key]?.from != nil && game.from == nil)) {
                games[game.key] = game
            }
            for file in report.cloudFiles {
                if let known = files[file.id], known.here || (!file.here && (known.from == nil || file.from != nil)) { continue }
                files[file.id] = file
            }
        }
        func sorted(_ list: some Sequence<CloudGame>) -> [CloudGame] {
            list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        cloudGames = sorted(games.values)
        cloudHere = sorted(here.values)
        cloudFiles = files.values.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        olderDevices = Set(all.flatMap { $0.1.older }).sorted()
        // This device has a list in every folder: it shows once.
        var seen = Set<UUID>(), this = false
        devices = all.flatMap { $0.1.devices }.filter { device in
            if device.isThis { defer { this = true }; return !this }
            return seen.insert(device.id).inserted
        }
    }

    func stop() {
        scheduled?.cancel()
        retry = false
        again = false
        if work != nil { SyncLog.write("stopped by the player") }
        stopReason = nil
        work?.cancel()
    }

    // MARK: Carrying on in the background

    /// Once games start moving, asks iOS 26 to let this sync carry on if the player leaves the app; the system shows
    /// its progress (Lock Screen and Dynamic Island). Earlier iOS gets the usual short grace; pieces already sent are
    /// skipped next time either way.
    private func reportBackground() {
        guard #available(iOS 26.0, *) else { return }
        if let task = background as? BGContinuedProcessingTask {
            task.progress.totalUnitCount = 1000
            task.progress.completedUnitCount = Int64((fraction ?? 0) * 1000)
            task.updateTitle("Kestrel Lab sync".localized, subtitle: status)
            return
        }
        guard fraction != nil, !backgroundAsked else { return }
        backgroundAsked = true
        let identifier = "com.samgoldsteinm.kestrellab.sync." + UUID().uuidString
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success: false); return }
            MainActor.assumeIsolated {
                guard let self, self.isWorking else { task.setTaskCompleted(success: true); return }
                task.expirationHandler = { [weak self] in
                    Task { @MainActor in
                        self?.stopReason = "iOS ended the time it gave the sync in the background".localized
                        self?.work?.cancel()
                    }
                }
                self.background = task
                self.reportBackground()
            }
        }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: "Kestrel Lab sync".localized, subtitle: status)
        request.strategy = .fail
        do { try BGTaskScheduler.shared.submit(request) } catch { backgroundAsked = false }
    }

    private func finishBackground() {
        backgroundAsked = false
        guard #available(iOS 26.0, *), let task = background as? BGContinuedProcessingTask else { background = nil; return }
        task.progress.completedUnitCount = task.progress.totalUnitCount
        task.setTaskCompleted(success: !Task.isCancelled && problem == nil)
        background = nil
    }

    /// Choosing games starts with every game already on this device picked, so turning it on changes nothing until
    /// the player unpicks some.
    func setChooseGames(_ on: Bool) {
        if on && !chooseGames { chosenGames = Set(library?.games.map(\.id) ?? []) }
        chooseGames = on
        try? persist()
    }

    // MARK: Choosing what comes here

    /// Whether the player has asked for this one: it comes with the next sync, and stays asked for until it has arrived.
    func isAsked(_ offer: SyncOffer) -> Bool { offer.isFile ? chosenFiles.contains(offer.key) : chosenCloud.contains(offer.key) }

    /// Marks offers, or takes their marks (and an earlier request) back.
    func mark(_ offers: [SyncOffer], _ on: Bool) {
        if on {
            marks.formUnion(offers.filter { !$0.here && !isAsked($0) }.map(\.id))
            return
        }
        marks.subtract(offers.map(\.id))
        let files = Set(offers.filter(\.isFile).map(\.key))
        if !files.isSubset(of: declinedFiles) {
            declinedFiles.formUnion(files)
            try? persist()
        }
        let asked = offers.filter { isAsked($0) }
        guard !asked.isEmpty else { return }
        chosenFiles.subtract(asked.filter(\.isFile).map(\.key))
        chosenCloud.subtract(asked.filter { !$0.isFile }.map(\.key))
        try? persist()
    }

    /// Asks for everything marked, on every console's page, and syncs.
    func addMarked() {
        let marked = offers.filter { marks.contains($0.id) && !$0.here }
        marks = []
        guard !marked.isEmpty else { return }
        chosenFiles.formUnion(marked.filter(\.isFile).map(\.key))
        declinedFiles.subtract(marked.filter(\.isFile).map(\.key))
        chosenCloud.formUnion(marked.filter { !$0.isFile }.map(\.key))
        try? persist()
        // A sync already going was started without these: another follows it.
        if work == nil { syncNow(automatic: true) } else { again = true }
    }

    // MARK: Choosing what is sent

    func isSending(_ file: SyncLocalFile) -> Bool { sentFiles?.contains(file.id) ?? SyncExtraKind.bios.isOn }

    func setSending(_ games: [UUID], _ on: Bool) {
        if on { chosenGames.formUnion(games) } else { chosenGames.subtract(games); pushedGames.subtract(games) }
        sendingChanged = true
        try? persist()
    }

    /// `all`: every system file here, as the first change turns "all of them" into a list.
    func setSending(_ files: [SyncLocalFile], _ on: Bool, all: [SyncLocalFile]) {
        var sent = sentFiles ?? Set(all.filter { isSending($0) }.map(\.id))
        if on { sent.formUnion(files.map(\.id)) } else { sent.subtract(files.map(\.id)) }
        sentFiles = sent
        if !on { pushedFiles.subtract(files.map(\.id)) }
        sendingChanged = true
        try? persist()
    }

    /// Sends a game to every other device, which adds it by itself, or takes that back (what has arrived stays there).
    func push(_ game: UUID, _ on: Bool) {
        if on { pushedGames.insert(game); chosenGames.insert(game) } else { pushedGames.remove(game) }
        sendingChanged = true
        try? persist()
    }

    func push(_ file: SyncLocalFile, _ on: Bool, all: [SyncLocalFile]) {
        if on, !isSending(file) { setSending([file], true, all: all) }
        if on { pushedFiles.insert(file.id) } else { pushedFiles.remove(file.id) }
        sendingChanged = true
        try? persist()
    }

    /// Syncs once the player is back from choosing what is sent, if they changed anything.
    func applySending() {
        guard sendingChanged else { return }
        sendingChanged = false
        guard connections.contains(where: { !waiting.contains($0.id) }) else { return }
        if work == nil { syncNow(automatic: true) } else { again = true }
    }

    /// Uses one version of a save everywhere: with the connection it was open with, and with any other where the same
    /// version is one of those to choose from.
    func choose(_ conflict: SyncConflict, _ version: SaveRevision) {
        var choices: [UUID: SyncChoice] = [:]
        for (place, open) in openConflicts {
            guard let same = open.first(where: { $0.id == conflict.id }),
                  let match = same.versions.first(where: { $0.id == version.id }) ?? same.versions.first(where: { $0.files == version.files }) else { continue }
            choices[place] = SyncChoice(conflict: same, versionID: match.id)
        }
        syncNow(choices: choices, automatic: true)
    }

    /// One sync with every connection, and what came of it.
    private final class Run {
        var reached = 0
        var sent = 0, received = 0
        var sentBytes: Int64 = 0, receivedBytes: Int64 = 0
        var savesChanged = false
        var warnings: [String] = []
        /// What went wrong with those that couldn't be synced.
        var problems: [String] = []
        /// Those that weren't there at all. With several devices that is ordinary: one of them is switched off.
        var away: [String] = []
        var missing: (device: SyncDevice, place: UUID)?
    }

    /// `automatic`: without the connections whose first sync the player hasn't started.
    func syncNow(restoreRemoved: Bool = false, choices: [UUID: SyncChoice] = [:], automatic: Bool = false) {
        guard let library, work == nil, players.isEmpty else { return }
        let places = automatic ? connections.filter { !waiting.contains($0.id) } : connections
        guard !places.isEmpty else { return }
        scheduled?.cancel()
        if !automatic, !waiting.isEmpty { waiting = []; try? persist() }
        isWorking = true
        problem = nil
        stopReason = nil
        status = "Checking cloud library"
        SyncLog.write("sync start: \(places.map(\.service.rawValue).joined(separator: ", ")), \(library.games.count) games, \(UIDevice.current.systemVersion), build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")")
        loggedStep = ""
        // A long transfer keeps going: the screen stays on while syncing, and iOS gives a little time if the app is
        // put away. Pieces already sent are skipped next time, so an interrupted sync carries on where it stopped.
        let wasIdleDisabled = UIApplication.shared.isIdleTimerDisabled && !WifiShare.shared.keepsAwake
        UIApplication.shared.isIdleTimerDisabled = true
        var background = UIBackgroundTaskIdentifier.invalid
        background = UIApplication.shared.beginBackgroundTask(withName: "Cloud Sync") { [weak self] in
            self?.stopReason = "iOS ended the time it gave the sync in the background".localized
            self?.work?.cancel()
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
        work = Task {
            defer {
                UIApplication.shared.isIdleTimerDisabled = wasIdleDisabled || WifiShare.shared.keepsAwake
                if background != .invalid { UIApplication.shared.endBackgroundTask(background); background = .invalid }
                isWorking = false
                fraction = nil
                current = nil
                finishBackground()
                WifiProgress.shared.text = ""
                work = nil
                status = ""
                if again { again = false; retry = false; syncNow(automatic: true) } else if retry { retry = false; schedule() }
            }
            let run = Run()
            do {
                var done: [SyncConnection] = [], behind: [SyncConnection] = []
                for place in places {
                    let before = run.reached
                    // What just arrived from this one is news to those synced before it.
                    if try await visit(place, several: places.count > 1, restore: restoreRemoved, choice: choices[place.id], run: run) { behind = done }
                    if run.reached > before { done.append(place) }
                }
                for place in behind { _ = try await visit(place, several: true, restore: false, choice: nil, run: run) }
                // A save that changed during the sync is recorded by another one, straight away.
                followsChange = run.savesChanged && !followsChange
                if followsChange { again = true }
                if run.reached > 0 {
                    lastSync = Date()
                    lastResult = Self.describe((run.sent, run.sentBytes, run.received, run.receivedBytes))
                    SyncLog.write("sync done: " + (lastResult ?? "") + (run.warnings.isEmpty ? "" : "; warnings: " + run.warnings.joined(separator: "\n")))
                    try persist()
                }
                var lines: [String] = []
                for line in run.problems + run.warnings where !lines.contains(line) { lines.append(line) }
                if run.reached == 0, run.problems.isEmpty, !run.away.isEmpty {
                    lines = [String(format: "None of your devices could be reached: %@. Open Kestrel Lab on them, turn on Wi-Fi sync, and use the same Wi-Fi network.".localized,
                                    run.away.joined(separator: ", "))]
                }
                problem = lines.isEmpty ? nil : lines.joined(separator: "\n")
                if let lost = run.missing { (missing, missingPlace) = (lost.device, lost.place) }
            } catch {
                let step = status.localized
                if Task.isCancelled {
                    if let reason = stopReason {
                        problem = String(format: "Sync stopped before it finished, because %@. It carries on from where it stopped next time.".localized, reason)
                    }
                    SyncLog.write("sync stopped at \"\(step)\": \(stopReason ?? "by the player or to restart")")
                } else {
                    problem = error.localizedDescription
                    SyncLog.write("sync FAILED at \"\(step)\": \(SyncLog.describe(error))")
                }
            }
        }
    }

    /// One pass with one connection. True when it changed something on this device. Throws only when the sync is stopped:
    /// anything else that goes wrong with one device is noted, and the others still sync.
    private func visit(_ place: SyncConnection, several: Bool, restore: Bool, choice: SyncChoice?, run: Run) async throws -> Bool {
        guard let library, let connection = connections.first(where: { $0.id == place.id }) else { return false }
        let name = connection.folderName ?? connection.service.title
        current = place.id
        // Also after one that stops part of the way: what it did publish is news to the others.
        defer { if connection.hosted == true { Task { await WifiShare.shared.noteLists() } } }
        status = "Checking cloud library"
        if several { SyncLog.write("with \(name)") }
        // As they are now: an earlier device in this sync may have brought games.
        let games = library.games
        let skip = chooseGames ? Set(games.map(\.id)).subtracting(chosenGames) : []
        let files = chooseGames ? SyncFileChoice(send: SyncExtraKind.bios.isOn ? nil : (sentFiles ?? []), get: chosenFiles,
                                                  sentGames: pushedGames, sentFiles: pushedFiles,
                                                  getsAll: SyncExtraKind.bios.isOn, declined: declinedFiles) : nil
        var play: [UUID: SyncPlayCatalog] = [:]
        for (id, report) in reports where id != place.id { play.merge(report.play ?? [:]) { $0.joined(with: $1) } }
        do {
            let result = try await Self.synchronize(connection, store: library, games: games, skip: skip, allow: chooseGames ? chosenCloud : nil, files: files,
                                                    forget: forgetting[place.id] ?? [], forgot: { id in
                                                        self.forgetting[place.id]?.remove(id)
                                                        self.reports[place.id]?.devices.removeAll { $0.id == id }
                                                        self.merge()
                                                        try? self.persist()
                                                    },
                                                    root: library.gamesDirectory, device: SyncDeviceName.current, restore: restore, choice: choice,
                                                    play: play, several: connections.count > 1,
                                                    progress: { text, fraction in
                                                        if let text { self.status = text; WifiProgress.shared.text = text; self.note(text) }
                                                        self.fraction = fraction
                                                        self.reportBackground()
                                                    },
                                                    notice: { self.problem = $0 },
                                                    installed: { id in
                                                        // A game the player asked for syncs its saves from here on.
                                                        guard self.chooseGames else { return }
                                                        self.chosenGames.insert(id)
                                                        try? self.persist()
                                                    }) { self.status = $0; WifiProgress.shared.text = $0; self.note($0) }
            openConflicts[place.id] = result.conflicts
            reports[place.id] = result.report
            placeNotes[place.id] = nil
            if let host = result.host, let index = connections.firstIndex(where: { $0.id == place.id }) { connections[index].host = host }
            merge()
            dropPicks()
            run.reached += 1
            run.sent += result.counts.sent
            run.sentBytes += result.counts.sentBytes
            run.received += result.counts.received
            run.receivedBytes += result.counts.receivedBytes
            if result.savesChanged { run.savesChanged = true }
            if let warning = result.warning { run.warnings.append(warning) }
            try persist()
            return result.changedHere
        } catch {
            try Task.checkCancellation()
            let step = status.localized
            SyncLog.write("sync FAILED with \(name) at \"\(step)\": \(SyncLog.describe(error))")
            if several, error is SyncUnreachable {
                placeNotes[place.id] = "Not reachable at the last sync"
                run.away.append(name)
                return false
            }
            if connection.service == .wifi, let lost = error as? SyncListMissing, let id = lost.gone {
                run.missing = (SyncDevice(id: id, name: lost.device ?? "", games: 0, isThis: false), place.id)
            }
            let message = connection.service == .wifi ? (error as? SyncListMissing)?.overWiFi ?? error.localizedDescription
                : ICloudContainer.explain(error).localizedDescription
            let text = step.isEmpty ? message : String(format: "Sync stopped at “%@”: %@".localized, step, message)
            run.problems.append(several ? name + ": " + text : text)
            if several { placeNotes[place.id] = "Couldn't sync last time" }
            return false
        }
    }

    /// Takes out picks that have arrived, or that no device offers any more. While some of the offers haven't been seen, a
    /// pick that isn't listed may be among those.
    private func dropPicks() {
        let all = connections.map { reports[$0.id] }
        if all.contains(where: { $0?.offersLate ?? true }) {
            chosenFiles.subtract(cloudFiles.filter { $0.here }.map(\.id))
            chosenCloud.subtract(cloudHere.map(\.key))
        } else {
            chosenFiles.formIntersection(cloudFiles.filter { !$0.here }.map(\.id))
            marks.formIntersection(offers.filter { !$0.here }.map(\.id))
            // Picks of games no longer offered (a forgotten device's, or ones already downloaded) are dropped.
            chosenCloud.formIntersection(Set(cloudGames.map(\.key)))
        }
    }

    private nonisolated static func synchronize(_ connection: SyncConnection, store: LibraryStore, games: [Game],
                                                skip: Set<UUID>, allow: Set<String>?, files: SyncFileChoice?,
                                                forget: Set<UUID>, forgot: @MainActor (UUID) -> Void, root: URL, device: String,
                                                restore: Bool, choice: SyncChoice?, play: [UUID: SyncPlayCatalog], several: Bool,
                                                progress: @escaping @MainActor (String?, Double?) -> Void,
                                                notice: @escaping @MainActor (String) -> Void,
                                                installed: @MainActor (UUID) -> Void,
                                                status: @MainActor (String) -> Void) async throws
        -> (conflicts: [SyncConflict], warning: String?, report: SyncReport, savesChanged: Bool, changedHere: Bool, host: String?, counts: (sent: Int, sentBytes: Int64, received: Int, receivedBytes: Int64)) {
        try SaveStateStore.finishWritesForSync()
        WiiUSession.finishWritesForSync()
        try Task.checkCancellation()
        let storage = try await makeStorage(connection)
        let logged = LoggedSyncStorage(storage)
        // Before this device's own records are read for the sync: forgetting writes to them.
        for id in forget where id != connection.id {
            try Task.checkCancellation()
            try await removeLists(of: id, storage: logged, root: root, writer: connection.id)
            await forgot(id)
        }
        let disk = try SyncDisk(support: .applicationSupportDirectory, games: root, writer: connection.id)
        // Whatever this pass brings in, a game's Saves screen can name the device that made it. A pass that stops
        // partway has still recorded the saves it installed.
        // With several connections, one's journal doesn't know what another brought: that stays as it was noted.
        defer {
            let origins = SaveOrigins(journal: disk.journal, writer: connection.id)
            try? (several ? origins.adding(.load()) : origins).save()
        }
        let engine = SyncEngine(storage: logged, disk: disk, writer: connection.id, deviceName: device)
        engine.progress.report = progress
        engine.files = files
        engine.notice = notice
        engine.playElsewhere = play
        let conflicts = try await engine.run(store: store, games: games, skip: skip, allowDownload: allow,
                                             restoreRemoved: restore, choice: choice, installed: installed, status: status)
        let warning = ([(storage as? ICloudSyncStorage)?.warning].compactMap { $0 } + engine.warnings).joined(separator: "\n")
        let report = SyncReport(lastSync: Date(), cloudGames: engine.cloudOnly, cloudHere: engine.cloudHere, cloudFiles: engine.cloudFiles,
                                devices: engine.devices, older: engine.olderDevices, offersLate: engine.offersLate, play: engine.playOfOthers)
        return (conflicts, warning.isEmpty ? nil : warning, report, engine.savesChanged, engine.changedHere, (storage as? WifiSyncStorage)?.host, logged.summary)
    }

    private nonisolated static func makeStorage(_ connection: SyncConnection) async throws -> SyncStorage {
        let storage: SyncStorage
        if connection.hosted == true {
            storage = try SharedSyncStorage(.shared)
        } else if connection.service == .folder {
            guard let bookmark = connection.bookmark else { throw SyncProblem("Reconnect your sync folder in Settings.") }
            storage = try FolderSyncStorage(bookmark: bookmark)
        } else if connection.service == .icloud {
            // Looked up off the main thread: the first call can wait for iCloud to set the container up. The same
            // container and Documents/Kestrel Lab Sync folder as the first iCloud Sync builds, so nothing moves.
            guard ICloudContainer.signedIn else { throw SyncProblem(ICloudContainer.unavailableMessage) }
            guard let documents = ICloudContainer.documents() else { throw SyncProblem(ICloudContainer.notSetUpMessage) }
            storage = ICloudSyncStorage(documents: documents)
        } else if connection.service == .wifi {
            storage = try await WifiSyncStorage(connection)
        } else { storage = AccountSyncStorage(connection) }
        return storage
    }

    /// Forget a device: its sync lists leave the folder, so its games no longer show under From your other devices
    /// and its saves no longer count. Its game files stay (another device may share them), as do this device's
    /// games and saves. For a device that's gone, or this phone's own list from before it was paired again.
    /// The request is kept until a sync has done it, so it isn't lost when the PC or the cloud can't be reached now.
    func forget(_ device: SyncDevice) {
        guard !device.isThis else { return }
        var places = connections.map(\.id).filter { reports[$0]?.devices.contains { $0.id == device.id } ?? false }
        if device.id == missing?.id, let missingPlace, !places.contains(missingPlace) { places.append(missingPlace) }
        guard !places.isEmpty else { return }
        for place in places { forgetting[place, default: []].insert(device.id) }
        try? persist()
        if work == nil { syncNow(automatic: true) } else { again = true }
    }

    func isForgetting(_ device: SyncDevice) -> Bool { forgetting.values.contains { $0.contains(device.id) } }

    /// Takes a forgotten device's lists out of the folder.
    private nonisolated static func removeLists(of id: UUID, storage: SyncStorage, root: URL, writer: UUID) async throws {
        let all = try await storage.list()
        let lists = all.filter { SyncLayout.parseCatalog($0.name)?.id == id }
        // Noted before anything is removed, so a sync that finds the list gone knows why.
        try await noteForgotten(id, lists: lists, storage: storage, root: root, writer: writer)
        for object in lists { try await storage.remove(object) }
        // The small files beside them last: a catalog still there would be waiting for them.
        for object in all where SyncLayout.parseSide(object.name)?.id == id { try await storage.remove(object) }
        SyncLog.write("forgot device \(id.uuidString): \(lists.count) lists removed")
    }

    /// Remembers that a device's list is leaving on purpose, and how far it had got (SyncCatalog.forgotten).
    private nonisolated static func noteForgotten(_ id: UUID, lists: [CloudObject], storage: SyncStorage, root: URL, writer: UUID) async throws {
        let disk = try SyncDisk(support: .applicationSupportDirectory, games: root, writer: writer)
        var last = disk.journal.generations[id] ?? 0
        var forgotten = disk.journal.forgotten ?? [:]
        for object in lists where SyncLayout.parseCatalog(object.name)?.kind == .main {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("texel-forget-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: file) }
            // A list that can't be read can still be forgotten.
            guard (try? await storage.download(object, to: file)) != nil, let data = try? Data(contentsOf: file),
                  let catalog = try? JSONDecoder().decode(SyncCatalog.self, from: data), catalog.writer == id else { continue }
            last = max(last, catalog.generation)
            // The devices it had forgotten itself: a third device that hasn't synced since would wait for their lists again.
            for (other, generation) in catalog.forgotten ?? [:] where other != writer.uuidString {
                forgotten[other] = max(forgotten[other] ?? 0, generation)
            }
        }
        forgotten[id.uuidString] = max(forgotten[id.uuidString] ?? 0, last)
        disk.journal.forgotten = forgotten
        try disk.saveJournal()
    }

    private static func describe(_ counts: (sent: Int, sentBytes: Int64, received: Int, receivedBytes: Int64)) -> String {
        if counts.sent == 0 && counts.received == 0 { return "Everything was already up to date.".localized }
        let bytes = ByteCountFormatter()
        var parts: [String] = []
        if counts.sent > 0 { parts.append(String(format: "Sent %d files (%@)".localized, counts.sent, bytes.string(fromByteCount: counts.sentBytes))) }
        if counts.received > 0 { parts.append(String(format: "received %d files (%@)".localized, counts.received, bytes.string(fromByteCount: counts.receivedBytes))) }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst() + "."
    }
}

/// What a sync found with one connection, kept so the lists still show it while that device is away.
struct SyncReport: Codable {
    var lastSync: Date?
    var cloudGames: [CloudGame] = []
    var cloudHere: [CloudGame] = []
    var cloudFiles: [CloudFile] = []
    var devices: [SyncDevice] = []
    var older: [String] = []
    var offersLate = false
    /// The other devices' play history there.
    var play: [UUID: SyncPlayCatalog]?
}
