import Foundation

/// BIOS and boot ROM files picked in Add games. Files with a well-known name are installed straight away, the same way
/// Settings › System files installs them, and the review list says where each went. Other system files that share a
/// game's extension are left out of the library with a pointer to System files, as before.
enum BIOSDrop {
    /// Known file names (lower case) and the System files entry that installs them.
    private static let kinds: [String: SystemFile] = {
        var map: [String: SystemFile] = [
            "gba_bios.bin": .gbaBIOS,
            "bios7.bin": .dsBIOS, "bios9.bin": .dsBIOS, "firmware.bin": .dsBIOS,
            "sega_101.bin": .saturnBIOS, "mpr-17933.bin": .saturnBIOS,
            "bios.sms": .masterSystemBIOS, "bios.gg": .gameGearBIOS,
            "syscard1.pce": .pceSystemCard, "syscard2.pce": .pceSystemCard, "syscard3.pce": .pceSystemCard,
            "lynxboot.img": .lynxBIOS,
            "exec.bin": .intellivisionBIOS, "grom.bin": .intellivisionBIOS,
            "colecovision.rom": .colecoBIOS, "coleco.rom": .colecoBIOS,
            "5200.rom": .atari5200BIOS,
            "7800 bios (u).rom": .atari7800BIOS, "7800 bios (e).rom": .atari7800BIOS,
            "pcfx.rom": .pcfxBIOS,
            "bios.min": .pokemonMiniBIOS,
            "disksys.rom": .fdsBIOS,
            "msx2p.rom": .msxBIOS, "msx2pext.rom": .msxBIOS, "panasonicdisk.rom": .msxBIOS,
            "o2rom.bin": .odyssey2BIOS, "c52.bin": .odyssey2BIOS, "g7400.bin": .odyssey2BIOS, "jopac.bin": .odyssey2BIOS,
            "sl31253.bin": .channelFBIOS, "sl31254.bin": .channelFBIOS, "sl90025.bin": .channelFBIOS,
            "upd7801g.s01": .scvBIOS,
            "kick40060.cd32": .cd32ROMs, "kick40060.cd32.ext": .cd32ROMs,
            "cdi200.rom": .cdiBIOS, "cdi220b.rom": .cdiBIOS, "vmpega.rom": .cdiBIOS,
            "bioscv.rom": .creatiVisionBIOS,
            "ti83.rom": .ti83ROM, "ti83plus.rom": .ti83ROM, "ti83se.rom": .ti83ROM,
            "32x_m_bios.bin": .sega32xBIOS, "32x_s_bios.bin": .sega32xBIOS, "32x_g_bios.bin": .sega32xBIOS,
            "bios_cd_u.bin": .segaCDBIOS, "bios_cd_e.bin": .segaCDBIOS, "bios_cd_j.bin": .segaCDBIOS,
        ]
        let c64 = ["kernal-901227-03.bin", "basic-901226-01.bin", "chargen-901225-01.bin", "dos1541ii-251968-03.bin",
                   "dos1541-325302-01+901229-05.bin"]
        for name in c64 { map[name] = .c64ROMs }
        let amiga = ["amiga-os-130.rom", "amiga-os-204.rom", "amiga-os-310-a1200.rom", "amiga-os-310-a600.rom"]
        for name in amiga { map[name] = .amigaKickstart }
        return map
    }()

    /// The console a file with a well-known name belongs to.
    static func system(named name: String) -> GameSystem? { kinds[name.lowercased()]?.system }

    /// The System files entry for a file, by name (and for PlayStation BIOS dumps, by size too).
    static func kind(for url: URL) -> SystemFile? {
        let name = url.lastPathComponent.lowercased()
        if let kind = kinds[name] { return kind }
        // PlayStation and PS2 BIOS dumps are named after the console's model (SCPH-1001.bin, scph70012.bin).
        if name.hasPrefix("scph"), url.pathExtension.lowercased() == "bin" {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size == 512 << 10 { return .ps1BIOS }
            if size == 4 << 20 { return .ps2BIOS }
        }
        return nil
    }

    /// Installs a BIOS file picked in Add games. Returns a line for the review list (installed, or why not), or nil
    /// when the file isn't a known BIOS. Reads the file: call off the main thread.
    static func install(_ url: URL) -> String? {
        guard let kind = kind(for: url) else { return nil }
        do {
            let note = try kind.install([url])
            let done = String(format: "%@: added to System files as the %@ %@.".localized,
                              url.lastPathComponent, kind.system.name, kind.title.localized)
            return note.map { done + " " + $0 } ?? done
        } catch {
            return url.lastPathComponent + ": " + error.localizedDescription
        }
    }
}
