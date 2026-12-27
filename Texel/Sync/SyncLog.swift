import Foundation
import os

/// Kestrel Lab: a record of each Cloud Sync pass (each step, each request to the cloud service or PC with its answer and
/// time, and every error), so a sync that stops can be followed. File names, sizes and messages only: never keys, tokens
/// or file contents. Kept in Application Support/CloudSync/sync-log.txt (at most about 2 MB; older lines go first), and
/// sent by the player from Settings › Cloud Sync. Safe from any thread.
enum SyncLog {
    private static let queue = DispatchQueue(label: "kestrel.synclog", qos: .utility)
    private static let largest: UInt64 = 2 << 20

    static var url: URL { URL.applicationSupportDirectory.appendingPathComponent("CloudSync/sync-log.txt") }
    static var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    static func write(_ message: String) {
        let line = Date().formatted(.iso8601) + " " + message + "\n"
        queue.async {
            let fm = FileManager.default
            let file = url
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !fm.fileExists(atPath: file.path) { fm.createFile(atPath: file.path, contents: nil) }
            guard let handle = try? FileHandle(forUpdating: file) else { return }
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            if size > largest {
                // Keep the newer half, from a line start.
                try? handle.seek(toOffset: size / 2)
                var tail = (try? handle.readToEnd()) ?? Data()
                if let newline = tail.firstIndex(of: 0x0A) { tail = tail[(newline + 1)...] }
                try? handle.truncate(atOffset: 0)
                try? handle.write(contentsOf: tail)
            }
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }

    /// A short description of an error for the log: its message, and its domain and code when it has one.
    static func describe(_ error: Error) -> String {
        if error is CancellationError { return "cancelled" }
        let ns = error as NSError
        // The app's own error types are named after its code's module (Texel's); the player sees Kestrel's name.
        let domain = ns.domain.hasPrefix("Texel.") ? "Kestrel." + ns.domain.dropFirst(6) : ns.domain
        return error.localizedDescription + (error is SyncProblem ? "" : " [\(domain) \(ns.code)]")
    }
}

/// Wraps a sync service: logs every request with its answer and time, and counts what was sent and received.
final class LoggedSyncStorage: SyncStorage {
    let inner: SyncStorage
    private let counts = OSAllocatedUnfairLock(initialState: (sent: 0, sentBytes: Int64(0), received: 0, receivedBytes: Int64(0)))

    init(_ inner: SyncStorage) { self.inner = inner }

    var summary: (sent: Int, sentBytes: Int64, received: Int, receivedBytes: Int64) { counts.withLock { $0 } }

    private func logged<T>(_ what: String, _ body: () async throws -> T) async throws -> T {
        let start = ContinuousClock.now
        do {
            let value = try await body()
            SyncLog.write("\(what) ok \(Self.ms(since: start))")
            return value
        } catch {
            SyncLog.write("\(what) FAILED \(Self.ms(since: start)): \(SyncLog.describe(error))")
            throw error
        }
    }

    private static func ms(since start: ContinuousClock.Instant) -> String {
        let elapsed = ContinuousClock.now - start
        return "\(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000) ms"
    }

    private static func size(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }

    func list() async throws -> [CloudObject] {
        let start = ContinuousClock.now
        do {
            let objects = try await inner.list()
            SyncLog.write("list ok: \(objects.count) files \(Self.ms(since: start))")
            return objects
        } catch {
            SyncLog.write("list FAILED \(Self.ms(since: start)): \(SyncLog.describe(error))")
            throw error
        }
    }

    func download(_ object: CloudObject, to destination: URL) async throws {
        try await logged("get \(object.name)") { try await inner.download(object, to: destination) }
        let bytes = Self.size(destination)
        counts.withLock { $0.received += 1; $0.receivedBytes += bytes }
    }

    func upload(_ file: URL, name: String, replacing object: CloudObject?) async throws -> CloudObject {
        let bytes = Self.size(file)
        let result = try await logged("put \(name) (\(bytes) bytes)") { try await inner.upload(file, name: name, replacing: object) }
        counts.withLock { $0.sent += 1; $0.sentBytes += bytes }
        return result
    }

    func upload(_ file: URL, name: String, hash: String) async throws -> CloudObject {
        let bytes = Self.size(file)
        let result = try await logged("put \(name) (\(bytes) bytes)") { try await inner.upload(file, name: name, hash: hash) }
        counts.withLock { $0.sent += 1; $0.sentBytes += bytes }
        return result
    }

    func keepWhole(_ file: URL, as parts: SyncParts) async throws -> Bool { try await inner.keepWhole(file, as: parts) }

    var atOnce: Int { inner.atOnce }

    func freeSpace() async -> Int64? {
        let free = await inner.freeSpace()
        if let free { SyncLog.write("free space: \(free) bytes") }
        return free
    }

    func remove(_ object: CloudObject) async throws {
        try await logged("delete \(object.name)") { try await inner.remove(object) }
    }

    func move(_ object: CloudObject, to name: String) async throws -> CloudObject? {
        try await logged("move \(object.name) -> \(name)") { try await inner.move(object, to: name) }
    }

    func freeLocalCopies(of objects: [CloudObject]) async { await inner.freeLocalCopies(of: objects) }
}
