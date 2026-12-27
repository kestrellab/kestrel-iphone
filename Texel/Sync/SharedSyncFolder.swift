import CryptoKit
import Foundation

/// The sync folder this device keeps for other iPhones and iPads (WifiSyncServer), laid out as every sync folder is. This
/// device's own sync reads and writes it directly while the server answers the others, so every change is one move into place.
///
/// A file over 32 MB is several `.part-<n>` files to everyone who syncs. One that is whole on this device is kept whole here,
/// in a hidden folder, and its parts are read out of it: the copy shares its bytes with the library's (APFS), so games
/// aren't stored twice.
final class SharedSyncFolder: @unchecked Sendable {
    static let shared = SharedSyncFolder(URL.applicationSupportDirectory.appendingPathComponent("Wi-Fi Sync/Kestrel Lab Sync", isDirectory: true))

    /// A file as the others see it: all of one, or part of one.
    struct Source {
        let url: URL
        let offset: Int64
        let length: Int64
    }

    let root: URL
    private var wholes: URL { root.appendingPathComponent(".whole", isDirectory: true) }
    private let fm = FileManager.default
    private let lock = NSLock()

    init(_ root: URL) { self.root = root }

    func prepare() throws {
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var folder = root.deletingLastPathComponent(), values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    /// Whatever an interrupted upload left behind.
    func removeLeftovers() {
        for file in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where file.lastPathComponent.hasPrefix(".upload-") {
            try? fm.removeItem(at: file)
        }
    }

    func removeAll() { lock.lock(); defer { lock.unlock() }; try? fm.removeItem(at: root.deletingLastPathComponent()) }

    /// Where something on its way in is written until it is whole.
    func staging() -> URL { root.appendingPathComponent(".upload-" + UUID().uuidString) }

    /// Free space, less what the device needs for itself.
    var room: Int64 {
        let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return max(0, (values?.volumeAvailableCapacityForImportantUsage ?? .max) - (200 << 20))
    }

    private func inside(_ name: String) throws -> URL {
        guard SyncedGame.safePath(name) else { throw CocoaError(.fileReadInvalidFileName) }
        return root.appendingPathComponent(name)
    }

    private func size(_ url: URL) -> Int64? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { return nil }
        return Int64(values.fileSize ?? 0)
    }

    private func files(in folder: URL) -> [String] {
        guard let walk = fm.enumerator(atPath: folder.path) else { return [] }
        var names: [String] = []
        while let name = walk.nextObject() as? String {
            let isFolder = walk.fileAttributes?[.type] as? FileAttributeType == .typeDirectory
            if name.split(separator: "/").last?.hasPrefix(".") ?? true { if isFolder { walk.skipDescendants() }; continue }
            if walk.fileAttributes?[.type] as? FileAttributeType == .typeRegular { names.append(name) }
        }
        return names
    }

    private func parts(of length: Int64) -> Int { max(1, Int((length + SyncParts.size - 1) / SyncParts.size)) }

    func names() -> [String] {
        lock.lock(); defer { lock.unlock() }
        var all = Set(files(in: root))
        for name in files(in: wholes) {
            guard let length = size(wholes.appendingPathComponent(name)) else { continue }
            for i in 0..<parts(of: length) { all.insert(name + ".part-\(i)") }
        }
        return all.sorted()
    }

    /// What is behind a name, or nil.
    func source(_ name: String) -> Source? {
        lock.lock(); defer { lock.unlock() }
        guard let file = try? inside(name) else { return nil }
        if let length = size(file) { return Source(url: file, offset: 0, length: length) }
        let (base, part) = SyncLayout.base(name)
        let whole = wholes.appendingPathComponent(base)
        guard let part, let length = size(whole), part < parts(of: length) else { return nil }
        let offset = Int64(part) * SyncParts.size
        return Source(url: whole, offset: offset, length: min(SyncParts.size, length - offset))
    }

    /// Moves a finished file into place.
    func put(_ staged: URL, as name: String) throws {
        lock.lock(); defer { lock.unlock() }
        let target = try inside(name)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        // rename(2): whoever has the old one open goes on reading that.
        guard rename(staged.path, target.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    func remove(_ name: String) throws {
        lock.lock(); defer { lock.unlock() }
        let file = try inside(name)
        if size(file) != nil { try fm.removeItem(at: file); return }
        let (base, part) = SyncLayout.base(name)
        if part != nil { try? fm.removeItem(at: wholes.appendingPathComponent(base)) }
    }

    /// If `to` is there already the source goes: the same name is the same bytes.
    func move(_ name: String, to: String) throws {
        lock.lock(); defer { lock.unlock() }
        let source = try inside(name), target = try inside(to)
        func move(_ from: URL, _ to: URL) throws {
            if fm.fileExists(atPath: to.path) { try fm.removeItem(at: from); return }
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: from, to: to)
        }
        if size(source) != nil { try move(source, target); return }
        // The whole file goes with its first part. The others are there under the new name by then.
        let (base, part) = SyncLayout.base(name), (newBase, newPart) = SyncLayout.base(to)
        let whole = wholes.appendingPathComponent(base)
        if part != nil, newPart != nil, size(whole) != nil { try move(whole, wholes.appendingPathComponent(newBase)) }
    }

    /// Keeps a file whole in place of its parts.
    func keep(_ file: URL, as parts: SyncParts) throws {
        lock.lock(); defer { lock.unlock() }
        _ = try inside(parts.name)
        let whole = wholes.appendingPathComponent(parts.name)
        if size(whole) != parts.blob.size {
            try fm.createDirectory(at: whole.deletingLastPathComponent(), withIntermediateDirectories: true)
            let staged = staging()
            defer { try? fm.removeItem(at: staged) }
            try fm.copyItem(at: file, to: staged)
            guard rename(staged.path, whole.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        for i in 0..<parts.count { try? fm.removeItem(at: root.appendingPathComponent(parts.name(i))) }
    }

    /// This device's own lists here, as one value that differs whenever they do. The other devices' don't count, or each
    /// one's sync would set off another.
    func mark(of device: UUID) -> String {
        let own = names().filter { $0.hasPrefix(SyncLayout.devices + "/") && $0.contains("[" + device.uuidString + "]/") && $0.hasSuffix(".json") }
        var text = ""
        for name in own {
            guard let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { continue }
            text += name + "\n" + SyncBlob.hex(SHA256.hash(data: data)) + "\n"
        }
        return SyncBlob.hex(SHA256.hash(data: Data(text.utf8)))
    }
}

/// This device's own way into the folder it shares.
final class SharedSyncStorage: SyncStorage {
    private let folder: SharedSyncFolder
    init(_ folder: SharedSyncFolder) throws { self.folder = folder; try folder.prepare() }

    func list() async throws -> [CloudObject] { folder.names().map { CloudObject(name: $0, id: $0, revision: nil) } }

    func download(_ object: CloudObject, to destination: URL) async throws {
        guard let source = folder.source(object.name) else { throw CocoaError(.fileNoSuchFile) }
        let whole = (try source.url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) == source.length
        if whole { try FileManager.default.copyItem(at: source.url, to: destination); return }
        try Data().write(to: destination)
        let input = try FileHandle(forReadingFrom: source.url), output = try FileHandle(forWritingTo: destination)
        defer { try? input.close(); try? output.close() }
        try input.seek(toOffset: UInt64(source.offset))
        try SyncParts.copy(source.length, from: input, to: output)
    }

    func upload(_ file: URL, name: String, replacing object: CloudObject?) async throws -> CloudObject {
        let staged = folder.staging()
        defer { try? FileManager.default.removeItem(at: staged) }
        try FileManager.default.copyItem(at: file, to: staged)
        try folder.put(staged, as: name)
        return CloudObject(name: name, id: name, revision: nil)
    }

    func remove(_ object: CloudObject) async throws { try folder.remove(object.name) }

    func move(_ object: CloudObject, to name: String) async throws -> CloudObject? {
        try folder.move(object.name, to: name)
        return CloudObject(name: name, id: name, revision: nil)
    }

    func keepWhole(_ file: URL, as parts: SyncParts) async throws -> Bool {
        try folder.keep(file, as: parts)
        return true
    }
}
