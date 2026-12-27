import CryptoKit
import Foundation
import Network
import os

/// Wi-Fi sync's other half (Kestrel Lab for Windows docs/wifi-sync.md): serves this device's shared folder to the iPhones
/// and iPads paired with it. To them it is what Kestrel Lab on a PC or an Android device is. It runs only while the app is
/// open and no game is (WifiShare), and answers nobody who hasn't been paired with a code shown here.
final class WifiSyncServer: @unchecked Sendable {
    struct Phone: Codable, Identifiable, Hashable {
        let id: UUID
        var name: String
        var lastSync: Date?
    }

    enum Event: Sendable {
        case paired(Phone)
        /// A paired device's request, with what it says it is doing.
        case heard(UUID, String?)
        /// Bytes are moving.
        case busy
        /// A device published its list: its sync got that far.
        case synced(UUID)
        case codeEnded
        case failed
    }

    private struct State {
        var name: String
        var keys: [UUID: SymmetricKey]
        var changed: String
        var code: String?
        var codeUntil = Date.distantPast
        var wrong = 0
        var lines: [ObjectIdentifier: Line] = [:]
        var told = Date.distantPast
        var stopped = false
    }

    private let state: OSAllocatedUnfairLock<State>
    private let folder: SharedSyncFolder
    private let listener: NWListener
    private let events: @Sendable (Event) -> Void
    private let queue = DispatchQueue(label: "kestrel.wifisync.server", qos: .userInitiated)
    private static let most = 24

    init(name: String, keys: [UUID: SymmetricKey], changed: String, folder: SharedSyncFolder, events: @escaping @Sendable (Event) -> Void) throws {
        state = OSAllocatedUnfairLock(uncheckedState: State(name: name, keys: keys, changed: changed))
        self.folder = folder
        self.events = events
        try folder.prepare()
        folder.removeLeftovers()
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: UInt16(WifiSync.port))!)
        listener.service = NWListener.Service(name: name, type: WifiSync.serviceType)
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.stateUpdateHandler = { [weak self] new in
            if case .failed(let error) = new { SyncLog.write("sharing: can't listen: \(error)"); self?.events(.failed) }
        }
        listener.start(queue: queue)
    }

    func stop() {
        listener.cancel()
        let open = state.withLockUnchecked { state in
            state.stopped = true
            defer { state.lines = [:] }
            return Array(state.lines.values)
        }
        for line in open { line.close() }
    }

    func note(changed: String) { state.withLockUnchecked { $0.changed = changed } }
    func forget(_ phone: UUID) { state.withLockUnchecked { $0.keys[phone] = nil } }
    func show(code: String?) {
        state.withLockUnchecked { $0.code = code; $0.codeUntil = Date(timeIntervalSinceNow: WifiShare.codeLasts); $0.wrong = 0 }
    }

    // MARK: Connections

    private func accept(_ connection: NWConnection) {
        let line = Line(connection)
        let welcome = state.withLockUnchecked { state in
            guard !state.stopped, state.lines.count < Self.most else { return false }
            state.lines[ObjectIdentifier(line)] = line
            return true
        }
        guard welcome else { connection.cancel(); return }
        connection.start(queue: queue)
        Task(priority: .userInitiated) {
            do { while let request = try await line.request() { try await answer(request, on: line) } }
            catch is Refused {}
            catch { SyncLog.write("sharing: a connection ended: \(SyncLog.describe(error))") }
            line.close()
            state.withLockUnchecked { $0.lines[ObjectIdentifier(line)] = nil }
        }
    }

    /// The body of a refused request is still on its way: nothing after it can be understood, so the connection ends.
    private struct Refused: Error {}

    private func busy() {
        let tell = state.withLockUnchecked { state in
            guard Date().timeIntervalSince(state.told) > 1 else { return false }
            state.told = Date()
            return true
        }
        if tell { events(.busy) }
    }

    private func answer(_ request: Request, on line: Line) async throws {
        func reply(_ status: Int, _ body: Data = Data(), key: SymmetricKey? = nil) async throws {
            var head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Length: \(body.count)\r\nContent-Type: application/octet-stream\r\n"
            if let key {
                head += "X-Kestrel-Sign: \(WifiSync.sign("\(status)\n\(WifiSync.hex(SHA256.hash(data: body)))", key: key).base64EncodedString())\r\n"
            }
            try await line.send(Data((head + "\r\n").utf8) + body)
        }
        func refuse(_ status: Int) async throws -> Never { try await reply(status); throw Refused() }

        if request.method == "GET", request.path == "/hello", request.length == 0 {
            let (name, changed) = state.withLockUnchecked { ($0.name, $0.changed) }
            let hello: [String: Any] = ["name": name, "format": SyncCatalog.currentFormat, "changed": changed]
            return try await reply(200, try JSONSerialization.data(withJSONObject: hello))
        }
        if request.method == "POST", request.path == "/pair" {
            guard (1...4096).contains(request.length) else { try await refuse(400) }
            var body = Data()
            try await line.body(request.length) { body.append($0) }
            let (status, answer) = pair(body)
            return try await reply(status, answer)
        }
        guard let phone = request.headers["x-kestrel-phone"].flatMap(UUID.init(uuidString:)),
              let key = state.withLockUnchecked({ $0.keys[phone] }) else { try await refuse(401) }
        // Uploads come in pieces of 32 MB, and a list is much smaller.
        guard request.length <= 2 * SyncParts.size else { try await refuse(413) }
        if request.length > 0, request.length > folder.room { try await refuse(507) }

        let staged = folder.staging()
        defer { try? FileManager.default.removeItem(at: staged) }
        var hash = SHA256()
        if request.length > 0 || request.method == "PUT" {
            try Data().write(to: staged)
            let output = try FileHandle(forWritingTo: staged)
            defer { try? output.close() }
            try await line.body(request.length) { data in
                hash.update(data: data)
                try output.write(contentsOf: data)
                busy()
            }
        }
        guard genuine(request, key: key, body: WifiSync.hex(hash.finalize())) else { return try await reply(403) }
        events(.heard(phone, request.headers["x-kestrel-progress"]?.removingPercentEncoding.map { String($0.prefix(200)) }))
        let name = request.query("name")
        switch (request.method, request.path) {
        case ("GET", "/list"):
            try await reply(200, try JSONEncoder().encode(folder.names()), key: key)
        case ("GET", "/file"):
            guard let name, let source = folder.source(name) else { return try await reply(404) }
            let input = try FileHandle(forReadingFrom: source.url)
            defer { try? input.close() }
            let lower = name.lowercased()
            if lower.hasSuffix(".json") || lower.hasSuffix(".txt") {
                return try await reply(200, try input.readToEnd() ?? Data(), key: key)
            }
            try input.seek(toOffset: UInt64(source.offset))
            try await line.send(Data("HTTP/1.1 200 OK\r\nContent-Length: \(source.length)\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
            var left = source.length
            while left > 0 {
                guard let data = try input.read(upToCount: Int(min(1 << 19, left))), !data.isEmpty else { throw Refused() }
                try await line.send(data)
                left -= Int64(data.count)
                busy()
            }
        case ("PUT", "/file"):
            guard let name, SyncedGame.safePath(name) else { return try await reply(400) }
            try folder.put(staged, as: name)
            try await reply(200)
            if SyncLayout.parseCatalog(name)?.kind == .main { events(.synced(phone)) }
        case ("DELETE", "/file"):
            guard let name, SyncedGame.safePath(name) else { return try await reply(400) }
            try folder.remove(name)
            try await reply(200)
        case ("POST", "/move"):
            guard let name, let to = request.query("to"), SyncedGame.safePath(name), SyncedGame.safePath(to) else { return try await reply(400) }
            try folder.move(name, to: to)
            try await reply(200)
        default:
            try await reply(404)
        }
    }

    private func genuine(_ request: Request, key: SymmetricKey, body: String) -> Bool {
        // An old request sent again is refused.
        guard let time = request.headers["x-kestrel-time"], let seconds = Double(time), abs(Date().timeIntervalSince1970 - seconds) <= 600,
              let sign = request.headers["x-kestrel-sign"].flatMap({ Data(base64Encoded: $0) }) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(sign, authenticating: Data("\(request.method)\n\(request.target)\n\(time)\n\(body)".utf8), using: key)
    }

    // MARK: Pairing

    private let pairing = NSLock()

    /// The other device proves it knows the code without sending it, and gets a new key sealed with it. Five wrong tries, or
    /// five minutes, and the code is void.
    private func pair(_ body: Data) -> (Int, Data) {
        // One at a time: several guesses at once would each count as the first.
        pairing.lock()
        defer { pairing.unlock() }
        let live = state.withLockUnchecked { state in state.code.flatMap { state.codeUntil > Date() && state.wrong < 5 ? $0 : nil } }
        guard let code = live else { return (410, Data()) }
        guard let ask = try? JSONSerialization.jsonObject(with: body) as? [String: String],
              let id = ask["phone"], let phone = UUID(uuidString: id), let saltText = ask["salt"], let salt = Data(base64Encoded: saltText), salt.count == 16,
              let proof = ask["proof"].flatMap({ Data(base64Encoded: $0) }),
              let derived = try? WifiSync.pbkdf2(code, salt: salt) else { return (400, Data()) }
        let codeKey = SymmetricKey(data: derived)
        guard HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: Data(("pair\n" + id + "\n" + saltText).utf8), using: codeKey) else {
            let ended = state.withLockUnchecked { state in
                state.wrong += 1
                if state.wrong >= 5 { state.code = nil }
                return state.code == nil
            }
            if ended { events(.codeEnded) }
            return (403, Data())
        }
        let key = SymmetricKey(size: .bits256)
        let raw = key.withUnsafeBytes { Data($0) }
        guard let sealed = try? AES.GCM.seal(raw, using: codeKey, authenticating: Data(id.utf8)),
              (try? SyncCredentials.save(raw.base64EncodedString(), id: phone)) != nil else { return (500, Data()) }
        let name = state.withLockUnchecked { state in
            state.keys[phone] = key
            state.code = nil
            return state.name
        }
        let given = (ask["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        events(.paired(Phone(id: phone, name: given.isEmpty ? "iPhone" : String(given.prefix(60)))))
        let answer = ["pc": name, "nonce": Data(sealed.nonce).base64EncodedString(), "key": sealed.ciphertext.base64EncodedString(), "tag": sealed.tag.base64EncodedString()]
        return (200, (try? JSONSerialization.data(withJSONObject: answer)) ?? Data())
    }

    // MARK: HTTP

    private struct Request {
        let method: String, target: String
        let headers: [String: String]
        let length: Int64
        var path: String { target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "" }

        func query(_ name: String) -> String? {
            let parts = target.split(separator: "?", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            // "+" is itself here: spaces come as %20.
            return parts[1].split(separator: "&").first { $0.hasPrefix(name + "=") }.flatMap { String($0.dropFirst(name.count + 1)).removingPercentEncoding }
        }
    }

    /// One connection, read by one task.
    private final class Line: @unchecked Sendable {
        private let connection: NWConnection
        private var buffer = Data()
        private let lock = NSLock()
        private var turn = 0

        init(_ connection: NWConnection) { self.connection = connection }
        func close() { connection.cancel() }

        /// Someone who says nothing for a minute has gone.
        private func patience() -> Int {
            lock.lock(); defer { lock.unlock() }
            turn += 1
            let mine = turn
            DispatchQueue.global().asyncAfter(deadline: .now() + 60) { [weak self] in
                guard let self else { return }
                self.lock.lock(); let same = self.turn == mine; self.lock.unlock()
                if same { self.connection.cancel() }
            }
            return mine
        }
        private func done() { lock.lock(); turn += 1; lock.unlock() }

        /// What has arrived. nil: the other side is finished.
        private func more() async throws -> Data? {
            _ = patience()
            defer { done() }
            return try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 19) { data, _, finished, error in
                    if let data, !data.isEmpty { continuation.resume(returning: data) }
                    else if let error { continuation.resume(throwing: error) }
                    else { _ = finished; continuation.resume(returning: nil) }
                }
            }
        }

        func send(_ data: Data) async throws {
            _ = patience()
            defer { done() }
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connection.send(content: data, completion: .contentProcessed { error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                })
            }
        }

        func request() async throws -> Request? {
            let end = Data("\r\n\r\n".utf8)
            var range = buffer.range(of: end)
            while range == nil {
                guard buffer.count <= 16_384 else { throw Refused() }
                // Between requests a connection simply ends, closed by either side.
                let data: Data?
                do { data = try await more() } catch { if buffer.isEmpty { return nil }; throw error }
                guard let data else { return nil }
                buffer.append(data)
                range = buffer.range(of: end)
            }
            let head = String(decoding: buffer[buffer.startIndex..<range!.lowerBound], as: UTF8.self)
            buffer = Data(buffer[range!.upperBound...])
            let lines = head.components(separatedBy: "\r\n")
            let first = lines[0].split(separator: " ")
            guard first.count == 3 else { throw Refused() }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            guard headers["transfer-encoding"] == nil else { throw Refused() }
            let length = headers["content-length"].map { Int64($0) } ?? 0
            guard let length, length >= 0 else { throw Refused() }
            return Request(method: String(first[0]), target: String(first[1]), headers: headers, length: length)
        }

        func body(_ length: Int64, _ take: (Data) throws -> Void) async throws {
            var left = length
            while left > 0 {
                if buffer.isEmpty {
                    guard let data = try await more() else { throw Refused() }
                    buffer = data
                }
                let part = buffer.prefix(Int(min(left, Int64(buffer.count))))
                try take(Data(part))
                left -= Int64(part.count)
                buffer = Data(buffer.dropFirst(part.count))
            }
        }
    }
}
