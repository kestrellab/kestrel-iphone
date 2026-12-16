import CryptoKit
import Foundation
import Security

/// Game manuals from ScreenScraper.fr (the source ES-DE, Batocera and Skyscraper use), found by console plus the game
/// file's name, size and MD5. Its API needs two logins:
/// - the app's developer login (devid and devpassword), which ScreenScraper gives to a program's developer on request.
///   It is read from Secrets.plist (ScreenScraperDevID / ScreenScraperDevPassword, from the build's secrets) or, for a
///   personal build, typed in Settings › Manuals. Kestrel Lab ships none.
/// - optionally the player's own free ScreenScraper account, typed in Settings › Manuals, for their own (larger)
///   allowance. Without one, searches run on the developer login's allowance, so every player gets manuals.
/// Until the developer login is there, online search is off and nothing is sent anywhere. Only the player's choice of manual is kept;
/// no manual is bundled with the app.
enum ScreenScraper {
    /// The name ScreenScraper knows this program by (its `softname`).
    static let softwareName = "KestrelLab"

    struct Login: Codable, Equatable {
        var user: String
        var password: String
        var isComplete: Bool {
            !user.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
        }
    }

    // MARK: Logins

    /// The developer login built into this copy of the app, when the build had one.
    static let bundledDeveloper: Login? = {
        guard let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
              let values = NSDictionary(contentsOf: url) as? [String: Any],
              let id = values["ScreenScraperDevID"] as? String, !id.isEmpty,
              let password = values["ScreenScraperDevPassword"] as? String, !password.isEmpty else { return nil }
        return Login(user: id, password: password)
    }()

    static var developer: Login? {
        if let bundledDeveloper { return bundledDeveloper }
        return Keychain.read("developer").flatMap { $0.isComplete ? $0 : nil }
    }

    static var account: Login? {
        Keychain.read("account").flatMap { $0.isComplete ? $0 : nil }
    }

    static func saveDeveloper(_ login: Login?) { Keychain.write(login, as: "developer") }
    static func saveAccount(_ login: Login?) { Keychain.write(login, as: "account") }

    /// The developer login is there, so online search can run (the player's account is optional).
    static var isReady: Bool { developer != nil }

    // MARK: Consoles

    /// ScreenScraper's console number (`systemeid`). Nil for a console it has no list for, or one not mapped yet.
    static func systemID(for system: GameSystem, fileName: String) -> Int? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch system {
        case .genesis: return 1
        case .sega32x: return 19
        case .masterSystem: return 2
        case .nes: return 3
        case .snes: return 4
        case .gb: return 9
        case .gbc: return 10
        case .virtualBoy: return 11
        case .gba: return 12
        case .gamecube: return 13
        case .n64: return 14
        case .nds: return 15
        case .wii: return 16
        case .n3ds: return 17
        case .wiiu: return 18
        case .segaCD: return 20
        case .gameGear: return 21
        case .saturn: return 22
        case .dreamcast: return 23
        // Black-and-white Neo Geo Pocket games (.ngp) have their own list; colour ones (.ngc) another.
        case .ngp: return ext == "ngp" ? 25 : 82
        case .atari2600: return 26
        case .jaguar: return 27
        case .lynx: return 28
        case .pcEngine: return 31
        case .atari5200: return 40
        case .atari7800: return 41
        case .atariST: return 42
        case .atari8bit: return 43
        case .wonderSwan: return ext == "ws" ? 45 : 46
        case .colecoVision: return 48
        case .gameAndWatch: return 52
        case .atomiswave: return 53
        case .naomi: return 56
        case .ps1: return 57
        case .ps2: return 58
        case .psp: return 61
        case .vita: return 62
        case .amiga: return 64
        case .amstradCPC: return 65
        case .c64: return 66
        case .superCassetteVision: return 67
        case .neoGeoCD: return 70
        case .pcfx: return 72
        case .vic20: return 73
        case .arcade: return 75
        case .zxSpectrum: return 76
        case .zx81: return 77
        case .channelF: return 80
        case .appleII: return 86
        case .megaDuck: return 90
        case .plus4: return 99
        case .vectrex: return 102
        case .odyssey2: return 104
        case .sg1000: return 109
        case .msx: return 113
        case .intellivision: return 115
        case .scummvm: return 123
        case .cd32: return 130
        case .cdi: return 133
        case .dos: return 135
        case .neoGeo: return 142
        case .mac: return 146
        case .supervision: return 207
        case .pc98: return 208
        case .pokemonMini: return 211
        case .x1: return 220
        case .tic80: return 222
        case .nintendoSwitch: return 225
        case .pico8: return 234
        case .creatiVision: return 241
        case .arduboy: return 263
        case .vircon32: return 272
        default: return nil
        }
    }

    // MARK: Search

    enum Failure: Error {
        case notSetUp, unsupportedConsole, notFound, noManual, login(String), busy(String), unreachable

        var message: String {
            switch self {
            case .notSetUp: "Set up online search in Settings › Manuals first.".localized
            case .unsupportedConsole: "ScreenScraper has no list for this console.".localized
            case .notFound: "ScreenScraper doesn't know this game file.".localized
            case .noManual: "ScreenScraper has no manual for this game yet.".localized
            case .login(let detail): String(format: "ScreenScraper refused the login: %@".localized, detail)
            case .busy(let detail): String(format: "ScreenScraper is busy: %@".localized, detail)
            case .unreachable: "Couldn't reach ScreenScraper. Check the connection and try again.".localized
            }
        }
    }

    /// Files up to this size are hashed (MD5) so ScreenScraper can recognise the exact dump; larger ones (disc images)
    /// are looked up by name and size only, so finding a manual never reads gigabytes.
    private static let hashLimit: Int64 = 96 * 1024 * 1024

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 120
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    /// The player's ScreenScraper allowance, as its answers report it (`ssuser`). Nil fields weren't in the answer.
    struct Limits: Equatable {
        /// Requests the account may have running at once.
        var maxThreads: Int?
        var maxRequestsPerMinute: Int?
        var requestsToday: Int?
        var maxRequestsPerDay: Int?
        /// Requests today that found nothing ("KO"), and how many of those the account may make in a day.
        var failuresToday: Int?
        var maxFailuresPerDay: Int?

        init?(_ user: [String: Any]?) {
            guard let user else { return nil }
            maxThreads = Self.number(user["maxthreads"])
            maxRequestsPerMinute = Self.number(user["maxrequestspermin"])
            requestsToday = Self.number(user["requeststoday"])
            maxRequestsPerDay = Self.number(user["maxrequestsperday"])
            failuresToday = Self.number(user["requestskotoday"])
            maxFailuresPerDay = Self.number(user["maxrequestskoperday"])
        }

        /// ScreenScraper writes its numbers as strings.
        private static func number(_ value: Any?) -> Int? {
            if let value = value as? Int { return value }
            if let value = value as? NSNumber { return value.intValue }
            if let value = value as? String { return Int(value.trimmingCharacters(in: .whitespaces)) }
            return nil
        }
    }

    /// One manual ScreenScraper lists for a game.
    struct ManualMedia {
        let url: URL
        let region: String
        /// The file's size in bytes, when ScreenScraper gives it.
        let size: Int64?
    }

    /// What one game search answered: the game's manuals, best region first, and the account's allowance.
    struct Lookup {
        let result: Result<[ManualMedia], Failure>
        let limits: Limits?
    }

    /// Finds the manual for one game file and downloads it. Returns PDF data.
    static func manual(for system: GameSystem, file: URL) async -> Result<Data, Failure> {
        let lookup = await lookup(for: system, file: file)
        switch lookup.result {
        case .failure(let failure):
            return .failure(failure)
        case .success(let manuals):
            var last = Failure.noManual
            for media in manuals {
                switch await download(media) {
                case .success(let data): return .success(data)
                case .failure(let failure):
                    last = failure
                    if case .busy = failure { return .failure(failure) }
                }
            }
            if case .unreachable = last { return .failure(.unreachable) }
            return .failure(.noManual)
        }
    }

    /// One search (`jeuInfos`) for a game file: its manuals, best region first, without downloading any.
    static func lookup(for system: GameSystem, file: URL) async -> Lookup {
        guard let developer else { return Lookup(result: .failure(.notSetUp), limits: nil) }
        guard let consoleID = systemID(for: system, fileName: file.lastPathComponent) else {
            return Lookup(result: .failure(.unsupportedConsole), limits: nil)
        }
        let (size, md5) = await Task.detached(priority: .utility) { () -> (Int64, String?) in
            let size = Self.size(of: file)
            return (size, size > 0 && size <= Self.hashLimit ? Self.md5(of: file) : nil)
        }.value

        var parts = URLComponents(string: "https://api.screenscraper.fr/api2/jeuInfos.php")!
        var query = [
            URLQueryItem(name: "devid", value: developer.user),
            URLQueryItem(name: "devpassword", value: developer.password),
            URLQueryItem(name: "softname", value: softwareName),
            URLQueryItem(name: "output", value: "json"),
            URLQueryItem(name: "systemeid", value: String(consoleID)),
            URLQueryItem(name: "romtype", value: isFolder(file) ? "dossier" : "rom"),
            URLQueryItem(name: "romnom", value: file.lastPathComponent),
            URLQueryItem(name: "romtaille", value: String(size)),
        ]
        if let md5 { query.append(URLQueryItem(name: "md5", value: md5)) }
        if let account {
            query.append(URLQueryItem(name: "ssid", value: account.user))
            query.append(URLQueryItem(name: "sspassword", value: account.password))
        }
        parts.queryItems = query
        // `+` is legal in a query but PHP reads it as a space; passwords may contain one.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return Lookup(result: .failure(.unreachable), limits: nil) }

        let answer: (Data, Int)
        switch await load(url) {
        case .success(let value): answer = value
        case .failure(let failure): return Lookup(result: .failure(failure), limits: nil)
        }
        let (body, status) = answer
        if let refusal = problem(status: status, body: body) { return Lookup(result: .failure(refusal), limits: nil) }

        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let response = root["response"] as? [String: Any] else {
            // A closed or overloaded API can answer 200 with a line of text instead of JSON.
            if let closed = closedNotice(body) { return Lookup(result: .failure(.busy(closed)), limits: nil) }
            return Lookup(result: .failure(.notFound), limits: nil)
        }
        let limits = Limits(response["ssuser"] as? [String: Any])
        guard let game = response["jeu"] as? [String: Any] else { return Lookup(result: .failure(.notFound), limits: limits) }
        let medias = (game["medias"] as? [[String: Any]]) ?? []
        let manuals = medias.filter { ($0["type"] as? String) == "manuel" && ($0["url"] as? String) != nil }
        guard !manuals.isEmpty else { return Lookup(result: .failure(.noManual), limits: limits) }

        // The player's own region first, then the usual English ones, then whatever there is.
        let own = Locale.current.region?.identifier.lowercased() ?? "us"
        let order = [own, "us", "wor", "uk", "eu", "ss", "jp"]
        let ranked = manuals.sorted { left, right in
            let l = order.firstIndex(of: (left["region"] as? String) ?? "") ?? order.count
            let r = order.firstIndex(of: (right["region"] as? String) ?? "") ?? order.count
            return l < r
        }
        let found: [ManualMedia] = ranked.compactMap { media in
            guard let link = (media["url"] as? String).flatMap(URL.init(string:)) else { return nil }
            let region = (media["region"] as? String) ?? ""
            return ManualMedia(url: link, region: region, size: mediaSize(media["size"]))
        }
        if found.isEmpty { return Lookup(result: .failure(.noManual), limits: limits) }
        return Lookup(result: .success(found), limits: limits)
    }

    /// Downloads one manual. Only a PDF counts.
    static func download(_ media: ManualMedia) async -> Result<Data, Failure> {
        switch await load(media.url) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let (data, status)):
            if let refusal = problem(status: status, body: data) {
                if case .notFound = refusal { return .failure(.noManual) }
                return .failure(refusal)
            }
            return isPDF(data) ? .success(data) : .failure(.noManual)
        }
    }

    private static func mediaSize(_ value: Any?) -> Int64? {
        if let value = value as? String, let bytes = Int64(value), bytes > 0 { return bytes }
        if let value = value as? NSNumber, value.int64Value > 0 { return value.int64Value }
        return nil
    }

    /// ScreenScraper's "the API is closed" answers (for everyone, or for non-members while it is overloaded).
    private static func closedNotice(_ body: Data) -> String? {
        let text = String(decoding: body.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        let words = ["api closed", "api fermé", "api ferme", "fermée", "closed for", "surcharg", "overload"]
        return words.contains(where: { lower.contains($0) }) ? text : nil
    }

    private static func load(_ url: URL) async -> Result<(Data, Int), Failure> {
        var request = URLRequest(url: url)
        request.setValue(softwareName, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            return .success((data, (response as? HTTPURLResponse)?.statusCode ?? 0))
        } catch {
            return .failure(.unreachable)
        }
    }

    /// ScreenScraper's answers other than a game (its API documentation lists them). 401 is also how it says the API
    /// is closed to non-members while the servers are overloaded; that is "busy", not a bad login.
    private static func problem(status: Int, body: Data) -> Failure? {
        let text = String(decoding: body.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        switch status {
        case 200: return nil
        case 404: return .notFound
        case 401:
            if let closed = closedNotice(body) { return .busy(closed) }
            return .login(text.isEmpty ? "HTTP \(status)" : text)
        case 403, 426: return .login(text.isEmpty ? "HTTP \(status)" : text)
        case 423, 429, 430, 431, 503: return .busy(text.isEmpty ? "HTTP \(status)" : text)
        default: return .unreachable
        }
    }

    private static func isPDF(_ data: Data) -> Bool {
        data.count > 4 && data.prefix(4) == Data("%PDF".utf8)
    }

    private static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private static func size(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    private static func md5(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hash = Insecure.MD5()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Keychain

    /// The logins stay on this device (not synced), like the RetroAchievements login.
    private enum Keychain {
        static let service = "com.samgoldsteinm.kestrellab.screenscraper"

        static func read(_ name: String) -> Login? {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service,
                                        kSecAttrAccount as String: name,
                                        kSecReturnData as String: true]
            var result: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
            return try? JSONDecoder().decode(Login.self, from: data)
        }

        static func write(_ login: Login?, as name: String) {
            let match: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service,
                                        kSecAttrAccount as String: name]
            SecItemDelete(match as CFDictionary)
            guard let login, login.isComplete, let data = try? JSONEncoder().encode(login) else { return }
            var values = match
            values[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            values[kSecValueData as String] = data
            SecItemAdd(values as CFDictionary, nil)
        }
    }
}
