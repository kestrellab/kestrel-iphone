import Foundation

struct CloudObject {
    var name: String
    var id: String
    var revision: String?
    /// Its size, where the storage lists it.
    var size: Int64? = nil
}

protocol SyncStorage {
    func list() async throws -> [CloudObject]
    func download(_ object: CloudObject, to destination: URL) async throws
    func upload(_ file: URL, name: String, replacing object: CloudObject?) async throws -> CloudObject
    func remove(_ object: CloudObject) async throws
    /// Renames an object within the storage (format 2 moves format 1's flat files into folders). Nil: this storage keeps
    /// names as they are, and the object stays where it is.
    func move(_ object: CloudObject, to name: String) async throws -> CloudObject?
    /// Adds a file whose SHA-256 is known, so it isn't read through once more.
    func upload(_ file: URL, name: String, hash: String) async throws -> CloudObject
    /// Keeps a file of several parts whole instead, where the storage is on this device. False: its parts have to be sent.
    func keepWhole(_ file: URL, as parts: SyncParts) async throws -> Bool
    /// How many uploads may run side by side. More than one: every function here may be called from several tasks.
    var atOnce: Int { get }
    /// How many bytes still fit, where the storage says. Nil: unknown, or no limit.
    func freeSpace() async -> Int64?
    /// Gives back the space of files the storage keeps on this device as well as online. They stay online.
    func freeLocalCopies(of objects: [CloudObject]) async
}

extension SyncStorage {
    func move(_ object: CloudObject, to name: String) async throws -> CloudObject? { nil }
    func upload(_ file: URL, name: String, hash: String) async throws -> CloudObject { try await upload(file, name: name, replacing: nil) }
    func keepWhole(_ file: URL, as parts: SyncParts) async throws -> Bool { false }
    var atOnce: Int { 1 }
    func freeSpace() async -> Int64? { nil }
    func freeLocalCopies(of objects: [CloudObject]) async {}
}

/// iCloud Drive and Files providers grant access to the directory the player picks on each device.
final class FolderSyncStorage: SyncStorage {
    private let parent: URL
    private let scoped: Bool
    var root: URL { parent.lastPathComponent == "Kestrel Lab Sync" ? parent : parent.appendingPathComponent("Kestrel Lab Sync", isDirectory: true) }
    private let fm = FileManager.default

    init(bookmark: Data) throws {
        var stale = false
        parent = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale else { throw SyncProblem("Reconnect your sync folder in Cloud Sync settings.") }
        scoped = parent.startAccessingSecurityScopedResource()
        guard scoped else { throw SyncProblem("Choose your sync folder again in Cloud Sync settings.") }
    }

    init(directory: URL) { parent = directory; scoped = false }
    deinit { if scoped { parent.stopAccessingSecurityScopedResource() } }

    private func coordinate<T>(_ url: URL, writing options: NSFileCoordinator.WritingOptions? = nil,
                               access: (URL) throws -> T) throws -> T {
        try Task.checkCancellation()
        var error: NSError?
        var result: Result<T, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        if let options {
            coordinator.coordinate(writingItemAt: url, options: options, error: &error) { location in result = Result { try access(location) } }
        } else {
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { location in result = Result { try access(location) } }
        }
        if let error { throw error }
        guard let result else { throw SyncProblem("The Files provider could not open the sync folder.") }
        return try result.get()
    }

    func list() async throws -> [CloudObject] {
        if !fm.fileExists(atPath: root.path) {
            try coordinate(root, writing: .forMerging) { try fm.createDirectory(at: $0, withIntermediateDirectories: true) }
        }
        return try coordinate(root) { url in
            guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                throw SyncProblem("Choose a sync folder without a symbolic link.")
            }
            // Files at the top (format 1, Read me.txt), and everything inside format 2's folders, as paths with "/".
            var objects: [CloudObject] = []
            func walk(_ folder: URL, prefix: String, depth: Int) throws {
                for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey], options: []) {
                    let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
                    guard values.isSymbolicLink != true else { continue }
                    var name = file.lastPathComponent
                    if values.isDirectory == true {
                        let inside = prefix.isEmpty ? ([SyncLayout.devices, SyncLayout.games, SyncLayout.saves] + SyncExtraKind.allCases.map(\.syncFolder)).contains(name) : !name.hasPrefix(".")
                        if inside, depth < 8 { try walk(file, prefix: prefix + name + "/", depth: depth + 1) }
                        continue
                    }
                    // Evicted iCloud Drive documents can be listed as .<name>.icloud.
                    if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
                    guard !name.hasPrefix(".upload-") else { continue }
                    objects.append(CloudObject(name: prefix + name, id: prefix + name, revision: nil))
                }
            }
            try walk(url, prefix: "", depth: 0)
            return objects
        }
    }

    func move(_ object: CloudObject, to name: String) async throws -> CloudObject? {
        let source = root.appendingPathComponent(object.name), target = root.appendingPathComponent(name)
        try coordinate(target.deletingLastPathComponent(), writing: .forMerging) {
            try fm.createDirectory(at: $0, withIntermediateDirectories: true)
        }
        try coordinate(source, writing: .forMoving) { from in
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: from) } // the same bytes are there already
            else { try fm.moveItem(at: from, to: target) }
        }
        return CloudObject(name: name, id: name, revision: nil)
    }

    func download(_ object: CloudObject, to destination: URL) async throws {
        let file = root.appendingPathComponent(object.name)
        if fm.isUbiquitousItem(at: file) { try fm.startDownloadingUbiquitousItem(at: file) }
        try coordinate(file) { url in
            guard try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
                  !((try url.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink ?? false) else {
                throw SyncProblem("The cloud item is not a regular file.")
            }
            try fm.copyItem(at: url, to: destination)
        }
    }

    func upload(_ file: URL, name: String, replacing object: CloudObject?) async throws -> CloudObject {
        let target = root.appendingPathComponent(name)
        if name.contains("/") {
            try coordinate(target.deletingLastPathComponent(), writing: .forMerging) {
                try fm.createDirectory(at: $0, withIntermediateDirectories: true)
            }
        }
        try coordinate(target, writing: .forReplacing) { url in
            // Stage beside the destination so a full disk or interruption leaves the published file intact.
            let staging = url.deletingLastPathComponent().appendingPathComponent(".upload-" + UUID().uuidString)
            defer { try? fm.removeItem(at: staging) }
            try fm.copyItem(at: file, to: staging)
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: staging) }
            else { try fm.moveItem(at: staging, to: url) }
        }
        return CloudObject(name: name, id: name, revision: nil)
    }

    func remove(_ object: CloudObject) async throws {
        let file = root.appendingPathComponent(object.name)
        try coordinate(file, writing: .forDeleting) {
            try fm.removeItem(at: $0)
        }
    }
}
