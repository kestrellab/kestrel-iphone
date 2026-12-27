import CommonCrypto
import CryptoKit
import Foundation
import Network

/// Wi-Fi sync (Kestrel Lab for Windows docs/wifi-sync.md): a PC running Kestrel Lab serves a sync folder on the home
/// network, and this storage reaches it. Catalogs, blobs and merge rules are the cloud folder's own; only the way to
/// the files differs. Every request is signed with the key from pairing; list and catalog replies are signed back,
/// and blobs are checked by the SHA-256 in their names as everywhere else.
final class WifiSyncStorage: SyncStorage {
    private let base: String
    /// Where the other device was found, to look there first next time.
    let host: String
    private let phone: String
    private let key: SymmetricKey
    private let session: URLSession

    /// Finds the PC at its last address, or looks it up again by name on the network (its address can change).
    init(_ connection: SyncConnection) async throws {
        guard let saved = try? SyncCredentials.read(connection.id), let keyData = Data(base64Encoded: saved) else {
            throw SyncProblem("Pair the two devices again in Cloud Sync settings.")
        }
        key = SymmetricKey(data: keyData)
        phone = connection.id.uuidString
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 24 * 3600
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
        var host = connection.host
        var hello: WifiSync.Hello?
        if let known = host {
            hello = await WifiSync.greet(known, session: session)
            if hello == nil { host = nil }
        }
        if host == nil, let name = connection.folderName,
           let found = await WifiSync.browse().first(where: { $0.name == name }) {
            host = try? await WifiSync.resolve(found.endpoint)
        }
        guard let host else {
            WifiSeen.shared[connection.id] = nil
            throw SyncUnreachable(name: connection.folderName)
        }
        if hello == nil { hello = await WifiSync.greet(host, session: session) }
        // As it is before anything there is read: what changes during this sync still counts as new.
        WifiSeen.shared[connection.id] = hello.map { .init(changed: $0.changed) }
        self.host = host
        base = WifiSync.base(host)
    }

    // MARK: SyncStorage

    func list() async throws -> [CloudObject] {
        let (data, _) = try await explained("listing the synced files") { try await send("GET", "/list", signedReply: true) }
        let names = try JSONDecoder().decode([String].self, from: data)
        return names.filter { !$0.split(separator: "/").contains { $0.hasPrefix(".") } }
            .map { CloudObject(name: $0, id: $0, revision: nil) }
    }

    func download(_ object: CloudObject, to destination: URL) async throws {
        let target = "/file?name=" + WifiSync.encode(object.name)
        var request = try signed("GET", target, bodyHash: WifiSync.hex(SHA256.hash(data: Data())))
        request.timeoutInterval = 60
        let (file, response) = try await explained(String(format: "receiving %@".localized, (object.name as NSString).lastPathComponent)) {
            try await session.download(for: request)
        }
        defer { try? FileManager.default.removeItem(at: file) }
        try check(response)
        let lower = object.name.lowercased()
        if lower.hasSuffix(".json") || lower.hasSuffix(".txt") {
            try verify(response, body: try Data(contentsOf: file, options: .mappedIfSafe))
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: destination)
    }

    func upload(_ file: URL, name: String, replacing object: CloudObject?) async throws -> CloudObject {
        try await upload(file, name: name, hash: WifiSync.hex(try Self.hash(file)))
    }

    /// The servers on Windows and Android answer each connection by itself. Nothing here changes after `init`.
    let atOnce = 3

    func upload(_ file: URL, name: String, hash: String) async throws -> CloudObject {
        let target = "/file?name=" + WifiSync.encode(name)
        let request = try signed("PUT", target, bodyHash: hash)
        let (_, response) = try await explained(String(format: "sending %@".localized, (name as NSString).lastPathComponent)) {
            try await session.upload(for: request, fromFile: file)
        }
        try check(response)
        return CloudObject(name: name, id: name, revision: nil)
    }

    func remove(_ object: CloudObject) async throws {
        _ = try await explained("removing an old file") { try await send("DELETE", "/file?name=" + WifiSync.encode(object.name)) }
    }

    func move(_ object: CloudObject, to name: String) async throws -> CloudObject? {
        _ = try await explained("moving a file") {
            try await send("POST", "/move?name=" + WifiSync.encode(object.name) + "&to=" + WifiSync.encode(name))
        }
        return CloudObject(name: name, id: name, revision: nil)
    }

    // MARK: Requests

    /// A network failure as something the player can act on, naming what the phone was doing.
    private func explained<T>(_ doing: String, _ body: () async throws -> T) async throws -> T {
        do { return try await body() }
        catch let error as URLError {
            switch error.code {
            case .timedOut:
                throw SyncProblem(String(format: "The other device didn't answer while %@. Check that Kestrel Lab is open there with Wi-Fi sync on, then sync again.".localized, doing.localized))
            case .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed:
                throw SyncProblem(String(format: "The connection to the other device was lost while %@. Check that both are on the same Wi-Fi, then sync again.".localized, doing.localized))
            default:
                throw error
            }
        }
    }

    private func signed(_ method: String, _ target: String, bodyHash: String) throws -> URLRequest {
        guard let url = URL(string: base + target) else { throw SyncProblem("The file name can't be sent to the other device.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        let time = String(Int(Date().timeIntervalSince1970))
        let text = method + "\n" + target + "\n" + time + "\n" + bodyHash
        request.setValue(phone, forHTTPHeaderField: "X-Kestrel-Phone")
        // What this phone is doing, so the PC can show it too (display only, not signed).
        let progress = WifiProgress.shared.text
        if !progress.isEmpty, let encoded = progress.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
            request.setValue(encoded, forHTTPHeaderField: "X-Kestrel-Progress")
        }
        request.setValue(time, forHTTPHeaderField: "X-Kestrel-Time")
        request.setValue(WifiSync.sign(text, key: key).base64EncodedString(), forHTTPHeaderField: "X-Kestrel-Sign")
        return request
    }

    private func send(_ method: String, _ target: String, signedReply: Bool = false) async throws -> (Data, HTTPURLResponse) {
        var request = try signed(method, target, bodyHash: WifiSync.hex(SHA256.hash(data: Data())))
        if method != "GET" { request.httpBody = Data() }
        let (data, response) = try await session.data(for: request)
        let http = try check(response)
        if signedReply { try verify(response, body: data) }
        return (data, http)
    }

    @discardableResult
    private func check(_ response: URLResponse) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw SyncProblem("The other device sent an answer Kestrel Lab can't read.") }
        switch http.statusCode {
        case 200: return http
        case 401, 403: throw SyncProblem("The other device no longer knows this device. Pair it again in Cloud Sync settings.")
        case 404: throw CocoaError(.fileNoSuchFile)
        default: throw SyncProblem("The other device couldn't complete the sync. Try again.")
        }
    }

    /// Replies to list and catalog requests are signed by the PC with the same key, so nothing else on the network
    /// can hand this device a different catalog.
    private func verify(_ response: URLResponse, body: Data) throws {
        guard let http = response as? HTTPURLResponse,
              let header = http.value(forHTTPHeaderField: "X-Kestrel-Sign"), let sign = Data(base64Encoded: header),
              HMAC<SHA256>.isValidAuthenticationCode(sign, authenticating: Data("\(http.statusCode)\n\(WifiSync.hex(SHA256.hash(data: body)))".utf8), using: key)
        else { throw SyncProblem("An answer from the other device wasn't signed. Pair this device again.") }
    }

    private static func hash(_ file: URL) throws -> SHA256.Digest {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize()
    }
}

/// The paired device isn't on this network, or isn't running Kestrel Lab with Wi-Fi sync on.
struct SyncUnreachable: LocalizedError {
    let name: String?
    var errorDescription: String? {
        guard let name else { return "The other device isn't reachable. Open Kestrel Lab on it, turn on Wi-Fi sync, and use the same Wi-Fi network.".localized }
        return String(format: "%@ isn't reachable. Open Kestrel Lab on it, turn on Wi-Fi sync, and use the same Wi-Fi network.".localized, name)
    }
}

/// Finding and pairing with a PC.
enum WifiSync {
    static let port = 52_757
    static let serviceType = "_kestrelsync._tcp"

    struct Found: Identifiable {
        let name: String
        let endpoint: NWEndpoint
        var id: String { name }
    }

    static func base(_ host: String) -> String {
        host.contains(":") && !host.hasPrefix("[") ? "http://[\(host)]:\(port)" : "http://\(host):\(port)"
    }

    /// Percent-encodes a query value with only unreserved characters left as they are, so the signed target is
    /// exactly what is sent.
    static func encode(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// Whether a VPN is on: its tunnel then has proxy settings of its own in the system's list.
    static var vpnIsOn: Bool {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
              let scoped = settings["__SCOPED__"] as? [String: Any] else { return false }
        return scoped.keys.contains { name in ["utun", "ipsec", "ppp", "tap", "tun"].contains { name.hasPrefix($0) } }
    }

    /// This device's address on the Wi-Fi, to type in where finding it fails.
    static var ownAddress: String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let entry = next {
            defer { next = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: entry.pointee.ifa_name) == "en0" else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 { return String(cString: text) }
        }
        return nil
    }

    static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    static func sign(_ text: String, key: SymmetricKey) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: key))
    }

    struct Hello {
        let name: String
        /// Different whenever that device's own lists have changed. nil from a version that doesn't say.
        let changed: String?
    }

    /// The PC's name, if Kestrel Lab answers at this address.
    static func hello(_ host: String, session: URLSession = .shared) async -> String? {
        await greet(host, session: session)?.name
    }

    static func greet(_ host: String, session: URLSession = .shared) async -> Hello? {
        guard let url = URL(string: base(host) + "/hello") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 4
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = object["name"] as? String else { return nil }
        return Hello(name: name, changed: object["changed"] as? String)
    }

    /// PCs with Wi-Fi sync on, found by Bonjour for a few seconds.
    static func browse(seconds: Double = 3) async -> [Found] {
        let browser = NWBrowser(for: .bonjour(type: serviceType, domain: nil), using: .tcp)
        browser.start(queue: .global(qos: .userInitiated))
        try? await Task.sleep(for: .seconds(seconds))
        let results = browser.browseResults
        browser.cancel()
        return results.compactMap { result in
            if case let .service(name, _, _, _) = result.endpoint { Found(name: name, endpoint: result.endpoint) } else { nil }
        }.sorted { $0.name < $1.name }
    }

    /// The IPv4 address of a PC found by Bonjour.
    static func resolve(_ endpoint: NWEndpoint) async throws -> String {
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
        let connection = NWConnection(to: endpoint, using: parameters)
        let once = Once()
        return try await withCheckedThrowingContinuation { continuation in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard once.claim() else { return }
                    var host: String?
                    if case let .hostPort(address, _) = connection.currentPath?.remoteEndpoint {
                        switch address {
                        case .ipv4(let ip): host = "\(ip)"
                        case .ipv6(let ip): host = "\(ip)"
                        case .name(let name, _): host = name
                        @unknown default: host = nil
                        }
                    }
                    connection.cancel()
                    if let host = host?.split(separator: "%").first.map(String.init) {
                        continuation.resume(returning: host)
                    } else {
                        continuation.resume(throwing: SyncProblem("The other device's address couldn't be found."))
                    }
                case .failed(let error), .waiting(let error):
                    guard once.claim() else { return }
                    connection.cancel()
                    continuation.resume(throwing: error)
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }

    /// Exchanges the code shown on the PC for this device's key (docs/wifi-sync.md, Pairing). The code never travels:
    /// the phone proves it knows it, and the PC seals the key with it.
    static func pair(host: String, code: String, phone: UUID, name: String) async throws -> (pc: String, key: Data) {
        let code = code.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        var salt = Data(count: 16)
        guard salt.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }) == errSecSuccess else {
            throw SyncProblem("Pairing failed. Try again.")
        }
        let codeKey = SymmetricKey(data: try pbkdf2(code, salt: salt))
        let id = phone.uuidString
        let proof = sign("pair\n" + id + "\n" + salt.base64EncodedString(), key: codeKey)
        guard let url = URL(string: base(host) + "/pair") else { throw SyncProblem("That address isn't valid.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "phone": id, "name": name, "salt": salt.base64EncodedString(), "proof": proof.base64EncodedString(),
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 403: throw SyncProblem("That code isn't right. Check the code on the other device.")
        case 410: throw SyncProblem("The code has expired. Show a new one on the other device.")
        default: throw SyncProblem("The other device couldn't pair. Try again.")
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: String],
              let nonce = object["nonce"].flatMap({ Data(base64Encoded: $0) }),
              let sealed = object["key"].flatMap({ Data(base64Encoded: $0) }),
              let tag = object["tag"].flatMap({ Data(base64Encoded: $0) }) else {
            throw SyncProblem("The other device sent an answer Kestrel Lab can't read.")
        }
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce), ciphertext: sealed, tag: tag)
        let key = try AES.GCM.open(box, using: codeKey, authenticating: Data(id.utf8))
        return (object["pc"] ?? "PC", key)
    }

    static func pbkdf2(_ code: String, salt: Data) throws -> Data {
        var derived = Data(count: 32)
        let password = Array(code.utf8)
        let status = derived.withUnsafeMutableBytes { out in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password.map { CChar(bitPattern: $0) }, password.count,
                                     saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000,
                                     out.bindMemory(to: UInt8.self).baseAddress, 32)
            }
        }
        guard status == kCCSuccess else { throw SyncProblem("Pairing failed. Try again.") }
        return derived
    }
}

/// What each paired device's lists were when the last sync with it began, to notice when they change.
final class WifiSeen: @unchecked Sendable {
    struct Mark { let changed: String? }
    static let shared = WifiSeen()
    private let lock = NSLock()
    private var marks: [UUID: Mark] = [:]
    /// nil: not reached at the last sync, or not synced yet.
    subscript(_ id: UUID) -> Mark? {
        get { lock.lock(); defer { lock.unlock() }; return marks[id] }
        set { lock.lock(); marks[id] = newValue; lock.unlock() }
    }
}

/// The phone's current sync line, sent with each Wi-Fi request so the PC can show the phone's progress.
final class WifiProgress: @unchecked Sendable {
    static let shared = WifiProgress()
    private let lock = NSLock()
    private var value = ""
    var text: String {
        get { lock.lock(); defer { lock.unlock() }; return value }
        set { lock.lock(); value = newValue; lock.unlock() }
    }
}
