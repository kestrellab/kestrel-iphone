import Foundation
import Observation
import UIKit

/// RetroAchievements, softcore only. Kestrel Lab isn't an approved hardcore emulator, so achievements unlock in
/// softcore and save states, rewind and cheats keep working. rcheevos (Tools/rcheevos) does the checks; the C bridge
/// (Tools/kestrel-ra) owns its rc_client. Only a sign-in token is kept, in the Keychain; never the password.
@Observable
final class RetroAchievements {
    static let shared = RetroAchievements()

    struct Account: Equatable {
        var user: String
        var displayName: String
        var softcorePoints: Int
    }

    struct Unlock: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var detail: String
        var badgeURL: URL?
        var points: Int
    }

    struct Achievement: Codable, Identifiable, Hashable {
        var id: Int
        var title: String
        var description: String
        var points: Int
        var unlocked: Bool
        var unlockedAt: Date?
        var badgeURL: URL?
        var lockedBadgeURL: URL?
        /// "3/10" or "30%" for an achievement that counts toward a target.
        var progress: String?
        var progressPercent: Double?
    }

    struct Leaderboard: Codable, Identifiable, Hashable {
        var id: Int
        var title: String
        var description: String
        var lowerIsBetter: Bool
    }

    struct LeaderboardEntry: Identifiable, Hashable {
        var id: String { user }
        var rank: Int
        var user: String
        var score: String
        var submitted: Date?
        var isYou: Bool
    }

    /// What the game page shows: the achievement list from the last time this game was played.
    struct GameRecord: Codable {
        var raGameID: Int
        var raTitle: String
        var achievements: [Achievement]
        var leaderboards: [Leaderboard]?
        var updated: Date
    }

    /// The counter shown while the player gets closer to an achievement ("3/10"); rcheevos hides it after 2 seconds.
    struct Progress: Equatable {
        var achievementID: Int
        var title: String
        var text: String
        var badgeURL: URL?
    }

    /// An achievement that unlocks if the player keeps it up (a no-damage run, for example): its badge shows meanwhile.
    struct Challenge: Identifiable, Equatable {
        var id: Int
        var badgeURL: URL?
    }

    private(set) var account: Account?
    /// Read on the core's thread when it offers its memory map; only taken while signed in.
    nonisolated(unsafe) static var signedIn = false
    @ObservationIgnored private var currentGame: UUID?
    private(set) var signingIn = false
    /// Shown in the player while it is set; cleared by the banner.
    var banner: Unlock?
    private(set) var progress: Progress?
    private(set) var challenges: [Challenge] = []

    /// Consoles rcheevos can check with the cores Kestrel Lab uses.
    static func consoleID(for system: GameSystem) -> UInt32? {
        switch system {
        case .genesis: 1
        case .n64: 2
        case .snes: 3
        case .gb: 4
        case .gba: 5
        case .gbc: 6
        case .nes: 7
        case .masterSystem: 11
        case .gameGear: 15
        case .sg1000: 33
        case .ps1: 12
        case .nds: 18
        case .saturn: 39
        case .segaCD: 9
        // HuCards. PC Engine CD discs are their own console (76): `consoleID(for:file:)` picks it from the file.
        case .pcEngine: 8
        case .lynx: 13
        case .virtualBoy: 28
        case .ngp: 14
        case .atari2600: 25
        // Cartridges only (.j64, .jag): the whole file's MD5, as rcheevos hashes the Jaguar.
        case .jaguar: 17
        case .wonderSwan: 53
        case .dreamcast: 40
        case .psp: 41
        case .neoGeoCD: 56
        // RetroAchievements keeps Neo Geo cartridges with the arcade games. rcheevos hashes a .neo by its ROM data
        // (the 4 KB header left out); `gameLoaded` falls back to the MAME set name (mslug.neo -> "mslug") when that
        // isn't known. Geolith gives the 68000's 64 KB of RAM.
        case .neoGeo: 27
        // MAME arcade sets: the hash is the set name (the zip's name without .zip). RetroAchievements' arcade sets are
        // written against FinalBurn Neo; MAME offers its main RAM block, which matches for many boards, not all.
        case .arcade: 27
        // The second batch. ProSystem, Gearcoleco, Beetle PC-FX and PokeMini give rcheevos the console's RAM. FreeIntv
        // gives its memory as 32-bit words, which is the layout rcheevos's Intellivision map is written for (it was
        // made with FreeIntv). Not the 5200: a5200 gives no memory, and this rcheevos has no 5200 hash or memory map.
        case .atari7800: 51
        case .colecoVision: 44
        case .pcfx: 49
        case .pokemonMini: 24
        case .intellivision: 45
        // Dolphin gives MEM1 (and the Wii's MEM2) through its memory map. Discs are hashed from raw images only
        // (.iso/.gcm); RVZ, GCZ, CISO and WBFS aren't read by rcheevos.
        case .gamecube: 16
        case .wii: 19
        // Play! gives the EE's 32 MB of RAM. ARMSX2 gives none, so `gameLoaded` leaves games on it out.
        case .ps2: 21
        // Home computers: MSX (blueMSX) and DOS (DOSBox Pure). RetroAchievements has no Commodore 64 or Amiga sets.
        case .msx: 29
        case .dos: 26
        // The second set: the computers this rcheevos can hash (Amstrad CPC, Apple II, ZX Spectrum), on cores that give it the
        // machine's RAM (Caprice32, AppleWin, Fuse).
        case .amstradCPC: 37
        case .appleII: 38
        case .zxSpectrum: 59
        default: nil
        }
    }

    static let supportedSystems: [GameSystem] = [.atari2600, .intellivision, .colecoVision, .nes, .sg1000, .masterSystem, .atari7800, .snes, .pcEngine, .gb, .lynx, .jaguar, .gameGear, .virtualBoy, .gbc, .ngp, .wonderSwan, .gba, .genesis, .segaCD, .saturn, .pcfx, .n64, .ps1, .nds, .psp, .dreamcast, .neoGeoCD, .pokemonMini,
                                                  .ps2, .gamecube, .wii, .arcade, .neoGeo, .msx, .dos,
                                                  .amstradCPC, .appleII, .zxSpectrum]

    /// The console rcheevos hashes this file as: PC Engine CD discs (.cue, .chd, .m3u) are a console of their own.
    static func consoleID(for system: GameSystem, file: URL) -> UInt32? {
        let ext = file.pathExtension.lowercased()
        if system == .pcEngine, ["cue", "chd", "ccd", "toc", "m3u"].contains(ext) { return 76 }
        return consoleID(for: system)
    }

    /// Cores that give rcheevos no memory to read: achievements could never unlock there.
    private static let coresWithoutMemory: Set<LibretroCore.Kind> = [.armsx2]

    private init() {
        kra_init(Self.send, Self.event)
        if let saved = Self.savedLogin() {
            signingIn = true
            Self.call { done, context in kra_login_token(saved.user, saved.token, done, context) } completion: { [weak self] result, message in
                guard let self else { return }
                self.signingIn = false
                if result == 0 { self.refreshAccount() }
                else if result == -34 /* RC_INVALID_CREDENTIALS */ || result == -35 /* RC_EXPIRED_TOKEN */ { Self.forgetLogin() }
                else { NSLog("kestrel-ra sign-in with saved token failed: %@", message ?? "") }
            }
        }
    }

    /// Sets up rcheevos at launch, so a saved sign-in is ready before the first game.
    static func start() { _ = shared }

    // MARK: Account

    func signIn(user: String, password: String) async -> String? {
        signingIn = true
        defer { signingIn = false }
        let (result, message) = await withCheckedContinuation { continuation in
            Self.call { done, context in kra_login_password(user, password, done, context) } completion: { continuation.resume(returning: ($0, $1)) }
        }
        guard result == 0 else { return message ?? "Sign-in failed. Check your user name and password." }
        refreshAccount()
        var name = [CChar](repeating: 0, count: 256), display = [CChar](repeating: 0, count: 256), token = [CChar](repeating: 0, count: 256)
        if kra_user(&name, name.count, &display, display.count, &token, token.count, nil) != 0 {
            Self.saveLogin(user: String(cString: name), token: String(cString: token))
        }
        return nil
    }

    func signOut() {
        kra_logout()
        Self.forgetLogin()
        account = nil
        Self.signedIn = false
    }

    private func refreshAccount() {
        var name = [CChar](repeating: 0, count: 256), display = [CChar](repeating: 0, count: 256), token = [CChar](repeating: 0, count: 256)
        var points: UInt32 = 0
        guard kra_user(&name, name.count, &display, display.count, &token, token.count, &points) != 0 else {
            account = nil
            Self.signedIn = false
            return
        }
        Self.signedIn = true
        let user = String(cString: name)
        let shown = String(cString: display)
        account = Account(user: user, displayName: shown.isEmpty ? user : shown, softcorePoints: Int(points))
    }

    // MARK: Playing

    /// Called on the main thread once the core has loaded a game. Returns whether achievements run for it, so the
    /// emulation loop only does the extra work when they do.
    func gameLoaded(_ game: Game, path: URL, core: LibretroCore) -> Bool {
        guard account != nil, let console = Self.consoleID(for: game.system, file: path),
              !Self.coresWithoutMemory.contains(core.kind) else { return false }
        let id = game.id
        currentGame = id
        var files = [path]
        // A Neo Geo .neo is hashed by its ROM data first; if RetroAchievements doesn't know that, by its file name as
        // an arcade set (rcheevos hashes only the name of a .zip, it doesn't open it).
        if console == 27, path.pathExtension.lowercased() == "neo" {
            files.append(path.deletingPathExtension().appendingPathExtension("zip"))
        }
        identify(id, console: console, files: files[...], core: core, first: true)
        return true
    }

    private func identify(_ id: UUID, console: UInt32, files: ArraySlice<URL>, core: LibretroCore, first: Bool) {
        guard let path = files.first else { return }
        path.path.withCString { file in
            Self.call { done, context in
                if first { kra_load_game(console, file, core.getMemoryData, core.getMemorySize, done, context) }
                else { kra_identify_again(console, file, done, context) }
            } completion: { [weak self] result, message in
                guard let self else { return }
                if result == 0 { self.gameReady(id) }
                else if files.count > 1, self.currentGame == id,
                        result == -29 /* RC_NO_GAME_LOADED */ || result == -39 /* RC_NOT_FOUND */ || result == -25 /* RC_INVALID_STATE: no hash */ {
                    self.identify(id, console: console, files: files.dropFirst(), core: core, first: false)
                }
                else if result != -29 /* RC_NO_GAME_LOADED: not in the RetroAchievements database */ && result != -39 /* RC_NOT_FOUND */ {
                    NSLog("kestrel-ra game load failed: %d %@", result, message ?? "")
                }
            }
        }
    }

    /// Called with the core still loaded (under the session's core lock).
    func gameStopped() {
        // Keep the progress counters of this session for the game page.
        let record = Self.currentRecord()
        kra_unload_game()
        DispatchQueue.main.async {
            if let game = self.currentGame, let record { Self.saveRecord(record, for: game) }
            self.currentGame = nil
            self.progress = nil
            self.challenges = []
        }
    }

    private func gameReady(_ game: UUID) {
        guard let record = Self.currentRecord() else { return }
        Self.saveRecord(record, for: game)
        let unlocked = record.achievements.filter(\.unlocked).count
        banner = Unlock(title: record.raTitle,
                        detail: String(format: "%lld of %lld achievements unlocked".localized, unlocked, record.achievements.count),
                        badgeURL: nil, points: 0)
    }

    private static func currentRecord() -> GameRecord? {
        var id: UInt32 = 0
        var title = [CChar](repeating: 0, count: 512)
        guard kra_game(&id, &title, title.count) != 0 else { return nil }
        let count = Int(kra_achievements(nil, 0))
        var items = [kra_achievement](repeating: kra_achievement(), count: count)
        let filled = min(count, Int(kra_achievements(&items, Int32(count))))
        let achievements = items.prefix(filled).map { item -> Achievement in
            var item = item
            return Achievement(id: Int(item.id), title: text(&item.title), description: text(&item.description),
                               points: Int(item.points), unlocked: item.unlocked != 0,
                               unlockedAt: item.unlock_time > 0 ? Date(timeIntervalSince1970: TimeInterval(item.unlock_time)) : nil,
                               badgeURL: URL(string: text(&item.badge_url)), lockedBadgeURL: URL(string: text(&item.locked_badge_url)),
                               progress: item.progress.0 == 0 ? nil : text(&item.progress),
                               progressPercent: item.progress.0 == 0 ? nil : Double(item.progress_percent))
        }
        let boardCount = Int(kra_leaderboards(nil, 0))
        var boards = [kra_leaderboard](repeating: kra_leaderboard(), count: boardCount)
        let boardsFilled = min(boardCount, Int(kra_leaderboards(&boards, Int32(boardCount))))
        let leaderboards = boards.prefix(boardsFilled).map { item -> Leaderboard in
            var item = item
            return Leaderboard(id: Int(item.id), title: text(&item.title), description: text(&item.description),
                               lowerIsBetter: item.lower_is_better != 0)
        }
        return GameRecord(raGameID: Int(id), raTitle: String(cString: title), achievements: achievements,
                          leaderboards: leaderboards, updated: Date())
    }

    // MARK: Leaderboards

    /// The top `count` entries of a leaderboard, or the entries around the signed-in user. Works without a game running.
    static func fetchLeaderboard(_ id: Int, aroundYou: Bool, count: Int = 50) async
        -> (entries: [LeaderboardEntry], total: Int, problem: String?) {
        await withCheckedContinuation { continuation in
            let box = Unmanaged.passRetained(EntriesCompletion { entries, total, result, message in
                continuation.resume(returning: (entries, total, result == 0 ? nil : (message ?? "Couldn't load this leaderboard.".localized)))
            }).toOpaque()
            kra_fetch_leaderboard(UInt32(id), aroundYou ? 1 : 0, UInt32(count), { result, message, entries, count, total, context in
                guard let context else { return }
                let completion = Unmanaged<EntriesCompletion>.fromOpaque(context).takeRetainedValue()
                var list: [LeaderboardEntry] = []
                if let entries {
                    for index in 0..<Int(count) {
                        var entry = entries[index]
                        list.append(LeaderboardEntry(rank: Int(entry.rank), user: RetroAchievements.text(&entry.user),
                                                     score: RetroAchievements.text(&entry.score),
                                                     submitted: entry.submitted > 0 ? Date(timeIntervalSince1970: TimeInterval(entry.submitted)) : nil,
                                                     isYou: entry.is_user != 0))
                    }
                }
                let text = message.map { String(cString: $0) }
                completion.run(list, Int(total), result, text)
            }, box)
        }
    }

    private final class EntriesCompletion {
        let run: ([LeaderboardEntry], Int, Int32, String?) -> Void
        init(_ run: @escaping ([LeaderboardEntry], Int, Int32, String?) -> Void) { self.run = run }
    }

    private static func text<T>(_ tuple: inout T) -> String {
        withUnsafeBytes(of: &tuple) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }

    // MARK: Saved achievement lists

    private static var recordsFolder: URL {
        URL.applicationSupportDirectory.appendingPathComponent("RetroAchievements", isDirectory: true)
    }

    static func record(for game: UUID) -> GameRecord? {
        guard let data = try? Data(contentsOf: recordsFolder.appendingPathComponent(game.uuidString + ".json")) else { return nil }
        return try? JSONDecoder().decode(GameRecord.self, from: data)
    }

    private static func saveRecord(_ record: GameRecord, for game: UUID) {
        try? FileManager.default.createDirectory(at: recordsFolder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: recordsFolder.appendingPathComponent(game.uuidString + ".json"), options: .atomic)
        }
    }

    // MARK: Events from the emulation thread

    private static let event: kra_event_fn = { kind, achievementID, title, detail, badge, points in
        let title = title.map { String(cString: $0) } ?? ""
        let detail = detail.map { String(cString: $0) } ?? ""
        let badge = badge.map { String(cString: $0) } ?? ""
        DispatchQueue.main.async {
            let shared = RetroAchievements.shared
            switch kind {
            case 1: // RC_CLIENT_EVENT_ACHIEVEMENT_TRIGGERED
                shared.banner = Unlock(title: title, detail: detail, badgeURL: URL(string: badge), points: Int(points))
                shared.challenges.removeAll { $0.id == Int(achievementID) }
                if shared.progress?.achievementID == Int(achievementID) { shared.progress = nil }
                shared.markUnlocked(Int(achievementID))
            case 5: // RC_CLIENT_EVENT_ACHIEVEMENT_CHALLENGE_INDICATOR_SHOW
                if !shared.challenges.contains(where: { $0.id == Int(achievementID) }) {
                    shared.challenges.append(Challenge(id: Int(achievementID), badgeURL: URL(string: badge)))
                }
            case 6: // RC_CLIENT_EVENT_ACHIEVEMENT_CHALLENGE_INDICATOR_HIDE
                shared.challenges.removeAll { $0.id == Int(achievementID) }
            case 7, 9: // RC_CLIENT_EVENT_ACHIEVEMENT_PROGRESS_INDICATOR_SHOW / _UPDATE
                shared.progress = Progress(achievementID: Int(achievementID), title: title, text: detail, badgeURL: URL(string: badge))
            case 8: // RC_CLIENT_EVENT_ACHIEVEMENT_PROGRESS_INDICATOR_HIDE
                shared.progress = nil
            case 15: // RC_CLIENT_EVENT_GAME_COMPLETED
                shared.banner = Unlock(title: "All achievements unlocked".localized, detail: title, badgeURL: URL(string: badge), points: 0)
            case 17: // RC_CLIENT_EVENT_DISCONNECTED
                shared.banner = Unlock(title: "RetroAchievements is offline".localized,
                                       detail: "Unlocks will be sent when the connection is back.".localized, badgeURL: nil, points: 0)
            default:
                if kind == 16 { NSLog("kestrel-ra server error %@: %@", title, detail) }
            }
        }
    }

    /// Keeps the game page's list current after an unlock.
    private func markUnlocked(_ id: Int) {
        guard let game = currentGame, var record = Self.record(for: game),
              let index = record.achievements.firstIndex(where: { $0.id == id }) else { return }
        record.achievements[index].unlocked = true
        record.achievements[index].unlockedAt = Date()
        Self.saveRecord(record, for: game)
        refreshAccount()
    }

    // MARK: Networking

    private static let userAgent: String = {
        var clause = [CChar](repeating: 0, count: 64)
        kra_user_agent_clause(&clause, clause.count)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "KestrelLab/\(version) (iOS \(UIDevice.current.systemVersion)) \(String(cString: clause))"
    }()

    private static let send: kra_http_fn = { url, post, contentType, request in
        guard let url, let target = URL(string: String(cString: url)) else {
            kra_http_done(request, nil, 0, -2)
            return
        }
        var urlRequest = URLRequest(url: target, timeoutInterval: 30)
        urlRequest.setValue(RetroAchievements.userAgent, forHTTPHeaderField: "User-Agent")
        if let post {
            urlRequest.httpMethod = "POST"
            urlRequest.httpBody = Data(String(cString: post).utf8)
            urlRequest.setValue(contentType.map { String(cString: $0) } ?? "application/x-www-form-urlencoded",
                                forHTTPHeaderField: "Content-Type")
        }
        let pending = request
        URLSession.shared.dataTask(with: urlRequest) { data, response, _ in
            // -2 (RC_API_SERVER_RESPONSE_RETRYABLE_CLIENT_ERROR) tells rc_client the request never reached the server, so it
            // sends it again (an unlock earned offline); -1 counts as final, and the unlock was lost.
            let status = (response as? HTTPURLResponse)?.statusCode ?? -2
            let body = data ?? Data()
            body.withUnsafeBytes { bytes in
                kra_http_done(pending, bytes.bindMemory(to: CChar.self).baseAddress, bytes.count, Int32(data == nil ? -2 : status))
            }
        }.resume()
    }

    /// Runs a rc_client call that finishes with a kra_result_fn, delivering the result on the main thread.
    private static func call(_ start: (kra_result_fn, UnsafeMutableRawPointer) -> Void,
                             completion: @escaping (Int32, String?) -> Void) {
        let box = Unmanaged.passRetained(Completion(completion)).toOpaque()
        start({ result, message, context in
            guard let context else { return }
            let completion = Unmanaged<Completion>.fromOpaque(context).takeRetainedValue()
            let text = message.map { String(cString: $0) }
            DispatchQueue.main.async { completion.run(result, text) }
        }, box)
    }

    private final class Completion {
        let run: (Int32, String?) -> Void
        init(_ run: @escaping (Int32, String?) -> Void) { self.run = run }
    }

    // MARK: Keychain

    private static let keychainQuery: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                                      kSecAttrService as String: "com.samgoldsteinm.kestrellab.retroachievements"]

    private static func savedLogin() -> (user: String, token: String)? {
        var query = keychainQuery
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let item = result as? [String: Any],
              let user = item[kSecAttrAccount as String] as? String, let data = item[kSecValueData as String] as? Data,
              let token = String(data: data, encoding: .utf8) else { return nil }
        return (user, token)
    }

    private static func saveLogin(user: String, token: String) {
        forgetLogin()
        var values = keychainQuery
        values[kSecAttrAccount as String] = user
        values[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        values[kSecValueData as String] = Data(token.utf8)
        SecItemAdd(values as CFDictionary, nil)
    }

    private static func forgetLogin() { SecItemDelete(keychainQuery as CFDictionary) }
}
