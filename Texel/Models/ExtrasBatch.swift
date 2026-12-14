import SwiftUI

// MARK: The extras batch
//
// Systems added together from libretro cores with free-software licences: seven home computers (FM Towns, BBC Micro,
// Commander X16, IBM PC/XT, Philips P2000T, Elektronika BK and Enterprise), Epoch's Cassette Vision, the TI-83, DICE's
// discrete-logic arcade games, Doom 3, Quake II, a shelf of free games built into their engines, and game music. Every
// switch elsewhere lists these cases in one arm and asks here. The cores are built by Tools/build_core_extras5.sh
// (cores/extras-5).
//
// Nothing copyrighted ships: the computers' ROMs, the TI-83's ROM and the games' data are the player's own (System
// files). The BBC Micro, P2000T and Enterprise cores are built with their embedded ROMs taken out; VirtualXT without its
// bundled FreeDOS disk.

extension GameSystem {
    /// The computers of the batch: also in `secondComputers`, so they share the computers' keyboard, ROM cards and
    /// System files rows (`Computers.extrasROMs`).
    static let extrasComputers: Set<GameSystem> = [.fmTowns, .bbcMicro, .commanderX16, .pcXT, .p2000t, .bk, .enterprise]
    /// The consoles of the batch, placed in the tabs by release (`extrasFollows`).
    static let extrasConsoles: Set<GameSystem> = [.cassetteVision, .ti83, .dice]
    /// Doom 3 and Quake II, the free games and game music: with the game engines, after everything else.
    static let extrasEngines: Set<GameSystem> = [.doom3, .quake2, .freeGames, .gameMusic, .iphoneOS]
    static let extrasBatch: Set<GameSystem> = extrasComputers.union(extrasConsoles).union(extrasEngines)

    /// Engines that keep no save states: PD777, VirtualXT, vitaQuake II, DICE, Game Music Emu, and Jump 'n Bump and
    /// Craft among the free games. Doom 3's are too large to keep; it saves in its own menu.
    static let extrasWithoutStates: Set<GameSystem> = [.cassetteVision, .pcXT, .doom3, .quake2, .dice, .freeGames, .gameMusic, .iphoneOS]

    /// The computers' hues: the reds past the consoles' rose, and the amber past the first computers.
    static let extrasComputerHues: [GameSystem: Double] = [
        .p2000t: 0.962, .bbcMicro: 0.972, .bk: 0.982, .enterprise: 0.992, .pcXT: 0.30, .fmTowns: 0.312, .commanderX16: 0.324,
    ]
    /// Muted, as the other engines.
    static let extrasEngineHues: [GameSystem: Double] = [.doom3: 0.03, .quake2: 0.2, .freeGames: 0.33, .gameMusic: 0.88, .iphoneOS: 0.58]

    /// The console or computer each one follows in the tabs, by release. Nil puts it first. Applied in order.
    private static let extrasFollows: [(GameSystem, follows: GameSystem?)] = [
        (.dice, nil),                         // Pong and the other discrete-logic games, 1972 onward
        (.cassetteVision, .creatiVision),     // 1981
        (.ti83, .n64),                        // 1996
        (.p2000t, .pet),                      // 1980
        (.bbcMicro, .appleII),                // 1981
        (.pcXT, .bbcMicro),                   // 1983 (the XT)
        (.bk, .atari8bit),                    // 1985
        (.enterprise, .zxSpectrum),           // 1985
        (.fmTowns, .pc98),                    // 1989
        (.commanderX16, .atariST),            // 2019
    ]

    /// The consoles and computers the tabs place by hand (the engines stay at the end, where `allCases` has them).
    static let extrasPlaced: Set<GameSystem> = extrasComputers.union(extrasConsoles)

    static func placeExtras(in order: inout [GameSystem]) {
        for (system, follows) in extrasFollows {
            let index = follows.flatMap { order.firstIndex(of: $0).map { $0 + 1 } } ?? 0
            order.insert(system, at: min(index, order.count))
        }
    }

    /// The consoles' places on the arc, between the consoles around them, so no other colour moves.
    static func placeExtrasHues(_ result: inout [GameSystem: Double]) {
        if let first = result[.atari2600] { result[.dice] = first - 0.5 }
        if let low = result[.atari2600], let high = result[.nes] { result[.cassetteVision] = low + (high - low) * 0.625 }
        if let low = result[.n64], let high = result[.saturn] { result[.ti83] = low + (high - low) * 0.5 }
    }

    var extrasName: String {
        switch self {
        case .fmTowns: "FM Towns"
        case .bbcMicro: "BBC Micro"
        case .commanderX16: "Commander X16"
        case .pcXT: "IBM PC/XT"
        case .p2000t: "Philips P2000T"
        case .bk: "Elektronika BK"
        case .enterprise: "Enterprise"
        case .cassetteVision: "Cassette Vision"
        case .ti83: "TI-83"
        case .dice: "Discrete Arcade"
        case .doom3: "Doom 3"
        case .quake2: "Quake II"
        case .freeGames: "Free Games"
        case .gameMusic: "Game Music"
        case .iphoneOS: "iPhone OS"
        default: rawValue
        }
    }

    var extrasTag: String {
        switch self {
        case .fmTowns: "TOWNS"
        case .bbcMicro: "BBC"
        case .commanderX16: "X16"
        case .pcXT: "XT"
        case .p2000t: "P2000"
        case .bk: "BK"
        case .enterprise: "EP"
        case .cassetteVision: "CV"
        case .ti83: "TI-83"
        case .dice: "DICE"
        case .doom3: "D3"
        case .quake2: "Q2"
        case .freeGames: "FREE"
        case .gameMusic: "MUSIC"
        case .iphoneOS: "IOS"
        default: rawValue.uppercased()
        }
    }

    var extrasBoxAspect: CGFloat {
        switch self {
        // Music comes as albums; the rest in upright boxes.
        case .gameMusic: 1.0
        case .ti83: 0.78
        case .iphoneOS: 0.6
        default: 0.71
        }
    }

    /// The picture for screenshot mode: width, height, aspect, colour levels and the game's size in MB.
    var extrasPicture: (width: Int, height: Int, aspect: Double, colorLevels: Int, sizeMB: Double) {
        switch self {
        case .fmTowns: (640, 480, 4.0 / 3, 0, 600)
        case .bbcMicro: (640, 512, 4.0 / 3, 8, 0.2)
        case .commanderX16: (640, 480, 4.0 / 3, 0, 1)
        case .pcXT: (640, 200, 4.0 / 3, 16, 1.4)
        case .p2000t: (480, 288, 4.0 / 3, 8, 0.05)
        case .bk: (512, 256, 4.0 / 3, 4, 0.03)
        case .enterprise: (768, 576, 4.0 / 3, 0, 0.1)
        case .cassetteVision: (375, 240, 4.0 / 3, 8, 0.01)
        case .ti83: (96, 64, 1.5, 2, 0.01)
        case .dice: (640, 480, 4.0 / 3, 2, 0)
        case .doom3: (640, 480, 4.0 / 3, 0, 1500)
        case .quake2: (640, 480, 4.0 / 3, 0, 400)
        case .freeGames: (320, 200, 4.0 / 3, 0, 1)
        case .iphoneOS: (320, 480, 2.0 / 3, 0, 20)
        default: (320, 240, 4.0 / 3, 0, 5)
        }
    }

    /// The libretro thumbnail collections that cover these systems; nil for those it has none for.
    var extrasCoverRepository: String? {
        switch self {
        case .fmTowns: "Fujitsu_-_FM_Towns"
        case .bbcMicro: "Acorn_-_BBC_Micro"
        case .bk: "Elektronika_-_BK-0010-BK-0011M"
        case .enterprise: "Enterprise_-_128"
        case .p2000t: "Philips_-_P2000T"
        case .quake2: "Quake_II"
        default: nil
        }
    }

    var extrasOriginalName: String {
        switch self {
        case .fmTowns: "Towns Grey"
        case .bbcMicro: "Acorn Beige"
        case .commanderX16: "X16 Purple"
        case .pcXT: "IBM Beige"
        case .p2000t: "Philips Grey"
        case .bk: "BK Black"
        case .enterprise: "Enterprise Black"
        case .cassetteVision: "Epoch Red"
        case .ti83: "Calculator Grey"
        case .dice: "Control Panel"
        default: "Twin-Stick Black"
        }
    }

    /// What each pad button does, from each core's own input code.
    var extrasPadButtons: [(button: RetroPad, name: String)] {
        switch self {
        // Geartowns: the FM Towns pad's A and B, Run and Select.
        case .fmTowns: [(.a, "A"), (.b, "B"), (.start, "Run"), (.select, "Select")]
        // b2: the joystick's fire button; the rest type the keys most games start with.
        case .bbcMicro: [(.b, "Fire"), (.a, "Space"), (.start, "Return"), (.select, "Shift + Break (boot the disc)")]
        // x16emu: the SNES pad the X16 reads.
        case .commanderX16: [(.b, "B"), (.a, "A"), (.y, "Y"), (.x, "X"), (.l, "L"), (.r, "R"), (.select, "Select"), (.start, "Start")]
        // VirtualXT: a PC joystick's two buttons.
        case .pcXT: [(.b, "Button 1"), (.a, "Button 2")]
        // M2000: the cursor keys and Space.
        case .p2000t: [(.b, "Space"), (.start, "Return")]
        // The BK's joystick.
        case .bk: [(.b, "Fire"), (.a, "Fire 2")]
        // ep128emu: the Enterprise's joystick fire button.
        case .enterprise: [(.b, "Fire"), (.a, "Space"), (.start, "Return")]
        // PD777: the Cassette Vision's two knobs' buttons and its console switches.
        case .cassetteVision: [(.b, "Button 1"), (.a, "Button 2"), (.select, "Game select"), (.start, "Start")]
        // Numero: the keys most used, the rest on the calculator's picture.
        case .ti83: [(.a, "2nd"), (.b, "Alpha"), (.x, "Enter"), (.y, "Mode"), (.select, "Clear"), (.start, "On")]
        // DICE: two players' buttons and the coin.
        case .dice: [(.b, "Button 1"), (.a, "Button 2"), (.select, "Coin"), (.start, "Start")]
        // boom3: the twin-stick pad.
        case .doom3: [(.r2, "Fire"), (.l2, "Jump"), (.a, "Use"), (.b, "Crouch"), (.x, "Reload"), (.y, "Flashlight"), (.l, "Previous weapon"),
                      (.r, "Next weapon"), (.select, "PDA"), (.start, "Menu")]
        // vitaQuake II: the twin-stick pad.
        case .quake2: [(.r2, "Fire"), (.l2, "Jump"), (.b, "Crouch"), (.a, "Use item"), (.l, "Previous weapon"), (.r, "Next weapon"),
                       (.select, "Inventory"), (.start, "Menu")]
        // Mr. Boom, Jump 'n Bump, Craft and 2048 each read the pad their own way; these are the common ones.
        case .freeGames: [(.b, "B"), (.a, "A"), (.y, "Y"), (.x, "X"), (.select, "Select"), (.start, "Start")]
        // Game Music Emu: the d-pad changes tracks.
        case .gameMusic: [(.a, "Play / pause"), (.l, "Previous track"), (.r, "Next track")]
        default: []
        }
    }
}

extension LibretroCore.Kind {
    /// The extras batch's engines, by system. Quake II's mission packs are separate builds (`quake2Pack`); a free game is
    /// chosen by its launcher file's extension (`FreeGames`).
    static func extras(_ system: GameSystem, file: URL?) -> Self? {
        switch system {
        case .fmTowns: .geartowns
        case .bbcMicro: .b2
        case .commanderX16: .x16emu
        case .pcXT: .virtualxt
        case .p2000t: .m2000
        case .bk: .bk
        case .enterprise: .ep128emu
        case .cassetteVision: .pd777
        case .ti83: .numero
        case .dice: .dice
        case .doom3: .boom3
        case .quake2: .vitaquake2
        case .freeGames: FreeGames.kind(for: file)
        case .gameMusic: .gme
        default: nil
        }
    }

    /// The computers' cores: in `isSecondComputer`, so they get the keyboard, disk control and ROM checks.
    static let extrasComputers: Set<Self> = [.geartowns, .b2, .x16emu, .virtualxt, .m2000, .bk, .ep128emu]
    /// Doom 3 and Quake II: in `isEngine`, so each game opens from its folder and keeps its saves in one of its own.
    static let extrasEngines: Set<Self> = [.boom3, .vitaquake2, .vitaquake2Rogue, .vitaquake2Xatrix, .vitaquake2Zaero]
    /// Cores of the batch that open the file themselves (`need_fullpath`) and aren't computers or engines.
    static let extrasFullPath: Set<Self> = [.pd777, .dice, .gme]
    /// A computer whose core reads the game from memory (`need_fullpath` false): the BK.
    static let extrasInMemory: Set<Self> = [.bk]
    /// Cores that write their own files (Craft's world, Numero's calculator state, Mr. Boom's and 2048's scores) beside
    /// the game: each game gets a folder of its own (MemoryCards/More).
    static let extrasSaveFolder: Set<Self> = [.pd777, .numero, .dice, .mrboom, .jumpnbump, .craft, .game2048, .gme]

    /// Quake II or the mission pack the player chose for this game (Game settings › Model).
    static func quake2Pack(_ model: String?) -> Self {
        switch model {
        case "xatrix": .vitaquake2Xatrix
        case "rogue": .vitaquake2Rogue
        case "zaero": .vitaquake2Zaero
        default: .vitaquake2
        }
    }
}

// MARK: The computers' ROMs

extension Computers {
    static var geartownsFolder: URL { systemFolder.appendingPathComponent("geartowns", isDirectory: true) }
    static var b2Folder: URL { systemFolder.appendingPathComponent("b2", isDirectory: true) }
    static var x16Folder: URL { systemFolder.appendingPathComponent("x16", isDirectory: true) }
    static var m2000Folder: URL { systemFolder.appendingPathComponent("m2000", isDirectory: true) }
    static var bkFolder: URL { systemFolder.appendingPathComponent("bk", isDirectory: true) }
    static var ep128Folder: URL { systemFolder.appendingPathComponent("ep128emu/roms", isDirectory: true) }

    /// The player's own ROMs each computer of the batch opens, by the core's own names. None of them ships: the BBC
    /// Micro's, P2000T's and Enterprise's cores are built with theirs taken out.
    static func extrasROMs(for system: GameSystem) -> [ROM] {
        switch system {
        case .fmTowns:
            let folder = geartownsFolder
            return [
                ROM(file: "FMT_SYS.ROM", folder: folder, sizes: [262_144], title: "System ROM", hints: ["fmt_sys", "_sys", "sys"]),
                ROM(file: "FMT_DOS.ROM", folder: folder, sizes: [524_288], title: "DOS ROM", hints: ["fmt_dos", "_dos", "dos"]),
                ROM(file: "FMT_FNT.ROM", folder: folder, sizes: [262_144], title: "Font ROM", hints: ["fmt_fnt", "fnt", "font"]),
                ROM(file: "FMT_DIC.ROM", folder: folder, sizes: [524_288], title: "Dictionary ROM", hints: ["fmt_dic", "dic"]),
                ROM(file: "FMT_F20.ROM", folder: folder, sizes: [524_288], title: "20-dot font ROM", hints: ["fmt_f20", "f20"], need: .optional),
            ]
        case .bbcMicro:
            // The Model B with Acorn's 1770 disc interface, b2's default machine. The other models' ROMs are optional.
            let folder = b2Folder
            let master: Set<String> = ["Master 128 (MOS 3.20)"]
            return [
                ROM(file: "os12.rom", folder: folder, sizes: [16384], title: "MOS 1.20", hints: ["os12", "os-1.2", "os1.2", "mos12"]),
                ROM(file: "basic2.rom", folder: folder, sizes: [16384], title: "BASIC II", hints: ["basic2", "basic-2", "basicii"]),
                ROM(file: "dfs226.rom", folder: folder, sizes: [16384], title: "Acorn 1770 DFS", hints: ["dfs226", "dfs-2.26", "1770"]),
                ROM(file: "bpmos.rom", folder: folder, sizes: [16384], title: "B+ MOS", hints: ["bpmos", "b+mos", "bplus"], need: .optional),
                ROM(file: "mos320.rom", folder: folder, sizes: [16384], title: "Master MOS 3.20", hints: ["mos320"], need: .optional, models: master),
            ]
        case .commanderX16:
            return [ROM(file: "rom.bin", folder: x16Folder, sizes: [], title: "KERNAL ROM (rom.bin)", hints: ["rom", "x16"])]
        case .p2000t:
            let folder = m2000Folder
            return [
                ROM(file: "P2000ROM.bin", folder: folder, sizes: [4096], title: "Monitor ROM", hints: ["p2000rom", "monitor"]),
                ROM(file: "BASIC.bin", folder: folder, sizes: [16384], title: "BASIC cartridge", hints: ["basic"]),
            ]
        case .bk:
            // bk-emulator's names. The BK-0010 starts on its monitor with FOCAL, the BK-0010.01 with BASIC; the disk
            // models need the disk controller's ROM, and the BK-0011M its own four.
            let folder = bkFolder
            let bk0010: Set<String> = ["", "BK-0010", "BK-0010.01", "BK-0010.01 + FDD"]
            return [
                ROM(file: "MONIT10.ROM", folder: folder, sizes: [8192], title: "Monitor", hints: ["monit10", "monit"], models: bk0010),
                ROM(file: "FOCAL10.ROM", folder: folder, sizes: [], title: "FOCAL", hints: ["focal10", "focal"], models: ["", "BK-0010"]),
                ROM(file: "BASIC10.ROM", folder: folder, sizes: [], title: "BASIC", hints: ["basic10"], models: ["BK-0010.01"]),
                ROM(file: "DISK_327.ROM", folder: folder, sizes: [4096], title: "Disk controller", hints: ["disk_327", "disk327", "disk"],
                    models: ["BK-0010.01 + FDD", "BK-0011M + FDD"]),
                ROM(file: "B11M_BOS.ROM", folder: folder, sizes: [8192], title: "BK-0011M BOS", hints: ["b11m_bos", "bos"], models: ["BK-0011M + FDD"]),
                ROM(file: "B11M_EXT.ROM", folder: folder, sizes: [8192], title: "BK-0011M extension", hints: ["b11m_ext", "ext"], models: ["BK-0011M + FDD"]),
                ROM(file: "BAS11M_0.ROM", folder: folder, sizes: [16384], title: "BK-0011M BASIC 0", hints: ["bas11m_0"], models: ["BK-0011M + FDD"]),
                ROM(file: "BAS11M_1.ROM", folder: folder, sizes: [8192], title: "BK-0011M BASIC 1", hints: ["bas11m_1"], models: ["BK-0011M + FDD"]),
            ]
        case .enterprise:
            // The Enterprise 128's EXOS 2.1, IS-BASIC 2.1 and EXDOS, ep128emu's names.
            let folder = ep128Folder
            return [
                ROM(file: "exos21.rom", folder: folder, sizes: [32768], title: "EXOS 2.1", hints: ["exos21", "exos"]),
                ROM(file: "basic21.rom", folder: folder, sizes: [16384], title: "IS-BASIC 2.1", hints: ["basic21", "basic"]),
                ROM(file: "exdos13.rom", folder: folder, sizes: [32768], title: "EXDOS 1.3", hints: ["exdos13", "exdos"], need: .disks),
            ]
        default:
            return []
        }
    }

    /// The machine choices of the batch's computers, and Quake II's mission packs.
    static func extrasModelChoices(for system: GameSystem) -> (key: String, models: [(id: String, title: String)])? {
        switch system {
        case .bk:
            return ("bk_model", [("BK-0010", "BK-0010 (FOCAL)"), ("BK-0010.01", "BK-0010.01 (BASIC)"),
                                 ("BK-0010.01 + FDD", "BK-0010.01 with disks"), ("BK-0011M + FDD", "BK-0011M with disks")])
        case .quake2:
            // Not a core option: the choice picks the mission pack's own build (`LibretroCore.Kind.quake2Pack`).
            return (Quake2.packKey, [("baseq2", "Quake II"), ("xatrix", "The Reckoning"), ("rogue", "Ground Zero"), ("zaero", "Zaero")])
        default:
            return nil
        }
    }

    static func extrasSaveName(_ kind: LibretroCore.Kind) -> String? {
        switch kind {
        case .geartowns: "FMTowns"
        case .b2: "BBCMicro"
        case .x16emu: "CommanderX16"
        case .virtualxt: "PCXT"
        case .m2000: "P2000T"
        case .bk: "BK"
        case .ep128emu: "Enterprise"
        default: nil
        }
    }

    /// Disk images the cores write to: each game plays its own copy of them (`launchFile`).
    static func extrasWrittenDisks(_ kind: LibretroCore.Kind) -> Set<String> {
        switch kind {
        case .x16emu: ["img"]
        case .virtualxt: ["img"]
        case .b2: ["ssd", "dsd"]
        case .ep128emu: ["img", "dsk"]
        case .geartowns: ["d77", "d88", "hdm", "xdf", "img", "mfm", "hdd", "h0", "h1"]
        default: []
        }
    }

    static func extrasOptionDefaults(for kind: LibretroCore.Kind) -> [String: String] {
        switch kind {
        // Discs start by themselves.
        case .b2: ["b2_autoboot": "true"]
        default: [:]
        }
    }
}

// MARK: The engines

/// Quake II (vitaQuake II): the base game and its mission packs, each a build of its own that opens the pack's folder
/// beside baseq2.
enum Quake2 {
    /// The Game settings choice of pack. Never a core option the core reads.
    static let packKey = "kestrel_quake2_pack"
    static let packFolders: Set<String> = ["baseq2", "xatrix", "rogue", "zaero"]

    /// The file vitaQuake II opens: a .pak inside the chosen pack's folder, beside baseq2. A pak0.pak imported on its own
    /// is opened through a hidden baseq2 folder of links beside it.
    static func launchURL(for kind: LibretroCore.Kind, file: URL) -> URL {
        let pack = folderName(of: kind)
        let parent = file.deletingLastPathComponent()
        let fm = FileManager.default
        let root: URL
        if packFolders.contains(parent.lastPathComponent.lowercased()) {
            root = parent.deletingLastPathComponent()
        } else {
            // A loose baseq2: lay it out as one.
            root = parent.appendingPathComponent(".kestrel-quake2", isDirectory: true)
            let base = root.appendingPathComponent("baseq2", isDirectory: true)
            do {
                try? fm.removeItem(at: root)
                try fm.createDirectory(at: base, withIntermediateDirectories: true)
                for item in try fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
                    try fm.createSymbolicLink(at: base.appendingPathComponent(item.lastPathComponent), withDestinationURL: item)
                }
            } catch {
                NSLog("texel-emu couldn't lay out the Quake II folder: %@", error.localizedDescription)
                return file
            }
        }
        guard let folder = packFolder(pack, in: root) else { return root.appendingPathComponent("baseq2/" + file.lastPathComponent) }
        let paks = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "pak" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        return paks.first ?? folder.appendingPathComponent("pak0.pak")
    }

    static func folderName(of kind: LibretroCore.Kind) -> String {
        switch kind {
        case .vitaquake2Xatrix: "xatrix"
        case .vitaquake2Rogue: "rogue"
        case .vitaquake2Zaero: "zaero"
        default: "baseq2"
        }
    }

    /// The pack's folder in the game's folder, whatever its case.
    static func packFolder(_ name: String, in root: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return items.first { $0.lastPathComponent.lowercased() == name }
    }

    /// Quake II's packs hold pics/ and players/; Quake's hold gfx/. Both open with "PACK".
    static func isQuake2Pak(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 12), header.count == 12, header.prefix(4).elementsEqual("PACK".utf8) else { return false }
        let bytes = [UInt8](header)
        var offset: UInt64 = 0
        var length = 0
        for shift in 0..<4 {
            offset |= UInt64(bytes[4 + shift]) << UInt64(8 * shift)
            length |= Int(bytes[8 + shift]) << (8 * shift)
        }
        guard length > 0, (try? handle.seek(toOffset: offset)) != nil,
              let directory = try? handle.read(upToCount: min(length, 64 * 512)) else { return false }
        let entries = [UInt8](directory)
        var index = 0
        while index + 64 <= entries.count {
            let field = entries[index..<(index + 56)]
            let name = String(decoding: field.prefix(while: { $0 != 0 }), as: UTF8.self).lowercased()
            if name.hasPrefix("pics/") || name.hasPrefix("players/") || name.hasPrefix("env/") { return true }
            index += 64
        }
        return false
    }
}

/// The free games built into their engines: Mr. Boom (MIT), Jump 'n Bump (GPL), Craft (MIT) and 2048 (Unlicense). Each
/// is a small launcher file in the library; Add the free games (Adding games) makes them. Jump 'n Bump's launcher is
/// its own data file, jumpbump.dat, shipped in its engine's framework.
enum FreeGames {
    static let games: [(title: String, ext: String, kind: LibretroCore.Kind)] = [
        ("Mr. Boom", "mrboom", .mrboom), ("Jump 'n Bump", "jnb", .jumpnbump), ("Craft", "craft", .craft), ("2048", "2048", .game2048),
    ]
    static var extensions: Set<String> { Set(games.map(\.ext)) }

    static func kind(for file: URL?) -> LibretroCore.Kind? {
        let ext = file?.pathExtension.lowercased() ?? ""
        return games.first { $0.ext == ext }?.kind ?? .mrboom
    }

    private static func framework(_ kind: LibretroCore.Kind) -> URL {
        URL(fileURLWithPath: Bundle.main.privateFrameworksPath ?? "").appendingPathComponent(kind.rawValue + ".framework", isDirectory: true)
    }

    /// Writes the launchers (and DICE's games that need no ROM) to a temporary folder, for the importer.
    static func launchers() -> [URL] {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("kestrel-free-games", isDirectory: true)
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var urls: [URL] = []
        for game in games {
            let url = folder.appendingPathComponent(game.title + "." + game.ext)
            let data: Data?
            if game.kind == .jumpnbump {
                data = try? Data(contentsOf: framework(.jumpnbump).appendingPathComponent("jumpbump.dat"))
            } else {
                data = Data("Kestrel Lab: \(game.title) is built into its engine.\n".utf8)
            }
            guard let data, (try? data.write(to: url)) != nil else { continue }
            urls.append(url)
        }
        // DICE's discrete-logic games that have no ROM: launchers named as DICE knows them (pong.dmy).
        let dice = framework(.dice).appendingPathComponent("launchers", isDirectory: true)
        for launcher in (try? fm.contentsOfDirectory(at: dice, includingPropertiesForKeys: nil)) ?? [] where launcher.pathExtension == "dmy" {
            let copy = folder.appendingPathComponent(launcher.lastPathComponent)
            if (try? fm.copyItem(at: launcher, to: copy)) != nil { urls.append(copy) }
        }
        return urls
    }
}

extension Engines {
    static func extrasSaveName(_ kind: LibretroCore.Kind) -> String? {
        switch kind {
        case .boom3: "Doom3"
        case .vitaquake2, .vitaquake2Rogue, .vitaquake2Xatrix, .vitaquake2Zaero: "Quake2"
        default: nil
        }
    }

    /// Why a game of the batch can't start, when it is something the player can fix.
    static func extrasLoadProblem(for kind: LibretroCore.Kind, file: URL) -> String? {
        switch kind {
        case .numero where TI83ROM.installed.isEmpty:
            return "Add the ROM from your own TI-83 or TI-83 Plus in Settings › System files to run its programs.".localized
        case .vitaquake2Rogue, .vitaquake2Xatrix, .vitaquake2Zaero:
            let parent = file.deletingLastPathComponent()
            let root = Quake2.packFolders.contains(parent.lastPathComponent.lowercased()) ? parent.deletingLastPathComponent() : parent
            guard Quake2.packFolder(Quake2.folderName(of: kind), in: root) == nil else { return nil }
            return String(format: "This game has no %@ folder. Import the Quake II folder with the mission pack's folder beside baseq2, or pick Quake II in Game settings.".localized,
                          Quake2.folderName(of: kind))
        case .boom3:
            let folder = file.deletingLastPathComponent().lastPathComponent.lowercased()
            guard folder != "base" && folder != "d3xp" else { return nil }
            return "Doom 3 needs its folder: the base folder with pak000.pk4 to pak004.pk4 (and d3xp beside it for Resurrection of Evil). Import the whole Doom 3 folder.".localized
        default:
            return nil
        }
    }
}

/// The TI-83's ROM: Numero opens ti83se.rom, ti83plus.rom or ti83.rom from the System folder, the first it finds.
enum TI83ROM {
    static var folder: URL { URL.applicationSupportDirectory.appending(path: "System", directoryHint: .isDirectory) }
    /// By size: the TI-83 Plus Silver Edition's 2 MB, the Plus's 512 KB, the TI-83's 256 KB.
    static let names: [(file: String, size: Int)] = [("ti83se.rom", 2_097_152), ("ti83plus.rom", 524_288), ("ti83.rom", 262_144)]

    static var installed: [String] {
        names.map(\.file).filter { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    /// The name the player's file goes in under: its own if it is one of Numero's, otherwise by its size.
    static func name(for url: URL) -> String? {
        let own = url.lastPathComponent.lowercased()
        if let match = names.first(where: { $0.file == own }) { return match.file }
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return nil }
        return names.first { $0.size == size }?.file
    }
}

// MARK: Importing

extension RomIdentifier {
    /// The extras batch's own file types: Cassette Vision programs and pattern files (PD777), TI-83 programs and apps,
    /// DICE's launchers, the free games' launchers, game music, BBC Micro discs, Enterprise tapes and programs, BK disks
    /// and FM Towns D77 floppies. Their other types (disc and disk images, tapes) are shared with other systems.
    static let extrasExtensions: Set<String> = [
        "bin777", "ptn777", "8xp", "8xk", "8xg", "dmy", "mrboom", "jnb", "craft", "2048",
        "ay", "gbs", "gym", "hes", "kss", "nsf", "nsfe", "sap", "spc", "vgm", "vgz",
        "ssd", "dsd", "dtf", "trn", "128", "bkd", "d77",
        // Old iPhone games (touchHLE).
        "ipa",
    ]

    static func extrasSystem(forExtension ext: String) -> GameSystem? {
        switch ext {
        case "bin777", "ptn777": .cassetteVision
        case "8xp", "8xk", "8xg": .ti83
        case "dmy": .dice
        case "mrboom", "jnb", "craft", "2048": .freeGames
        case "ipa": .iphoneOS
        case "ay", "gbs", "gym", "hes", "kss", "nsf", "nsfe", "sap", "spc", "vgm", "vgz": .gameMusic
        case "ssd", "dsd": .bbcMicro
        case "dtf", "trn", "128": .enterprise
        case "bkd": .bk
        case "d77": .fmTowns
        default: nil
        }
    }
}

extension EngineGames {
    /// Doom 3 and Quake II folders: Doom 3's base folder with pak000.pk4, Quake II's baseq2 with pak0.pak. Asked before
    /// Quake's checks, as both games' packs open with "PACK".
    static func extrasGame(inFolder folder: URL) -> (system: GameSystem, launch: URL)? {
        let fm = FileManager.default
        func child(_ parent: URL, _ name: String) -> URL? {
            ((try? fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)) ?? []).first { $0.lastPathComponent.lowercased() == name }
        }
        if let base = child(folder, "base"), let pak = child(base, "pak000.pk4") { return (.doom3, pak) }
        if folder.lastPathComponent.lowercased() == "base", let pak = child(folder, "pak000.pk4") { return (.doom3, pak) }
        if let base = child(folder, "baseq2"), let pak = child(base, "pak0.pak") { return (.quake2, pak) }
        if folder.lastPathComponent.lowercased() == "baseq2", let pak = child(folder, "pak0.pak") { return (.quake2, pak) }
        if let pak = child(folder, "pak0.pak"), Quake2.isQuake2Pak(pak) { return (.quake2, pak) }
        return nil
    }

    /// The same, from a ZIP's file names.
    static func extrasSystem(forArchiveNames names: Set<String>, folders: Set<String>) -> GameSystem? {
        if names.contains("pak000.pk4") { return .doom3 }
        if folders.contains("baseq2") { return .quake2 }
        return nil
    }
}
