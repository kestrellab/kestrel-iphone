import SwiftUI

struct OpenSourceComponent: Identifiable, Hashable {
    let id: String
    let name: String
    let role: String
    let license: String
    let sourceURL: URL
    let frameworkName: String?
    let licenseFiles: [String]
    let bundleSubdirectory: String?
    /// Shown instead of a license file, for code ported into Texel's own sources.
    let notice: String?

    init(
        id: String,
        name: String,
        role: String,
        license: String,
        sourceURL: String,
        frameworkName: String? = nil,
        licenseFiles: [String] = ["LICENSE"],
        bundleSubdirectory: String? = nil,
        notice: String? = nil
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.license = license
        self.sourceURL = URL(string: sourceURL)!
        self.frameworkName = frameworkName
        self.licenseFiles = licenseFiles
        self.bundleSubdirectory = bundleSubdirectory
        self.notice = notice
    }

    /// False for a core this build leaves out (Release builds drop Play!, which only runs without a PS2 BIOS).
    var isShipped: Bool {
        guard let frameworkName, let frameworks = Bundle.main.privateFrameworksPath else { return true }
        return FileManager.default.fileExists(atPath: frameworks + "/\(frameworkName).framework")
    }

    func bundledLicenseText(in bundle: Bundle = .main) -> String {
        var sections: [String] = []
        if let frameworkName, let frameworksURL = bundle.privateFrameworksURL {
            let frameworkURL = frameworksURL.appendingPathComponent(frameworkName + ".framework", isDirectory: true)
            for file in licenseFiles {
                let url = frameworkURL.appendingPathComponent(file)
                if let text = try? String(contentsOf: url, encoding: .utf8), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    sections.append(licenseFiles.count > 1 ? "=== \(file) ===\n\n\(text)" : text)
                }
            }
        } else if let bundleSubdirectory, let root = bundle.resourceURL?.appendingPathComponent(bundleSubdirectory, isDirectory: true) {
            let urls = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil))?.sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
            for url in urls {
                if let text = try? String(contentsOf: url, encoding: .utf8), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    sections.append("=== \(url.lastPathComponent) ===\n\n\(text)")
                }
            }
        }
        if !sections.isEmpty { return sections.joined(separator: "\n\n") }
        if let notice { return "\(name)\nLicense: \(license)\nSource: \(sourceURL.absoluteString)\n\n\(notice)" }
        return "\(name)\nLicense: \(license)\nSource: \(sourceURL.absoluteString)"
    }

    static let texel = OpenSourceComponent(
        id: "texel",
        name: "Texel",
        role: "iOS frontend and emulation host (Kestrel Lab is a modified build: github.com/kestrellab/kestrel-iphone)",
        license: "GPL-3.0",
        sourceURL: "https://git.intrapixel.com/texel/Texel",
        licenseFiles: []
    )

    static let cores: [OpenSourceComponent] = [
        .init(id: "armsx2", name: "ARMSX2 (PCSX2 fork)", role: "PlayStation 2 core (with BIOS)", license: "GPL-3.0",
              sourceURL: "https://github.com/ARMSX2/ARMSX2", frameworkName: "armsx2_libretro"),
        // No license files: the core's own would be shown for them, and the patches state none.
        .init(id: "pcsx2-patches", name: "PCSX2 community patches", role: "PlayStation 2 widescreen and no-interlacing patches", license: "None stated",
              sourceURL: "https://github.com/PCSX2/pcsx2_patches", frameworkName: "armsx2_libretro", licenseFiles: [],
              notice: "Made by the PCSX2 community and collected by the PCSX2 project. Authors include Arapapa, PeterDelta, ElHecht, nemesis2000, Gabominated, El_Patas, asasega, Little Giant, CRASHARKI, Silent, Souzooka and many others; each patch file names its author where known. The patches remain their authors' work."),
        .init(id: "play", name: "Play!", role: "PlayStation 2 core (without BIOS)", license: "BSD-2-Clause",
              sourceURL: "https://github.com/jpd002/Play-", frameworkName: "play_libretro"),
        .init(id: "switch", name: "MeloNX / Ryujinx", role: "Nintendo Switch system services and graphics", license: "MIT",
              sourceURL: "https://starforgejo.dev/projects/MeloNX", frameworkName: "TexelSwitch",
              licenseFiles: ["LICENSE-MeloNX", "ThirdParty-MeloNX.txt", "ThirdParty-Switch-Dependencies.txt", "LICENSE-DotNet", "ThirdParty-DotNet.txt"]),
        .init(id: "switch-cpu", name: "Unicorn", role: "Nintendo Switch CPU interpreter", license: "GPL-2.0",
              sourceURL: "https://github.com/justjake/unicorn", frameworkName: "TexelSwitch",
              licenseFiles: ["AUTHORS-Unicorn.txt", "LICENSE-Unicorn", "LICENSE-Unicorn-LGPL", "ThirdParty-Switch-CPU.txt"]),
        .init(id: "cemu", name: "Cemu (MuffinEMU)", role: "Wii U core", license: "MPL-2.0",
              sourceURL: "https://github.com/MuffinEMU/Muffin-EMU", frameworkName: "Cemu"),
        .init(id: "dolphin", name: "Dolphin", role: "GameCube & Wii core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/dolphin-emu/dolphin", frameworkName: "dolphin_libretro"),
        .init(id: "azahar", name: "Azahar", role: "Nintendo 3DS core", license: "GPL-3.0",
              sourceURL: "https://github.com/azahar-emu/azahar", frameworkName: "azahar_libretro"),
        .init(id: "ppsspp", name: "PPSSPP", role: "PlayStation Portable core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/hrydgard/ppsspp", frameworkName: "ppsspp_libretro",
              licenseFiles: ["LICENSE", "LICENSE.FFmpeg"]),
        .init(id: "ppsspp-online", name: "PPSSPP server lists", role: "PSP ad hoc servers and infrastructure DNS (Settings › Online)",
              license: "GPL-2.0-or-later", sourceURL: "https://github.com/hrydgard/ppsspp/tree/77106069bf68fd80d4a7a5a519ae9d06b5677c4b/assets",
              licenseFiles: [], notice: """
              adhoc-servers.json and infra-dns.json from PPSSPP's assets folder (commit 77106069), unchanged, shipped as \
              ppsspp-adhoc-servers.json and ppsspp-infra-dns.json. Part of PPSSPP, Copyright (C) 2012- PPSSPP Project \
              and contributors, licensed under the GNU General Public License version 2 or (at your option) any later \
              version; used here under version 3. The PPSSPP core's own licence is listed above.

              The servers they name are run by their own community operators, who are not part of PPSSPP or \
              Kestrel Lab.
              """),
        .init(id: "flycast", name: "Flycast", role: "Dreamcast core", license: "GPL-2.0-only",
              sourceURL: "https://github.com/flyinghead/flycast", frameworkName: "flycast_libretro"),
        .init(id: "beetle-saturn", name: "Beetle Saturn (Mednafen)", role: "Sega Saturn core, with your BIOS", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/beetle-saturn-libretro", frameworkName: "mednafen_saturn_libretro"),
        .init(id: "yabause", name: "Yabause", role: "Sega Saturn core, without a BIOS", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/yabause", frameworkName: "yabause_libretro"),
        .init(id: "gearsystem", name: "Gearsystem", role: "Master System, Game Gear and SG-1000 core", license: "GPL-3.0",
              sourceURL: "https://github.com/drhelius/Gearsystem", frameworkName: "gearsystem_libretro"),
        .init(id: "beetle-pce-fast", name: "Beetle PCE Fast (Mednafen)", role: "PC Engine and CD-ROM² core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/beetle-pce-fast-libretro", frameworkName: "mednafen_pce_fast_libretro"),
        .init(id: "beetle-ngp", name: "Beetle NeoPop (Mednafen)", role: "Neo Geo Pocket core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/beetle-ngp-libretro", frameworkName: "mednafen_ngp_libretro"),
        .init(id: "beetle-wswan", name: "Beetle WonderSwan (Mednafen)", role: "WonderSwan core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/beetle-wswan-libretro", frameworkName: "mednafen_wswan_libretro"),
        .init(id: "beetle-vb", name: "Beetle VB (Mednafen)", role: "Virtual Boy core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/beetle-vb-libretro", frameworkName: "mednafen_vb_libretro"),
        .init(id: "handy", name: "Handy", role: "Atari Lynx core", license: "Zlib",
              sourceURL: "https://github.com/libretro/libretro-handy", frameworkName: "handy_libretro"),
        .init(id: "stella", name: "Stella", role: "Atari 2600 core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/stella-emu/stella", frameworkName: "stella_libretro"),
        .init(id: "virtualjaguar", name: "Virtual Jaguar", role: "Atari Jaguar core", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/virtualjaguar-libretro", frameworkName: "virtualjaguar_libretro"),
        .init(id: "mame", name: "MAME", role: "Arcade core (libretro port, chosen drivers)", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/mame", frameworkName: "mame_libretro"),
        .init(id: "geolith", name: "Geolith", role: "Neo Geo and Neo Geo CD core", license: "BSD-3-Clause",
              sourceURL: "https://github.com/libretro/geolith-libretro", frameworkName: "geolith_libretro"),
        .init(id: "prosystem", name: "ProSystem", role: "Atari 7800 core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/prosystem-libretro", frameworkName: "prosystem_libretro"),
        .init(id: "a5200", name: "a5200", role: "Atari 5200 core (from Atari800, with Altirra's 5200 OS)", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/a5200", frameworkName: "a5200_libretro"),
        .init(id: "gearcoleco", name: "Gearcoleco", role: "ColecoVision core", license: "GPL-3.0",
              sourceURL: "https://github.com/drhelius/Gearcoleco", frameworkName: "gearcoleco_libretro"),
        .init(id: "freeintv", name: "FreeIntv", role: "Intellivision core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/FreeIntv", frameworkName: "freeintv_libretro"),
        .init(id: "beetle_pcfx", name: "Beetle PC-FX (Mednafen)", role: "PC-FX core", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/beetle-pcfx-libretro", frameworkName: "mednafen_pcfx_libretro"),
        .init(id: "pokemini", name: "PokeMini", role: "Pokémon Mini core (with its free BIOS)", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/PokeMini", frameworkName: "pokemini_libretro"),
        .init(id: "touchhle", name: "touchHLE (as iDared 32bit v1.6.0 ships it)", role: "Old iPhone games (iPhone OS 2 to 4)",
              license: "MPL-2.0", sourceURL: "https://github.com/iDared32bit-emu/iDared32bit", notice: """
              touchHLE © touchHLE project contributors; iDared 32bit © iDared 32bit project contributors. Built with SDL 2 \
              (zlib licence), mGBA's ARM core (MPL-2.0), stb (public domain / MIT) and PVRTDecompress. Its guest libraries: \
              zlib, SQLite 3.6.10 (public domain) and libxml2 (MIT), built from source; libstdc++ 6.0.9 and libgcc_s 1 from \
              Apple's iPhoneOS 4.0 SDK (GPL-2.0-or-later), whose source (Apple's libstdcxx-39 and gcc-5664) is at \
              https://github.com/kestrellab/kestrel-third-party-source/releases/tag/touchhle-guest-libs. Fonts: DejaVu, \
              Liberation (OFL-1.1), Noto Sans JP (OFL-1.1) and Caveat Brush (OFL-1.1). Kestrel Lab's changes: \
              Tools/patches/touchhle-*.patch.
              """),
        // MARK: Home computers
        .init(id: "bluemsx", name: "blueMSX", role: "MSX core", license: "blueMSX license (BSD-style; some parts GPL-2.0 from openMSX)",
              sourceURL: "https://github.com/libretro/blueMSX-libretro", frameworkName: "bluemsx_libretro"),
        .init(id: "cbios", name: "C-BIOS 0.23", role: "Free MSX BIOS, included for MSX cartridges", license: "BSD-2-Clause",
              sourceURL: "https://cbios.sourceforge.net", notice: """
              Copyright (c) 2002-2005 BouKiCHi.  All rights reserved.
              Copyright (c) 2003 Reikan.  All rights reserved.
              Copyright (c) 2004-2006,2008 Maarten ter Huurne.  All rights reserved.
              Copyright (c) 2004-2006,2008 Albert Beevendorp.  All rights reserved.
              Copyright (c) 2004-2005 Patrick van Arkel.  All rights reserved.
              Copyright (c) 2004 Manuel Bilderbeek.  All rights reserved.
              Copyright (c) 2004-2006 Joost Yervante Damad.  All rights reserved.
              Copyright (c) 2004-2006 Jussi Pitkänen.  All rights reserved.
              Copyright (c) 2004-2007 Eric Boon.  All rights reserved.

              Redistribution and use in source and binary forms, with or without
              modification, are permitted provided that the following conditions
              are met:
              1. Redistributions of source code must retain the above copyright
                 notice, this list of conditions and the following disclaimer.
              2. Redistributions in binary form must reproduce the above copyright
                 notice, this list of conditions and the following disclaimer in the
                 documentation and/or other materials provided with the distribution.

              THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR
              IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES
              OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED.
              IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY DIRECT, INDIRECT,
              INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT
              NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
              DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
              THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
              (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF
              THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
              """),
        .init(id: "vice", name: "VICE (x64sc)", role: "Commodore 64 core, built without Commodore's ROMs (it runs on the player's own)", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/vice-libretro", frameworkName: "vice_x64sc_libretro"),
        .init(id: "puae", name: "PUAE", role: "Amiga core, with AROS as its built-in Kickstart replacement", license: "GPL-2.0 (AROS: AROS Public License)",
              sourceURL: "https://github.com/libretro/libretro-uae", frameworkName: "puae_libretro"),
        .init(id: "dosbox_pure", name: "DOSBox Pure", role: "DOS core", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/dosbox-pure", frameworkName: "dosbox_pure_libretro"),
        // Game engines.
        .init(id: "scummvm", name: "ScummVM", role: "Engine for point-and-click adventures, with its themes and engine data", license: "GPL-3.0-or-later",
              sourceURL: "https://github.com/scummvm/scummvm", frameworkName: "scummvm_libretro"),
        .init(id: "prboom", name: "PrBoom", role: "Doom engine, with its own prboom.wad built in", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/libretro-prboom", frameworkName: "prboom_libretro"),
        .init(id: "tyrquake", name: "TyrQuake", role: "Quake engine", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/tyrquake", frameworkName: "tyrquake_libretro"),
        .init(id: "ecwolf", name: "ECWolf", role: "Wolfenstein 3D engine", license: "GPL-2.0-or-later (id Software's code), BSD-3-Clause (ECWolf's own)",
              sourceURL: "https://github.com/libretro/ecwolf", frameworkName: "ecwolf_libretro"),
        .init(id: "nxengine", name: "NXEngine", role: "Cave Story engine", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/nxengine-libretro", frameworkName: "nxengine_libretro"),
        .init(id: "easyrpg", name: "EasyRPG Player", role: "RPG Maker 2000 and 2003 engine, with liblcf (MIT) and ICU (Unicode licence)", license: "GPL-3.0-or-later",
              sourceURL: "https://github.com/EasyRPG/Player", frameworkName: "easyrpg_libretro"),
        // The second set of home computers.
        .init(id: "fuse", name: "Fuse", role: "ZX Spectrum core, with the Spectrum ROMs Amstrad allows to be shared", license: "GPL-3.0-or-later",
              sourceURL: "https://github.com/libretro/fuse-libretro", frameworkName: "fuse_libretro"),
        .init(id: "cap32", name: "Caprice32", role: "Amstrad CPC core, with the CPC ROMs Amstrad allows to be shared", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/libretro-cap32", frameworkName: "cap32_libretro"),
        .init(id: "atari800", name: "Atari800", role: "Atari 8-bit core, with Altirra's free OS and BASIC", license: "GPL-2.0-or-later (AltirraOS: freely redistributable)",
              sourceURL: "https://github.com/libretro/libretro-atari800", frameworkName: "atari800_libretro"),
        .init(id: "hatari", name: "Hatari", role: "Atari ST core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/hatari", frameworkName: "hatari_libretro"),
        .init(id: "emutos", name: "EmuTOS 1.3", role: "The free TOS the Atari ST starts on (Cores/emutos)", license: "GPL-2.0-or-later",
              sourceURL: "https://emutos.sourceforge.io", bundleSubdirectory: "emutos"),
        .init(id: "vice_others", name: "VICE (xvic, x128, xplus4, xpet)", role: "VIC-20, Commodore 128, Plus/4 and PET cores, built without Commodore's ROMs",
              license: "GPL-2.0-or-later", sourceURL: "https://github.com/libretro/vice-libretro", frameworkName: "vice_xvic_libretro"),
        .init(id: "81", name: "81", role: "ZX81 core, with the ZX81 ROM Amstrad allows to be shared", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/81-libretro", frameworkName: "81_libretro"),
        .init(id: "minivmac", name: "Mini vMac", role: "Macintosh II core", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/libretro-minivmac", frameworkName: "minivmac_libretro"),
        .init(id: "xmil", name: "X Millennium", role: "Sharp X1 core", license: "BSD-3-Clause",
              sourceURL: "https://github.com/libretro/xmil-libretro", frameworkName: "x1_libretro"),
        .init(id: "np2kai", name: "Neko Project II Kai", role: "PC-98 core, built without its fmgen and MAME sound parts", license: "MIT",
              sourceURL: "https://github.com/libretro/NP2kai", frameworkName: "np2kai_libretro"),
        .init(id: "applewin", name: "AppleWin", role: "Apple II core, built to run on the player's own ROMs", license: "GPL-2.0",
              sourceURL: "https://github.com/audetto/AppleWin", frameworkName: "applewin_libretro"),
        // MARK: The third batch (Tools/build_core_consoles3.sh)
        .init(id: "freechaf", name: "FreeChaF", role: "Channel F core", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/FreeChaF", frameworkName: "freechaf_libretro"),
        .init(id: "o2em", name: "O2EM", role: "Odyssey² / Videopac core", license: "Artistic-2.0",
              sourceURL: "https://github.com/libretro/libretro-o2em", frameworkName: "o2em_libretro"),
        .init(id: "gw", name: "gw-libretro", role: "Game & Watch core", license: "Zlib",
              sourceURL: "https://github.com/libretro/gw-libretro", frameworkName: "gw_libretro"),
        .init(id: "vecx", name: "vecx", role: "Vectrex core (with the Vectrex system ROM, shared with its owners' permission)", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/libretro-vecx", frameworkName: "vecx_libretro"),
        .init(id: "emuscv", name: "EmuSCV", role: "Super Cassette Vision core", license: "GPL-3.0",
              sourceURL: "https://gitlab.com/MaaaX-EmuSCV/libretro-emuscv", frameworkName: "emuscv_libretro"),
        .init(id: "beetle_supergrafx", name: "Beetle SuperGrafx (Mednafen)", role: "SuperGrafx core", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/beetle-supergrafx-libretro", frameworkName: "mednafen_supergrafx_libretro"),
        .init(id: "potator", name: "Potator", role: "Watara Supervision core", license: "Unlicense",
              sourceURL: "https://github.com/libretro/potator", frameworkName: "potator_libretro"),
        .init(id: "sameduck", name: "SameDuck", role: "Mega Duck core", license: "MIT",
              sourceURL: "https://github.com/libretro/sameduck", frameworkName: "sameduck_libretro"),
        .init(id: "sameboy", name: "SameBoy", role: "Game Boy and Game Boy Color core (second engine, Super Game Boy), with its own free boot ROMs", license: "MIT",
              sourceURL: "https://github.com/libretro/SameBoy", frameworkName: "sameboy_libretro"),
        .init(id: "fake08", name: "fake-08", role: "PICO-8 cart player", license: "MIT (z8lua MIT, Zepto8 parts WTFPL)",
              sourceURL: "https://github.com/jtothebell/fake-08", frameworkName: "fake08_libretro"),
        .init(id: "tic80", name: "TIC-80", role: "TIC-80 fantasy console", license: "MIT",
              sourceURL: "https://github.com/nesbox/TIC-80", frameworkName: "tic80_libretro"),
        .init(id: "wasm4", name: "WASM-4", role: "WASM-4 fantasy console (wasm3 interpreter)", license: "ISC",
              sourceURL: "https://github.com/aduros/wasm4", frameworkName: "wasm4_libretro"),
        .init(id: "lowresnx", name: "LowRes NX", role: "LowRes NX fantasy console", license: "Zlib",
              sourceURL: "https://github.com/timoinutilis/lowres-nx", frameworkName: "lowresnx_libretro"),
        .init(id: "arduous", name: "Arduous", role: "Arduboy core", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/arduous", frameworkName: "arduous_libretro"),
        .init(id: "uzem", name: "Uzem", role: "Uzebox core", license: "MIT",
              sourceURL: "https://github.com/libretro/libretro-uzem", frameworkName: "uzem_libretro"),
        .init(id: "vircon32", name: "Vircon32", role: "Vircon32 fantasy console (with its free BIOS)", license: "BSD-3-Clause",
              sourceURL: "https://github.com/vircon32/vircon32-libretro", frameworkName: "vircon32_libretro"),
        .init(id: "lutro", name: "Lutro", role: "Lutro Lua game framework", license: "MIT",
              sourceURL: "https://github.com/libretro/libretro-lutro", frameworkName: "lutro_libretro"),
        .init(id: "jaxe", name: "JAXE", role: "CHIP-8, SUPER-CHIP and XO-CHIP core", license: "MIT",
              sourceURL: "https://github.com/kurtjd/jaxe", frameworkName: "jaxe_libretro"),
        // The fourth batch.
        .init(id: "zcdi", name: "zcdi", role: "Philips CD-i core (with Musashi, libchdr, libmpeg2 and playcdi)", license: "GPL-3.0-or-later",
              sourceURL: "https://github.com/pastisme/zcdi", frameworkName: "zcdi_libretro"),
        .init(id: "jollycv", name: "JollyCV", role: "CreatiVision and My Vision core", license: "BSD-3-Clause",
              sourceURL: "https://github.com/libretro/jollycv", frameworkName: "jollycv_libretro"),
        .init(id: "vemulator", name: "VeMUlator", role: "Dreamcast VMU core", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/vemulator-libretro", frameworkName: "vemulator_libretro"),
        .init(id: "hyperscanemu", name: "HyperScanEmu", role: "Mattel HyperScan core", license: "BSD-3-Clause",
              sourceURL: "https://github.com/AloysHF/HyperScanEmu", frameworkName: "hyperscanemu_libretro"),
        .init(id: "playdiaemu", name: "PlaydiaEmu", role: "Bandai Playdia core", license: "BSD-3-Clause",
              sourceURL: "https://github.com/AloysHF/PlaydiaEmu", frameworkName: "playdiaemu_libretro"),
        .init(id: "uw8", name: "MicroW8", role: "MicroW8 fantasy console (with the wasm3 interpreter, MIT)", license: "Unlicense",
              sourceURL: "https://github.com/libretro/uw8-libretro", frameworkName: "uw8_libretro"),
        .init(id: "gametank", name: "GameTank", role: "GameTank core", license: "MIT",
              sourceURL: "https://github.com/SundownerSport/gametank-libretro", frameworkName: "gametank_libretro"),
        .init(id: "uxn", name: "uxn-libretro", role: "Uxn / Varvara core (with zuxn)", license: "MPL-2.0",
              sourceURL: "https://codeberg.org/iyzsong/uxn-libretro", frameworkName: "uxn_libretro"),
        // The extras batch. Each core's licence file ships in its framework (LICENSE); third-party parts are named in the role.
        .init(id: "geartowns", name: "Geartowns", role: "FM Towns core (the player's own ROMs)", license: "GPL-3.0",
              sourceURL: "https://github.com/drhelius/Geartowns", frameworkName: "geartowns_libretro"),
        .init(id: "b2", name: "b2", role: "BBC Micro core (built without Acorn's and Watford's ROMs)", license: "GPL-3.0",
              sourceURL: "https://github.com/zoltanvb/b2-libretro", frameworkName: "b2_libretro"),
        .init(id: "x16emu", name: "x16emu", role: "Commander X16 core (with ymfm, BSD-3-Clause; miniz, MIT; gif.h and stb_image_write, public domain)",
              license: "BSD-2-Clause", sourceURL: "https://git.libretro.com/libretro/x16emu-libretro", frameworkName: "x16emu_libretro",
              licenseFiles: ["LICENSE", "THIRD_PARTY_NOTICES.md"]),
        .init(id: "virtualxt", name: "VirtualXT", role: "IBM PC/XT core (with its own BIOS and EGA BIOS, and the Super PC/Turbo XT BIOS, freely distributed; no FreeDOS disk)",
              license: "BSD-1-Clause", sourceURL: "https://codeberg.org/virtualxt/virtualxt", frameworkName: "virtualxt_libretro"),
        .init(id: "m2000", name: "M2000", role: "Philips P2000T core (built without the P2000T's ROMs; with the SAA5050 teletext font)", license: "GPL-3.0",
              sourceURL: "https://github.com/p2000t/M2000", frameworkName: "m2000_libretro"),
        .init(id: "bk", name: "bk-emulator", role: "Elektronika BK-0010 and BK-0011M core (with emu2149, MIT)", license: "HPND / MIT",
              sourceURL: "https://github.com/libretro/bk-emulator", frameworkName: "bk_libretro"),
        .init(id: "ep128emu", name: "ep128emu", role: "Enterprise core (built without the Enterprise's and Videoton's ROMs; its own EXOS file I/O extension ROMs, GPL-2.0)", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/ep128emu-core", frameworkName: "ep128emu_core_libretro"),
        .init(id: "pd777", name: "PD777", role: "Epoch Cassette Vision core", license: "MIT",
              sourceURL: "https://github.com/mittonk/PD777", frameworkName: "pd777_libretro"),
        .init(id: "numero", name: "Numero", role: "TI-83 core (from Wabbitemu's calculator emulation; the player's own ROM)", license: "GPL-2.0",
              sourceURL: "https://github.com/nbarkhina/numero", frameworkName: "numero_libretro"),
        .init(id: "dice", name: "DICE", role: "Discrete-logic arcade games (its launchers for the games with no ROM)", license: "GPL-3.0",
              sourceURL: "https://github.com/mittonk/dice-libretro", frameworkName: "dice_libretro"),
        .init(id: "boom3", name: "boom3", role: "Doom 3 engine (id Software's GPL release, with its additional terms)", license: "GPL-3.0 with id's additional terms",
              sourceURL: "https://github.com/libretro/boom3", frameworkName: "boom3_libretro"),
        .init(id: "vitaquake2", name: "vitaQuake II", role: "Quake II engine (with libjpeg, IJG)", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/vitaquake2", frameworkName: "vitaquake2_libretro"),
        .init(id: "vitaquake2_xatrix", name: "vitaQuake II: The Reckoning", role: "Quake II mission pack game code", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/vitaquake2", frameworkName: "vitaquake2_xatrix_libretro"),
        .init(id: "vitaquake2_rogue", name: "vitaQuake II: Ground Zero", role: "Quake II mission pack game code", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/vitaquake2", frameworkName: "vitaquake2_rogue_libretro"),
        .init(id: "vitaquake2_zaero", name: "vitaQuake II: Zaero", role: "Quake II mission pack game code", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/vitaquake2", frameworkName: "vitaquake2_zaero_libretro"),
        .init(id: "mrboom", name: "Mr. Boom", role: "Free game: an eight-player Bomberman clone", license: "MIT",
              sourceURL: "https://github.com/libretro/mrboom-libretro", frameworkName: "mrboom_libretro"),
        .init(id: "jumpnbump", name: "Jump 'n Bump", role: "Free game (with its game data, GPL, and micromod, BSD-3-Clause)", license: "GPL-2.0",
              sourceURL: "https://github.com/libretro/jumpnbump-libretro", frameworkName: "jumpnbump_libretro"),
        .init(id: "craft", name: "Craft", role: "Free game: a Minecraft-like block builder (with lodepng and TinyCThread, zlib; noise, MIT; SQLite, public domain)", license: "MIT",
              sourceURL: "https://github.com/libretro/Craft", frameworkName: "craft_libretro"),
        .init(id: "2048", name: "2048", role: "Free game", license: "Unlicense",
              sourceURL: "https://github.com/libretro/libretro-2048", frameworkName: "2048_libretro"),
        .init(id: "gme", name: "Game Music Emu", role: "Game music player", license: "GPL-3.0 / LGPL-2.1",
              sourceURL: "https://github.com/libretro/libretro-gme", frameworkName: "gme_libretro"),
        // The alternative cores (Tools/build_core_alternates.sh; each framework's SOURCE names the commit).
        .init(id: "fceumm", name: "FCEUmm", role: "NES core (alternative)", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/libretro-fceumm", frameworkName: "fceumm_libretro"),
        .init(id: "nestopia", name: "Nestopia UE", role: "NES core (alternative)", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/nestopia", frameworkName: "nestopia_libretro"),
        .init(id: "bsnes", name: "bsnes", role: "Super NES core (alternative; with SameBoy for the Super Game Boy, MIT)", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/bsnes-libretro", frameworkName: "bsnes_libretro"),
        .init(id: "gpsp", name: "gpSP", role: "Game Boy Advance core (alternative, interpreter only)", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/gpsp", frameworkName: "gpsp_libretro"),
        .init(id: "gambatte", name: "Gambatte", role: "Game Boy and Game Boy Color core (alternative)", license: "GPL-2.0-only",
              sourceURL: "https://github.com/libretro/gambatte-libretro", frameworkName: "gambatte_libretro"),
        .init(id: "swanstation", name: "SwanStation", role: "PlayStation core (alternative; with OpenBIOS from PCSX-Redux, MIT)", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/swanstation", frameworkName: "swanstation_libretro"),
        .init(id: "beetle-psx", name: "Beetle PSX HW (Mednafen)", role: "PlayStation core (alternative), with your BIOS", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/beetle-psx-libretro", frameworkName: "mednafen_psx_hw_libretro"),
        .init(id: "desmume", name: "DeSmuME", role: "Nintendo DS core (alternative, interpreter only)", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/desmume", frameworkName: "desmume_libretro"),
        .init(id: "geargrafx", name: "Geargrafx", role: "PC Engine and CD-ROM² core (alternative)", license: "GPL-3.0",
              sourceURL: "https://github.com/drhelius/Geargrafx", frameworkName: "geargrafx_libretro"),
        .init(id: "beetle-lynx", name: "Beetle Lynx (Mednafen)", role: "Atari Lynx core (alternative), with your boot ROM", license: "GPL-2.0-or-later (Handy parts Zlib)",
              sourceURL: "https://github.com/libretro/beetle-lynx-libretro", frameworkName: "mednafen_lynx_libretro"),
        .init(id: "melonds", name: "melonDS", role: "Nintendo DS core", license: "GPL-3.0",
              sourceURL: "https://github.com/melonDS-emu/melonDS", frameworkName: "melonds_libretro"),
        .init(id: "melondsds", name: "melonDS DS", role: "Nintendo DS core for Nintendo Wi-Fi play (with melonDS and libslirp, BSD-3-Clause)", license: "GPL-3.0",
              sourceURL: "https://github.com/JesseTG/melonds-ds", frameworkName: "melondsds_libretro"),
        .init(id: "wiilink-wfc", name: "WiiLink WFC patcher", role: "Wii Nintendo Wi-Fi patch codes (wiilink-wfc-patches.json)", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/WiiLink24/wfc-patcher-wii",
              notice: "Kestrel Lab ships the stage-0 Gecko codes WiiLink WFC publishes at wfc.wiilink.ca/patches, built from wfc-patcher-wii (commit 95834e9). They are applied to a Wii disc at boot only when WiiLink WFC is the chosen Nintendo Wi-Fi server. wfc-patcher-wii is licensed under the GNU General Public License, version 2 or later, or WiiLink's own BSD-style licence; see the source repository."),
        .init(id: "mupen64plus", name: "mupen64plus-next", role: "Nintendo 64 core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/mupen64plus-libretro-nx", frameworkName: "mupen64plus_next_libretro"),
        .init(id: "pcsx_rearmed", name: "PCSX-ReARMed", role: "PlayStation core", license: "GPL-2.0-or-later",
              sourceURL: "https://github.com/libretro/pcsx_rearmed", frameworkName: "pcsx_rearmed_libretro"),
        .init(id: "mesen", name: "Mesen", role: "NES core", license: "GPL-3.0",
              sourceURL: "https://github.com/SourMesen/Mesen2", frameworkName: "mesen_libretro"),
        .init(id: "mesens", name: "Mesen-S", role: "Super NES core", license: "GPL-3.0",
              sourceURL: "https://github.com/SourMesen/Mesen-S", frameworkName: "mesens_libretro"),
        .init(id: "clownmdemu", name: "ClownMDEmu", role: "Sega Genesis & Sega CD core", license: "AGPL-3.0",
              sourceURL: "https://github.com/Clownacy/clownmdemu-libretro", frameworkName: "clownmdemu_libretro"),
        .init(id: "pokedaisy", name: "PokeDaisy", role: "Pokémon companion core. Based on PokeDaisy by Lidor Itzhari - https://pokedaisy.com",
              license: "GPL-3.0 with a 7(b) attribution term", sourceURL: "https://gitlab.com/pokedaisy/pokedaisy", frameworkName: "pokedaisy_gbc_libretro"),
        .init(id: "blastem", name: "BlastEm", role: "Sega 32X core; Genesis, Sega CD, Master System, Game Gear & SG-1000 choice", license: "GPL-3.0",
              sourceURL: "https://github.com/libretro/blastem", frameworkName: "blastem_libretro"),
        .init(id: "mgba", name: "mGBA", role: "Game Boy, Game Boy Color & GBA core", license: "MPL-2.0",
              sourceURL: "https://github.com/mgba-emu/mgba", frameworkName: "mgba_libretro"),
        .init(id: "vita", name: "Kestrel Lab Vita Core", role: "PlayStation Vita core", license: "GPL-2.0 / Apache-2.0 / MIT",
              sourceURL: "https://github.com/kestrellab/kestrel-iphone", frameworkName: "texel_vita_libretro",
              licenseFiles: ["LICENSE-Vion", "LICENSE-SPIRV-Cross", "LICENSE-glslang", "LICENSE-Boost", "LICENSE-fmt", "LICENSE-spdlog", "LICENSE-printf"]),
    ]

    static let libraries: [OpenSourceComponent] = [
        .init(id: "moltenvk", name: "MoltenVK", role: "Vulkan-to-Metal graphics translation", license: "Apache-2.0",
              sourceURL: "https://github.com/KhronosGroup/MoltenVK", frameworkName: "MoltenVK"),
        .init(id: "ffmpeg", name: "FFmpeg (ffmpeg-kit)", role: "Nintendo Switch game video decoding", license: "LGPL-3.0-or-later",
              sourceURL: "https://github.com/arthenica/ffmpeg-kit", frameworkName: "libavcodec",
              licenseFiles: ["LICENSE", "LICENSE.LAME", "LICENSE.LIBILBC", "LICENSE.LIBOGG", "LICENSE.LIBSNDFILE",
                             "LICENSE.LIBVORBIS", "LICENSE.OPENCORE-AMR", "LICENSE.OPUS", "LICENSE.SHINE", "LICENSE.SOXR",
                             "LICENSE.SPEEX", "LICENSE.TWOLAME", "LICENSE.VO-AMRWBENC"]),
        .init(id: "libarchive", name: "libarchive (TexelArchive)", role: "7z, RAR and archive extraction", license: "BSD-2-Clause",
              sourceURL: "https://github.com/libarchive/libarchive", bundleSubdirectory: "Licenses"),
        .init(id: "zfast-shaders", name: "zfast_lcd and zfast_crt", role: "LCD grid and Scanlines screen effects",
              license: "GPL-2.0-or-later", sourceURL: "https://github.com/libretro/slang-shaders", licenseFiles: [],
              notice: """
              Copyright (C) 2017 Greg Hogan (SoltanGris42)

              This program is free software; you can redistribute it and/or modify it under the terms of the GNU \
              General Public License as published by the Free Software Foundation; either version 2 of the License, \
              or (at your option) any later version.

              Ported to Metal for Texel (Texel/Emulation/ScreenEffects.metal) and used under version 3 of the GPL.
              """),
        .init(id: "crt-lottes", name: "crt-lottes", role: "CRT screen effect", license: "Public domain",
              sourceURL: "https://github.com/libretro/slang-shaders", licenseFiles: [],
              notice: """
              PUBLIC DOMAIN CRT STYLED SCAN-LINE SHADER, by Timothy Lottes. Adapted for RetroArch by the libretro \
              team; ported to Metal for Texel (Texel/Emulation/ScreenEffects.metal).
              """),
        .init(id: "zipfoundation", name: "ZIPFoundation", role: "ZIP archive reading and writing", license: "MIT",
              sourceURL: "https://github.com/weichsel/ZIPFoundation", licenseFiles: []),
        .init(id: "swcompression", name: "SWCompression", role: "Compression utilities", license: "MIT",
              sourceURL: "https://github.com/tsolomko/SWCompression", licenseFiles: []),
        .init(id: "zstd", name: "Zstandard (zstd 1.5.7)", role: "Converting compressed Switch games (.nsz, .xcz)",
              license: "BSD-3-Clause", sourceURL: "https://github.com/facebook/zstd", licenseFiles: [],
              notice: """
              BSD License

              For Zstandard software

              Copyright (c) Meta Platforms, Inc. and affiliates. All rights reserved.

              Redistribution and use in source and binary forms, with or without modification, are permitted \
              provided that the following conditions are met:

               * Redistributions of source code must retain the above copyright notice, this list of conditions \
              and the following disclaimer.

               * Redistributions in binary form must reproduce the above copyright notice, this list of conditions \
              and the following disclaimer in the documentation and/or other materials provided with the distribution.

               * Neither the name Facebook, nor Meta, nor the names of its contributors may be used to endorse or \
              promote products derived from this software without specific prior written permission.

              THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR \
              IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND \
              FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR \
              CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL \
              DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, \
              DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER \
              IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF \
              THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

              Texel builds zstd's official single-file decompressor (zstddeclib.c) from the 1.5.7 release, \
              unchanged (Tools/nsz/fetch_zstd_decoder.sh).
              """),
        .init(id: "rcheevos", name: "rcheevos 12.5.0", role: "RetroAchievements (softcore)", license: "MIT",
              sourceURL: "https://github.com/RetroAchievements/rcheevos", licenseFiles: [],
              notice: """
              MIT License

              Copyright (c) 2018 RetroAchievements.org

              Permission is hereby granted, free of charge, to any person obtaining a copy of this software and \
              associated documentation files (the "Software"), to deal in the Software without restriction, \
              including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, \
              and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, \
              subject to the following conditions:

              The above copyright notice and this permission notice shall be included in all copies or substantial \
              portions of the Software.

              THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT \
              LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN \
              NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, \
              WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE \
              SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

              Kestrel Lab builds the 12.5.0 release unchanged (Tools/rcheevos).
              """),
        .init(id: "lithogen", name: "lithogen", role: "MAME Neo Geo sets turned into .neo cartridges", license: "BSD-3-Clause",
              sourceURL: "https://github.com/carmiker/lithogen", licenseFiles: [],
              notice: """
              Copyright (c) 2026 Rupert Carmichael

              Decryption algorithms, tables, and ROM layout data are derived from the \
              MAME project (https://www.mamedev.org), BSD-3-Clause, \
              copyright-holders: S. Smith, David Haywood, Fabio Priuli, and the MAME \
              development team.

              Redistribution and use in source and binary forms, with or without \
              modification, are permitted provided that the following conditions are met:

              1. Redistributions of source code must retain the above copyright notice, \
              this list of conditions and the following disclaimer.

              2. Redistributions in binary form must reproduce the above copyright notice, \
              this list of conditions and the following disclaimer in the documentation \
              and/or other materials provided with the distribution.

              3. Neither the name of the copyright holder nor the names of its \
              contributors may be used to endorse or promote products derived from \
              this software without specific prior written permission.

              THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" \
              AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE \
              IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE \
              ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE \
              LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR \
              CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF \
              SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS \
              INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN \
              CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) \
              ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE \
              POSSIBILITY OF SUCH DAMAGE.


              miniz (MIT), used by lithogen to read zip files:

              Copyright 2013-2014 RAD Game Tools and Valve Software \
              Copyright 2010-2014 Rich Geldreich and Tenacious Software LLC

              All Rights Reserved.

              Permission is hereby granted, free of charge, to any person obtaining a copy \
              of this software and associated documentation files (the "Software"), to deal \
              in the Software without restriction, including without limitation the rights \
              to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
              copies of the Software, and to permit persons to whom the Software is \
              furnished to do so, subject to the following conditions:

              The above copyright notice and this permission notice shall be included in \
              all copies or substantial portions of the Software.

              THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
              IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
              FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
              AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
              LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
              OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN \
              THE SOFTWARE.


              Kestrel Lab builds lithogen ef0f9bd unchanged (Tools/lithogen).
              """),
    ]
}

struct LicensesView: View {
    var body: some View {
        List {
            Section {
                NavigationLink {
                    LicenseDetailView(component: .texel)
                } label: {
                    componentRow(.texel)
                }
            } header: {
                Text("Kestrel Lab")
            } footer: {
                Text("Kestrel Lab is free and open-source software licensed under the GNU General Public License v3.0.")
            }

            Section("Emulation cores") {
                ForEach(OpenSourceComponent.cores.filter(\.isShipped)) { component in
                    NavigationLink {
                        LicenseDetailView(component: component)
                    } label: {
                        componentRow(component)
                    }
                }
            }

            Section("Libraries") {
                ForEach(OpenSourceComponent.libraries) { component in
                    NavigationLink {
                        LicenseDetailView(component: component)
                    } label: {
                        componentRow(component)
                    }
                }
            }
        }
        .labelStyle(.tealIcon)
        .navigationTitle("Open-source licenses")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("settings.licenses.list")
    }

    private func componentRow(_ component: OpenSourceComponent) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(component.name).font(.headline)
                Spacer(minLength: 4)
                Text(component.license)
                    .font(Theme.mono(11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(component.role.localized)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct LicenseDetailView: View {
    let component: OpenSourceComponent

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(component.name).font(Theme.display(20))
                    Text(component.role.localized).font(.subheadline).foregroundStyle(.secondary)
                    Text("License: \(component.license)").font(Theme.mono(12, weight: .semibold)).foregroundStyle(Theme.v)
                    Link(component.sourceURL.absoluteString, destination: component.sourceURL)
                        .font(.footnote)
                }
                Divider()
                Text(component.bundledLicenseText())
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .navigationTitle(component.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
