import Foundation

/// Besides games and saves, the files a new device needs to play straight away: the player's own BIOS, firmware and
/// keys (only files they added in Settings › System files), HD texture packs and manuals. Each device lists what it
/// has in its catalog's `extras`; a device gets each file it doesn't have, and nothing is ever overwritten or removed
/// on a device by sync. Settings › Cloud Sync has a switch per kind (texture packs off at first: they can be large).
enum SyncExtraKind: String, Codable, CaseIterable {
    case bios, textures, manuals

    /// The folder in the sync folder (SyncLayout).
    var syncFolder: String {
        switch self {
        case .bios: "BIOS"
        case .textures: "Texture packs"
        case .manuals: "Manuals"
        }
    }

    var settingKey: String { "cloudSync.extras." + rawValue }
    var defaultOn: Bool { self != .textures }

    var isOn: Bool {
        UserDefaults.standard.object(forKey: settingKey) == nil ? defaultOn : UserDefaults.standard.bool(forKey: settingKey)
    }

    var title: String {
        switch self {
        case .bios: "BIOS and system files"
        case .textures: "HD texture packs"
        case .manuals: "Manuals"
        }
    }

    /// Where the files are on this device; entries are paths relative to it.
    var localRoot: URL {
        switch self {
        case .bios: SystemFile.system
        case .textures: TexturePacks.filesFolder
        case .manuals: ManualFolder.url
        }
    }

    /// Switch files travel with the BIOS under "Switch/", in the layout Ryujinx and MeloNX share, so the PC can put them
    /// straight into its Ryujinx folder: system/prod.keys, system/title.keys, and the installed firmware's
    /// bis/system/Contents/registered/<id>.nca/00. Only the player's own installed files; no caches, saves or shaders.
    static let switchPrefix = "Switch/"
    static let firmwarePrefix = "Switch/bis/system/Contents/registered/"
    static let switchKeys = ["Switch/system/prod.keys", "Switch/system/title.keys"]

    static func isSwitchFirmware(_ path: String) -> Bool {
        guard path.hasPrefix(firmwarePrefix) else { return false }
        let parts = path.dropFirst(firmwarePrefix.count).split(separator: "/", omittingEmptySubsequences: false)
        guard let name = parts.first, name.hasSuffix(".nca"), name.count > 4 else { return false }
        return parts.count == 1 || (parts.count == 2 && parts[1] == "00")
    }

    /// Where a path of this kind is on this device.
    func localURL(_ path: String) -> URL {
        if self == .bios, path.hasPrefix(Self.switchPrefix) {
            return SwitchCore.dataDirectory.resolvingSymlinksInPath().appendingPathComponent(String(path.dropFirst(Self.switchPrefix.count)))
        }
        return localRoot.resolvingSymlinksInPath().appendingPathComponent(path)
    }

    /// Whether a path under `localRoot` belongs to this kind. BIOS: only the files Settings › System files recognises
    /// at the top of the System folder, and the few folders that hold only the player's own files; never what the
    /// cores write there themselves.
    ///
    /// `installed`: for BIOS, the names Settings › System files shows as installed (`installedBIOSNames`), when this
    /// device lists its own files; nil when a file from another device is checked before it is put in place, where
    /// any plain name at the top of the System folder is taken (it is never written over an existing file).
    func includes(_ path: String, installed: Set<String>? = nil) -> Bool {
        guard SyncedGame.safePath(path) else { return false }
        switch self {
        case .bios:
            if !path.contains("/") { return installed?.contains(path) ?? true }
            if Self.switchKeys.contains(path) || Self.isSwitchFirmware(path) { return true }
            return path.hasPrefix("pcsx2/bios/") && !path.dropFirst("pcsx2/bios/".count).contains("/")
                || ["Azahar/sysdata/aes_keys.txt", "Azahar/sysdata/seeddb.bin", "vita/vita_keys.txt"].contains(path)
        case .textures:
            return path.contains("/") // packs live in console folders; the folder's own read-me stays local
        case .manuals:
            return true
        }
    }

    /// This device's files of this kind, by path relative to the kind's folder. Links aren't followed, except the kind's
    /// own folder.
    func files() throws -> [(path: String, url: URL)] {
        let fm = FileManager.default
        var files: [(path: String, url: URL)] = []
        let root = localRoot.resolvingSymlinksInPath()
        let installed = self == .bios ? Self.installedBIOSNames() : nil
        func walk(_ directory: URL, prefix: String, depth: Int) throws {
            try Task.checkCancellation()
            guard depth < 8, let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey],
                                                                     options: [.skipsHiddenFiles]) else { return }
            for url in items {
                let name = prefix + url.lastPathComponent
                guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), values.isSymbolicLink != true else { continue }
                if values.isDirectory == true { try walk(url, prefix: name + "/", depth: depth + 1) }
                else if includes(name, installed: installed) { files.append((name, url)) }
            }
        }
        try walk(root, prefix: "", depth: 0)
        if self == .bios {
            // The Switch's keys and installed firmware, from its own folder.
            for path in Self.switchKeys where fm.fileExists(atPath: localURL(path).path) { files.append((path, localURL(path))) }
            for item in (try? fm.contentsOfDirectory(at: localURL(Self.firmwareGroup), includingPropertiesForKeys: [.isDirectoryKey])) ?? [] {
                let name = item.lastPathComponent
                guard name.hasSuffix(".nca"), !name.hasPrefix(".") else { continue }
                let isFolder = (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                let path = Self.firmwarePrefix + name + (isFolder ? "/00" : "")
                let url = isFolder ? item.appendingPathComponent("00") : item
                if Self.isSwitchFirmware(path), fm.fileExists(atPath: url.path) { files.append((path, url)) }
            }
        }
        return files
    }

    // MARK: Choosing system files

    /// The Switch's firmware is hundreds of files that only work together: one thing to choose, sent and taken whole.
    static let firmwareGroup = String(firmwarePrefix.dropLast())
    /// What a system file is chosen as: itself, or the firmware it is part of.
    static func group(_ path: String) -> String { isSwitchFirmware(path) ? firmwareGroup : path }
    static func title(_ group: String) -> String { group == firmwareGroup ? "Firmware".localized : (group as NSString).lastPathComponent }

    /// Whether this device has Switch firmware installed.
    static var hasSwitchFirmware: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: SyncExtraKind.bios.localURL(firmwareGroup).path)) ?? []).contains { $0.hasSuffix(".nca") }
    }

    /// The console a system file is for, by its place in the System folder or its name. Nil when neither says.
    static func system(of path: String) -> GameSystem? {
        if let slash = path.firstIndex(of: "/") {
            switch path[..<slash] {
            case "pcsx2": return .ps2
            case "Azahar": return .n3ds
            case "vita": return .vita
            case "Switch": return .nintendoSwitch
            default: return nil
            }
        }
        if let known = BIOSDrop.system(named: path) { return known }
        let name = path.lowercased()
        if let found = nameStarts.first(where: { name.hasPrefix($0.0) }) { return found.1 }
        return [".zip", ".7z", ".chd"].contains(where: name.hasSuffix) ? .arcade : nil
    }

    /// The start of a file's name, in small letters, for names BIOSDrop doesn't know. The first that fits counts.
    private static let nameStarts: [(String, GameSystem)] = [
        ("scph", .ps1), ("syscard", .pcEngine), ("gexpress", .pcEngine), ("dc_", .dreamcast), ("aes.", .neoGeo), ("neogeo.", .neoGeo),
        ("neocd", .neoGeoCD), ("naomi", .naomi), ("hod2bios", .naomi), ("f355", .naomi), ("airlbios", .naomi), ("awbios", .atomiswave),
        ("msx", .msx), ("kick", .amiga), ("cdi", .cdi), ("ti83", .ti83), ("pcfx", .pcfx),
    ]

    /// Names Settings › System files shows as installed, at the top of the System folder.
    static func installedBIOSNames() -> Set<String> {
        Set(SystemFile.allCases.flatMap(\.installed)).filter { !$0.contains("/") }
    }
}

/// The system files the player chose one by one, as `SyncExtraKind.group` names them.
struct SyncFileChoice {
    /// Sent from this device. Nil: every one it has.
    var send: Set<String>?
    /// Taken from the other devices.
    var get: Set<String>
    /// What the player sent on purpose: games by ID, system files as in `send`.
    var sentGames: Set<UUID> = []
    var sentFiles: Set<String> = []
    /// With "BIOS and system files" on, every system file the other devices put in the folder comes here by itself (the
    /// owner's rule: they travel with every sync), except those the player took back, until picked again.
    var getsAll = false
    var declined: Set<String> = []
}

/// A system file on this device, for choosing what is sent.
struct SyncLocalFile: Identifiable, Hashable {
    let id: String
    let size: Int64
    var title: String { SyncExtraKind.title(id) }
    var system: GameSystem? { SyncExtraKind.system(of: id) }

    /// Reads folders: call off the main thread.
    static func all() -> [SyncLocalFile] {
        var sizes: [String: Int64] = [:]
        for file in (try? SyncExtraKind.bios.files()) ?? [] {
            let size = (try? file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            sizes[SyncExtraKind.group(file.path), default: 0] += Int64(size)
        }
        return sizes.map { SyncLocalFile(id: $0.key, size: $0.value) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

/// What one device has of each kind: path (relative to the kind's local folder, "/" separated) -> blob.
struct SyncExtras: Codable, Equatable {
    var bios: [String: SyncBlob] = [:]
    var textures: [String: SyncBlob] = [:]
    var manuals: [String: SyncBlob] = [:]

    init() {}

    /// A kind another device leaves out (Kestrel Lab on Windows lists only BIOS) reads as empty, never as an unreadable catalog.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bios = try container.decodeIfPresent([String: SyncBlob].self, forKey: .bios) ?? [:]
        textures = try container.decodeIfPresent([String: SyncBlob].self, forKey: .textures) ?? [:]
        manuals = try container.decodeIfPresent([String: SyncBlob].self, forKey: .manuals) ?? [:]
    }

    subscript(kind: SyncExtraKind) -> [String: SyncBlob] {
        get {
            switch kind {
            case .bios: bios
            case .textures: textures
            case .manuals: manuals
            }
        }
        set {
            switch kind {
            case .bios: bios = newValue
            case .textures: textures = newValue
            case .manuals: manuals = newValue
            }
        }
    }

    var isEmpty: Bool { bios.isEmpty && textures.isEmpty && manuals.isEmpty }
    var hashes: Set<String> { Set(SyncExtraKind.allCases.flatMap { self[$0].values.map(\.hash) }) }

    var valid: Bool {
        SyncExtraKind.allCases.allSatisfy { kind in
            self[kind].allSatisfy { SyncedGame.safePath($0.key) && $0.value.valid } && SyncBlob.validTotal(self[kind].values)
        }
    }
}
