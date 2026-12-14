import Foundation

/// Several cores store their saves beside firmware and system files. Select only their card or
/// title-save locations. Each PSP save, for example, can change independently on two devices.
struct ConsoleSave {
    enum Component {
        case literal(String), name, hex(Int), oneOf([String]), extensionOf([String]), vitaTitle, switchSave
        func matches(_ name: String) -> Bool {
            switch self {
            case .literal(let exact): return name == exact
            case .name: return true
            case .hex(let length): return name.utf8.count == length && name.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
            case .oneOf(let names): return names.contains(name.lowercased())
            case .extensionOf(let extensions): return extensions.contains((name as NSString).pathExtension.lowercased())
            case .switchSave: return SwitchSaves.isKey(name)
            case .vitaTitle:
                // The Vita core mounts savedata0: by the TITLE_ID from param.sfo.
                return (1...32).contains(name.utf8.count) && name.utf8.allSatisfy {
                    (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
                }
            }
        }
    }

    let id: String
    let title: String
    let root: String
    let path: [Component]
    let singleFile: Bool

    static let rules = [
        Self(id: "ps2-card", title: "PS2 memory card", root: "System/pcsx2/memcards", path: [.extensionOf(["ps2", "mcd", "bin"])], singleFile: true),
        Self(id: "ps2-folder", title: "PS2 folder card", root: "System/pcsx2/memcards", path: [.name], singleFile: false),
        Self(id: "psp", title: "PSP save", root: "System/PSP/SAVEDATA", path: [.name], singleFile: false),
        Self(id: "vita", title: "Vita save", root: "System/VitaSaves", path: [.vitaTitle], singleFile: false),
        // The Wii U core keeps its console storage in mlc01 inside its data folder (checked on the iPhone 18 Pro,
        // 28 Nov 2026: Super Mario 3D World's save is at WiiU/mlc/mlc01/usr/save/00050000/10145c00).
        Self(id: "wiiu", title: "Wii U save", root: "WiiU/mlc/mlc01/usr/save", path: [.oneOf(["00050000", "00050002", "0005000c", "0005000e"]), .hex(8)], singleFile: false),
        Self(id: "gc-card", title: "GameCube memory card", root: "System/User/GC", path: [.extensionOf(["raw", "gcp"])], singleFile: true),
        Self(id: "gc-gci", title: "GameCube save", root: "System/User/GC", path: [.name, .name, .extensionOf(["gci"])], singleFile: true),
        Self(id: "wii", title: "Wii save", root: "System/User/Wii/title", path: [.oneOf(["00010000", "00010001", "00010004", "00010005"]), .hex(8), .literal("data")], singleFile: false),
        // Dolphin keeps the characters referenced by game saves in one shared NAND file.
        Self(id: "wii-miis", title: "Wii Mii characters", root: "System/User/Wii/shared2/menu/FaceLib", path: [.literal("RFL_DB.dat")], singleFile: true),
        // Switch saves are matched by the game that owns them, not by their folder number, which each device hands
        // out in its own order (SwitchSaves).
        Self(id: "switch", title: "Switch save", root: SwitchSaves.root, path: [.switchSave], singleFile: false),
        Self(id: "3ds-extdata", title: "Nintendo 3DS extra data", root: "System/Azahar/sdmc/Nintendo 3DS",
             path: [.hex(32), .hex(32), .literal("extdata"), .hex(8), .hex(8)], singleFile: false),
        // Old iPhone games: touchHLE keeps each game's Documents and preferences in TouchHLE/Saves/<bundle id>, so the
        // slot is "iphoneos-save/<bundle id>" on every device, whatever the .ipa is called.
        Self(id: "iphoneos-save", title: "iPhone OS save", root: "TouchHLE/Saves", path: [.name], singleFile: false),
        Self(id: "3ds", title: "Nintendo 3DS save", root: "System/Azahar/sdmc/Nintendo 3DS",
             path: [.hex(32), .hex(32), .literal("title"), .oneOf(["00040000", "00040002", "0004000e"]), .hex(8), .literal("data")], singleFile: false)
    ]

    /// Catalog slots belong to the ROM fingerprint. Resolve the receiving device's local library
    /// UUID only when reading or writing the corresponding files.
    static func gameRules(for gameID: UUID? = nil) -> [Self] {
        let id = gameID?.uuidString ?? ""
        let cards = "GameSystems/" + id + "/pcsx2/memcards"
        return [
            Self(id: "game-ps2-card", title: "PS2 memory card", root: cards, path: [.extensionOf(["ps2", "mcd", "bin"])], singleFile: true),
            Self(id: "game-ps2-folder", title: "PS2 folder card", root: cards, path: [.name], singleFile: false),
            Self(id: "dc-vmu", title: "Dreamcast VMU", root: "MemoryCards/Dreamcast/" + id, path: [.extensionOf(["bin"])], singleFile: true),
            // The Saturn cores' own save files: Yabause's backup RAM (.srm), Beetle's cartridge memory (.bcr) and clock (.smpc).
            Self(id: "saturn-save", title: "Saturn save", root: "MemoryCards/Saturn/" + id, path: [.name], singleFile: true),
            // clownmdemu's Mega CD backup RAM (.brm, and .wp.brm for the RAM cartridge).
            Self(id: "segacd-save", title: "Sega CD save", root: "MemoryCards/SegaCD/" + id, path: [.extensionOf(["brm"])], singleFile: true),
            // Beetle NeoPop's copy of the cartridge flash, and Handy's of the cartridge EEPROM.
            Self(id: "ngp-save", title: "Neo Geo Pocket save", root: "MemoryCards/NeoGeoPocket/" + id, path: [.extensionOf(["flash"])], singleFile: true),
            Self(id: "lynx-save", title: "Lynx save", root: "MemoryCards/Lynx/" + id, path: [.extensionOf(["eeprom"])], singleFile: true),
            // Geolith's MVS backup RAM (.nv), cartridge RAM (.srm), memory card (.mcr) and Neo Geo CD backup RAM (.brm).
            Self(id: "neogeo-save", title: "Neo Geo save", root: "MemoryCards/NeoGeo/" + id, path: [.extensionOf(["nv", "srm", "mcr", "brm"])], singleFile: true),
            // PokeMini's copy of the console's EEPROM.
            Self(id: "pokemini-save", title: "Pokémon Mini save", root: "MemoryCards/PokemonMini/" + id, path: [.extensionOf(["eep"])], singleFile: true),
            // MARK: Home computers
            // blueMSX's cartridge SRAM; the C64's own copies of its disks, which games save to (Computers.c64WorkingCopy);
            // PUAE's redirected floppy writes; DOSBox Pure's save of the game's changed files (.pure.zip).
            Self(id: "msx-save", title: "MSX save", root: "MemoryCards/MSX/" + id, path: [.name], singleFile: true),
            Self(id: "c64-disk", title: "Commodore 64 disk", root: "MemoryCards/C64/" + id + "/Disks",
                 path: [.extensionOf(["d64", "d71", "d81", "g64", "x64"])], singleFile: true),
            Self(id: "amiga-save", title: "Amiga disk save", root: "MemoryCards/Amiga/" + id, path: [.extensionOf(["adf"])], singleFile: true),
            Self(id: "dos-save", title: "DOS save", root: "MemoryCards/DOS/" + id, path: [.extensionOf(["zip"])], singleFile: true),
            // MARK: Game engines
            // Each engine's own save files (Engines.saveFolder): ScummVM's (monkey.s01), PrBoom's and TyrQuake's in a
            // folder named after the WAD or game folder (doom2/prbmsav0.dsg, id1/s0.sav), ECWolf's and NXEngine's
            // (profile.dat). EasyRPG Player saves beside the game in its library folder (Save01.lsd).
            Self(id: "scummvm-save", title: "ScummVM save", root: "MemoryCards/ScummVM/" + id, path: [.name], singleFile: true),
            Self(id: "doom-save", title: "Doom save", root: "MemoryCards/Doom/" + id, path: [.name, .name], singleFile: true),
            Self(id: "quake-save", title: "Quake save", root: "MemoryCards/Quake/" + id, path: [.name, .name], singleFile: true),
            Self(id: "wolf3d-save", title: "Wolfenstein 3D save", root: "MemoryCards/Wolf3D/" + id, path: [.name], singleFile: true),
            Self(id: "cavestory-save", title: "Cave Story save", root: "MemoryCards/CaveStory/" + id, path: [.name], singleFile: true),
            // The second set: each game's own copies of its disks, which games save to (Computers.launchFile).
            Self(id: "vic20-disk", title: "VIC-20 disk", root: "MemoryCards/VIC20/" + id + "/Disks",
                 path: [.extensionOf(["d64", "d71", "d81", "g64", "x64"])], singleFile: true),
            Self(id: "c128-disk", title: "Commodore 128 disk", root: "MemoryCards/C128/" + id + "/Disks",
                 path: [.extensionOf(["d64", "d71", "d81", "g64", "x64"])], singleFile: true),
            Self(id: "plus4-disk", title: "Plus/4 disk", root: "MemoryCards/Plus4/" + id + "/Disks",
                 path: [.extensionOf(["d64", "d71", "d81", "g64", "x64"])], singleFile: true),
            Self(id: "pet-disk", title: "PET disk", root: "MemoryCards/PET/" + id + "/Disks",
                 path: [.extensionOf(["d64", "d80", "d82", "g64"])], singleFile: true),
            Self(id: "cpc-disk", title: "Amstrad CPC disk", root: "MemoryCards/AmstradCPC/" + id + "/Disks",
                 path: [.extensionOf(["dsk"])], singleFile: true),
            Self(id: "appleii-disk", title: "Apple II disk", root: "MemoryCards/AppleII/" + id + "/Disks",
                 path: [.extensionOf(["dsk", "do", "po", "nib", "woz", "2mg", "2img", "hdv"])], singleFile: true),
            Self(id: "atari8bit-disk", title: "Atari 8-bit disk", root: "MemoryCards/Atari8bit/" + id + "/Disks",
                 path: [.extensionOf(["atr", "xfd", "atx"])], singleFile: true),
            Self(id: "atarist-disk", title: "Atari ST disk", root: "MemoryCards/AtariST/" + id + "/Disks",
                 path: [.extensionOf(["st", "msa", "dim", "stx"])], singleFile: true),
            Self(id: "mac-disk", title: "Macintosh disk", root: "MemoryCards/Mac/" + id + "/Disks",
                 path: [.extensionOf(["dsk", "img", "hvf", "image"])], singleFile: true),
            Self(id: "x1-disk", title: "Sharp X1 disk", root: "MemoryCards/X1/" + id + "/Disks",
                 path: [.extensionOf(["d88", "88d", "2d", "2hd", "hdm", "xdf", "dup", "dx1"])], singleFile: true),
            Self(id: "pc98-disk", title: "PC-98 disk", root: "MemoryCards/PC98/" + id + "/Disks",
                 path: [.extensionOf(["d88", "88d", "d98", "98d", "fdi", "xdf", "hdm", "dup", "2hd", "nfd", "fdd", "hdi", "nhd", "thd", "hdd"])], singleFile: true),
            // The third batch's engines' own files: Vircon32's memory card, fake-08's cart data, Uzebox EEPROM and the like.
            Self(id: "more-save", title: "Game save", root: "MemoryCards/More/" + id, path: [.name], singleFile: true),
        ]
    }

    static func location(_ slot: String, in rules: [Self] = rules) -> (rule: Self, relative: String)? {
        guard SyncedGame.safePath(slot) else { return nil }
        let parts = slot.components(separatedBy: "/")
        guard let rule = rules.first(where: { $0.id == parts[0] }), parts.count == rule.path.count + 1,
              zip(rule.path, parts.dropFirst()).allSatisfy({ $0.matches($1) }) else { return nil }
        return (rule, parts.dropFirst().joined(separator: "/"))
    }

    func enumerate(in support: URL, visit: (String, URL) throws -> Void) throws {
        if id == "switch" {
            for (key, folder) in try SwitchSaves.folders(in: support) {
                try visit(id + "/" + key, folder.appendingPathComponent(SwitchSaves.committed, isDirectory: true))
            }
            return
        }
        let fm = FileManager.default
        func walk(_ folder: URL, depth: Int, relative: String) throws {
            try Task.checkCancellation()
            guard fm.fileExists(atPath: folder.path) else { return }
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
            guard try folder.resourceValues(forKeys: keys).isSymbolicLink != true else { throw SyncProblem("A console save folder is a symbolic link.") }
            let children = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
            for child in children where path[depth].matches(child.lastPathComponent) {
                let suffix = relative + "/" + child.lastPathComponent
                let values = try child.resourceValues(forKeys: keys)
                guard values.isSymbolicLink != true, SyncedGame.safePath(suffix) else { throw SyncProblem("Invalid console save path.") }
                if depth + 1 == path.count {
                    if singleFile ? values.isRegularFile == true : values.isDirectory == true { try visit(suffix, child) }
                } else if values.isDirectory == true { try walk(child, depth: depth + 1, relative: suffix) }
            }
        }
        try walk(support.appendingPathComponent(root), depth: 0, relative: id)
    }
}
