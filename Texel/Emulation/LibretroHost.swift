import Foundation
import GameController
import QuartzCore
import UIKit

private final class PS2MetalLayer: CAMetalLayer {
    static let output = CGSize(width: 640, height: 480)
    static func outputSize(for pixels: CGSize) -> CGSize {
        let scale = min(1, 640 / max(1, max(pixels.width, pixels.height)))
        return CGSize(width: max(1, (pixels.width * scale).rounded()), height: max(1, (pixels.height * scale).rounded()))
    }
}

// The frontend services newer cores expect beyond pixels, sound and buttons: core options, a log,
// and a GPU context. The C half (variadic logging, Vulkan) is in HardwareRender/TexelHardwareRender.c.

extension RetroEnv {
    static let setVariables: UInt32 = 16
    static let setSupportNoGame: UInt32 = 18
    static let getCoreOptionsVersion: UInt32 = 52
    static let setCoreOptionsV2: UInt32 = 67
    static let setCoreOptionsV2Intl: UInt32 = 68
}

/// libretro device ids and the joypad id that asks for every button at once.
enum RetroDevice {
    static let joypad: UInt32 = 1
    static let analog: UInt32 = 5
    static let pointer: UInt32 = 6
    /// The keyboard; Virtual Jaguar reads the Jaguar keypad from its number row (`GameInput.keypadKey`).
    static let keyboard: UInt32 = 3
    /// The mouse: relative movement and buttons. Only the computer cores read it (`ComputerInput`).
    static let mouse: UInt32 = 2
    /// The light gun: only arcade gun games read it (`GameInput.lightgunValue`).
    static let lightgun: UInt32 = 4
    static let joypadMask: UInt32 = 256
}

extension LibretroCore.Kind {
    /// Cores that draw with the GPU and hand over a finished image instead of a pixel buffer.
    var usesHardwareRender: Bool { self == .armsx2 || self == .ppsspp || self == .dolphin || self == .azahar }

    /// Cores that open the game file themselves. Their content is too large to load into memory first.
    /// The extras batch (ExtrasBatch.swift): the BK reads its game from memory; PD777, DICE and Game Music Emu open theirs.
    var needsFullPath: Bool {
        if Self.extrasInMemory.contains(self) { return false }
        return Self.extrasFullPath.contains(self) || opensGameFile
    }

    private var opensGameFile: Bool { self == .flycast || self == .vita || self == .mesen || self == .clownmdemu || self == .pceFast || self == .ngp || self == .pcsx || self == .armsx2 || self == .ppsspp || self == .play || self == .dolphin || self == .azahar
        || self == .beetleSaturn || self == .yabause || self == .mame || self == .geolith || self == .freeintv || self == .pcfx || isComputer
        || Self.thirdBatchFullPath.contains(self) || isEngine || Self.alternatesFullPath.contains(self) }

    /// Cores whose console has a touch screen inside the game picture: touches on the picture reach the
    /// core as the libretro pointer device.
    /// ScummVM's mouse is the finger too: a tap on the picture clicks there (Engines.optionDefaults).
    /// Numero's calculator keys are on its picture: a tap presses the key under the finger.
    var usesPointer: Bool { self == .melonds || self == .melondsDS || self == .desmume || self == .azahar || self == .dolphin || self == .vita || self == .scummvm || self == .numero }

    /// Where the core centres its pointer on the picture and how far half its range reaches. Measured for
    /// Dolphin on Super Mario Galaxy's file select: with the sensor bar "below the TV" the centre sits low
    /// (76% down). Half the range reaches 0.66 of the width, and 0.87 of the height once the
    /// vertical field is widened to 35 degrees so the top edge can be reached.
    var pointerCalibration: (centerX: Float, centerY: Float, halfWidth: Float, halfHeight: Float) {
        self == .dolphin ? (0.5, 0.76, 0.66, 0.87) : (0.5, 0.5, 0.5, 0.5)
    }

    /// Cores whose picture is not square-pixelled: the frame is shown at the aspect ratio the core
    /// reports (4:3 or 16:9 for a 640 x 528 Wii frame) instead of at its pixel size.
    var usesReportedAspect: Bool { [.flycast, .dolphin, .mesen, .mesens, .pcsx, .clownmdemu, .mupen, .beetleSaturn, .yabause, .gearsystem, .pceFast, .ngp, .wswan, .handy, .stella, .vb, .mame, .geolith, .virtualJaguar,
                                                .prosystem, .a5200, .gearcoleco, .pcfx].contains(self) || isComputer
        || Self.thirdBatchReportedAspect.contains(self) || isEngine || Self.alternatesReportedAspect.contains(self) }

    /// The device to plug into port 1 with `retro_set_controller_port_device`, for cores that start with
    /// nothing connected. Nil leaves the core's own default.
    func controllerDevice(for system: GameSystem) -> UInt32? {
        if self == .flycast || self == .armsx2 { return RetroDevice.joypad }
        // PUAE gives the CD32's own pad (seven buttons) to a joypad plugged in once a CD32 disc has loaded.
        if self == .puae && system == .cd32 { return RetroDevice.joypad }
        // zcdi: the d-pad moves the CD-i's pointer and B and A are its two buttons.
        if self == .zcdi { return RetroDevice.joypad }
        if self == .pcsx { return (2 << 8) | RetroDevice.analog } // PCSX DualShock
        // The DualShock on the other PlayStation cores: Beetle PSX numbers it as PCSX does, SwanStation one lower.
        if self == .beetlePSX { return (2 << 8) | RetroDevice.analog }
        if self == .swanstation { return (1 << 8) | RetroDevice.analog }
        // PrBoom's and TyrQuake's "modern" pad (an analog subclass): the left stick moves, the right stick turns and
        // looks. TyrQuake reads no pad at all until one is plugged in.
        if self == .prboom || self == .tyrquake { return (3 << 8) | RetroDevice.analog }
        guard self == .dolphin else { return nil }
        // Dolphin's ids: 1 is a GameCube pad, (3 << 8) | 1 a Wii Remote with a Nunchuk. With the Nunchuk
        // the core maps: left stick = Nunchuk stick, right stick = pointer, A = A, B = B, X = C, Y = Z,
        // d-pad = d-pad, L = minus, R = plus, Start = 1, Select = 2, R2 = shake Remote, L2 = shake Nunchuk.
        return system == .wii ? (3 << 8) | 1 : 1
    }

    /// Environment variables to set before the core creates its Vulkan instance.
    var driverEnvironment: [String: String] {
        // Dolphin rewrites descriptor sets for every draw, which MoltenVK makes very slow with Metal argument buffers.
        self == .dolphin ? ["MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS": "0"] : [:]
    }

    /// A folder of support files the core expects inside the system directory, shipped in the app bundle.
    var bundledAssets: (resource: String, folder: String)? {
        switch self {
        case .ppsspp: ("ppsspp_assets", "PPSSPP")
        // Holds "Sys": per-game settings, fonts and the Wii system data.
        case .dolphin: ("dolphin_assets", "dolphin-emu")
        default: nil
        }
    }

    /// Option values Texel sets unless the player has chosen otherwise.
    var optionDefaults: [String: String] {
        switch self {
        case .flycast:
            // The app paces cores by their frame rate. With Flycast's threaded rendering one retro_run lasts until
            // the game's next new picture, so scenes drawn below 60 fps ran several times too fast (found by Texel
            // 1.0.7). One vblank per call keeps real time.
            return ["reicast_internal_resolution": "640x480", "reicast_device_port1_slot1": "VMU",
                    "reicast_per_content_vmus": "All VMUs",
                    "reicast_threaded_rendering": "disabled", "reicast_vblank_pacing": "enabled"]
        case .pcsx:
            return ["pcsx_rearmed_bios": "auto"]
        case .beetleSaturn:
            // Interpreters only: iOS doesn't let an app write executable code. The core's JIT options are x86 and
            // Linux/Android only and fall back on their own, but say so rather than rely on it.
            return ["beetle_saturn_jit_scu": "disabled", "beetle_saturn_jit_scsp": "disabled", "beetle_saturn_sh2_jit": "disabled"]
        case .mame:
            // MAME turns upright (vertical) games itself, so the picture arrives already standing and the frontend never
            // has to rotate it. No software lists (arcade only), no mouse (fingers press the on-screen buttons instead),
            // and the default button order (1 to 6 on B, A, Y, X, L, R), which the on-screen layout labels.
            return ["mame_rotation_mode": "internal", "mame_softlists_enable": "disabled", "mame_mouse_enable": "disabled",
                    "mame_buttons_profiles": "disabled", "mame_cheats_enable": "disabled", "mame_boot_to_osd": "disabled"]
        case .virtualJaguar:
            // Speed first: the core's HLE BIOS (no boot animation, never a BIOS file), the Fast blitter (the older one: much
            // cheaper than the Accurate one, which a few games need), and none of the per-title enhancements that render
            // at 2x or in true colour. RISC idle-loop skipping stays on (the core's default; bit-exact). The crash watchdog
            // only writes to the log. Frameskip stays off: this frontend reports no audio buffer state for it to use.
            return ["virtualjaguar_bios": "disabled", "virtualjaguar_usefastblitter": "enabled",
                    "virtualjaguar_risc_idle_skip": "enabled", "virtualjaguar_enhancement_profile": "performance",
                    "virtualjaguar_internal_resolution": "1x", "virtualjaguar_true_color": "disabled",
                    "virtualjaguar_crash_detect": "disabled", "virtualjaguar_frameskip": "disabled",
                    "virtualjaguar_alt_inputs": "disabled"]
        case .yabause:
            // Yabause only runs when System has no Saturn BIOS, and then it starts its built-in stand-in BIOS by itself
            // (libretro.c). Forcing that BIOS is left off, the core's default.
            return ["yabause_force_hle_bios": "disabled"]
        case .gearcoleco:
            // A TV picture is 4:3 (the core's default is square pixels).
            return ["gearcoleco_aspect_ratio": "4:3 DAR"]
        case .sameboy:
            // Super Game Boy games start on the Super Game Boy, with their border and colours; the rest as a Game Boy or Game Boy Color.
            return ["sameboy_model": "Auto (SGB)", "sameboy_border": "Super Game Boy only"]
        case .pokemini:
            // The bare 96 x 64 picture: Kestrel Lab's own screen effects draw the LCD, so the core's dot-matrix filter (and
            // the 4x picture it needs) is left off.
            return ["pokemini_video_scale": "1x"]
        case .melonds:
            return ["melonds_console_mode": "DS", "melonds_touch_mode": "Touch",
                    "melonds_screen_layout": "Top/Bottom", "melonds_use_fw_settings": "disabled"]
        case .melondsDS:
            // The Nintendo Wi-Fi options (network and DNS server) come from OnlinePlay.Launch.
            return NintendoWFC.dsOptions(on: false)
        case .mupen:
            return ["mupen64plus-cpucore": "cached_interpreter", "mupen64plus-rsp-plugin": "hle",
                    "mupen64plus-rdp-plugin": "gliden64", "mupen64plus-ThreadedRenderer": "False",
                    "mupen64plus-43screensize": "320x240", "mupen64plus-alt-map": "True"]
        case .armsx2:
            // Use the same PS2 machine on the device and in simulator picture checks.
            return ["armsx2_renderer": "Vulkan", "armsx2_cpu_mode": "Interpreter", "armsx2_mtvu": "enabled",
                    "armsx2_fast_boot": "enabled", "armsx2_instant_vu1": "enabled",
                    "armsx2_ee_fpu": "Native", "armsx2_gs_queue_mode": "Park",
                    // Kestrel Labs can turn the speed-ups on for every game; a game's own setting is applied after this.
                    "armsx2_speedups": KestrelLabs.ps2SpeedupsEverywhere ? "Enabled" : "Auto"]
        case .ppsspp:
            // "IR JIT" is the core's name for its IR interpreter, which maps no executable memory. It is the
            // mode an App Store build has to use, so it is the default everywhere and what gets measured.
            return [
                "ppsspp_cpu_core": "IR JIT", "ppsspp_backend": "vulkan", "ppsspp_internal_resolution": "960x544",
                "ppsspp_fast_memory": "enabled", "ppsspp_frameskip": "Off",
            ]
        case .dolphin:
            // No recompiler and no executable memory: "5" is the Cached Interpreter, fastmem needs a fault
            // handler and a huge reservation, and DSP HLE avoids the DSP recompiler.
            return [
                "dolphin_cpu_core": "5", "dolphin_fastmem": "disabled", "dolphin_fastmem_arena": "disabled",
                "dolphin_dsp_hle": "enabled", "dolphin_dsp_jit": "disabled", "dolphin_renderer": "Hardware",
                "dolphin_efb_scale": "1", "dolphin_osd_enabled": "disabled",
                // CPU and GPU emulation on one thread. An iPhone has two fast cores, and two emulation threads
                // kept in step spent much of their time waiting on each other; unsynchronised they lost sync.
                "dolphin_main_cpu_thread": "disabled",
                // The Wii pointer follows the libretro pointer device ("2"): a finger on the picture, or the
                // controller's right stick, which Texel turns into the same thing. The core's own stick mode
                // hides the cursor whenever the stick rests.
                // Reading pixels back from the GPU for the game's CPU is very slow on iPhone graphics: turning
                // it off took Super Mario Galaxy gameplay from 23 to 32 fps. A few games use it for aiming.
                "dolphin_efb_access_enable": "disabled",
                "dolphin_ir_mode": "2",
                "dolphin_ir_pitch": "35",
            ]
        case .play:
            // Native resolution: the interpreter leaves little time to spare, and frames are read back.
            return ["play_res_multi": "1x", "play_presentation_mode": "Fit Screen", "play_bilinear_filtering": "false"]
        case .azahar:
            // The core is built without any code generator (no Dynarmic, no shader JIT), so there is no JIT
            // option to turn off: the choice is between its two interpreters. Vulkan runs on MoltenVK.
            // The disk shader cache is on: compiled shaders are kept in the core's system folder, so a game only
            // stutters the first time it meets a shader (patch 0011 also compiles new ones off the frame).
            // The simulator's Metal driver has no texture buffers, which the Vulkan renderer needs for its
            // lookup tables (it aborts in MoltenVK's MVKBufferView::getMTLTexture), so the simulator uses the
            // core's software renderer.
            #if targetEnvironment(simulator)
            let renderer = "Software"
            #else
            let renderer = "Vulkan"
            #endif
            return [
                "citra_use_fastinterp": "enabled", "citra_graphics_api": renderer, "citra_resolution_factor": "1",
                "citra_layout_option": "default", "citra_large_screen_proportion": "2.00", "citra_use_disk_shader_cache": "enabled",
                // The right stick is the New 3DS C-stick only. Azahar's default also moves a touch cursor with it
                // (R3 taps), which a phone doesn't need: fingers touch the bottom screen directly.
                "citra_analog_function": "c_stick",
            ]
        case .swanstation, .beetlePSX, .desmume, .geargrafx, .gpsp:
            return Self.alternateOptionDefaults(for: self)
        case _ where isComputer:
            return Computers.optionDefaults(for: self)
        case .scummvm, .prboom, .tyrquake, .ecwolf, .nxengine, .easyrpg:
            return Engines.optionDefaults(for: self)
        default:
            return [:]
        }
    }

    /// Option values that depend on the console as well as the core, for cores that run more than one console. `file` is
    /// the game about to start. Empty for every other core.
    func optionDefaults(for system: GameSystem, file: URL) -> [String: String] {
        switch self {
        case .mgba where system == .gb || system == .gbc:
            // mGBA would start a Super Game Boy game (one flagged in its header for the SGB) as a Super Game Boy. Without
            // the SGB's own startup code that can leave the screen black (Donkey Kong '94 masks the picture while it sends
            // its border). SameBoy is the engine for Super Game Boy borders, so on mGBA these run as a plain Game Boy;
            // Game Boy Color games and the rest keep the core's own choice.
            guard let handle = try? FileHandle(forReadingFrom: file) else { return [:] }
            defer { try? handle.close() }
            guard let header = try? handle.read(upToCount: 0x150), header.count >= 0x14C else { return [:] }
            let bytes = [UInt8](header)
            let colour = bytes[0x143] & 0x80 != 0
            let superGameBoy = bytes[0x146] == 0x03 && bytes[0x14B] == 0x33
            return superGameBoy && !colour ? ["mgba_gb_model": "Game Boy"] : [:]
        case .blastem:
            // BlastEm works the console out from the file; a game filed under another console (a .bin, say) runs as the
            // console it is filed under. The Sega CD stays on Auto, which also finds 32X CD discs.
            switch system {
            case .genesis: return ["blastem_system_type": "gen"]
            case .masterSystem: return ["blastem_system_type": "sms"]
            case .gameGear: return ["blastem_system_type": "gg"]
            case .sg1000: return ["blastem_system_type": "sg1000"]
            case .sega32x: return ["blastem_system_type": "32x"]
            default: return [:]
            }
        case .gearsystem:
            // Gearsystem tells the consoles apart by file extension (.gg, .sg) and its own list of games. A game the
            // player filed under another console, or a plain .bin, runs as the console it is filed under.
            let ext = file.pathExtension.lowercased()
            var options: [String: String] = [:]
            switch system {
            case .gameGear where ext != "gg": options["gearsystem_system"] = "Game Gear (2 ASIC)"
            case .sg1000 where !["sg", "mv"].contains(ext): options["gearsystem_system"] = "SG-1000 / Multivision"
            case .masterSystem where ["gg", "sg", "mv"].contains(ext): options["gearsystem_system"] = "Master System / Mark III"
            default: break
            }
            // A TV picture is 4:3; the Game Gear's screen has square pixels (the core's default, 1:1).
            if system != .gameGear { options["gearsystem_aspect_ratio"] = "4:3 DAR" }
            // The boot ROM runs when the player added theirs in System files (bios.sms, bios.gg); the core leaves it off.
            let folder = URL.applicationSupportDirectory.appending(path: "System", directoryHint: .isDirectory)
            let fm = FileManager.default
            if system == .masterSystem, fm.fileExists(atPath: folder.appending(path: "bios.sms").path) { options["gearsystem_bios_sms"] = "Enabled" }
            if system == .gameGear, fm.fileExists(atPath: folder.appending(path: "bios.gg").path) { options["gearsystem_bios_gg"] = "Enabled" }
            return options
        case .pceFast, .supergrafx:
            // CD games boot through a System Card from the player's own console. Use whichever one is in System files,
            // the later cards first (version 3 runs nearly every CD game). Without one the core runs HuCards only.
            // Beetle SuperGrafx (a PC Engine game can choose it in Settings › Emulator cores) takes the same card names
            // under its own option.
            let folder = URL.applicationSupportDirectory.appending(path: "System", directoryHint: .isDirectory)
            guard let card = Self.pceSystemCards.first(where: { FileManager.default.fileExists(atPath: folder.appending(path: $0.file).path) })
            else { return [:] }
            let key = self == .supergrafx ? "sgx_cdbios" : "pce_fast_cdbios"
            return [key: card.option]
        case .geargrafx:
            // Geargrafx (a PC Engine game can choose it in Settings › Emulator cores) opens syscard1-3.pce only, the
            // later cards first.
            let folder = URL.applicationSupportDirectory.appending(path: "System", directoryHint: .isDirectory)
            let cards = [("syscard3.pce", "System Card 3"), ("syscard2.pce", "System Card 2"), ("syscard1.pce", "System Card 1")]
            guard let card = cards.first(where: { FileManager.default.fileExists(atPath: folder.appending(path: $0.0).path) }) else { return [:] }
            return ["geargrafx_cdrom_bios": card.1]
        case .geolith:
            // AES when the player added aes.zip, otherwise the arcade MVS; the Neo Geo CDZ for discs (NeoGeo).
            return NeoGeo.coreOptions(for: file)
        case .a5200:
            // The player's own 5200 BIOS when it is in System files, otherwise the core's built-in Altirra 5200 OS
            // (open source, runs most games). The core's default asks for the real one and shows an error without it.
            let folder = URL.applicationSupportDirectory.appending(path: "System", directoryHint: .isDirectory)
            let official = FileManager.default.fileExists(atPath: folder.appending(path: "5200.rom").path)
            return ["a5200_bios": official ? "official" : "internal"]
        case .vb:
            // One picture, not two: the left eye's, flat, in the console's own red on black. Beetle VB's default is
            // side-by-side for a headset; its "anaglyph" mode with no colour preset gives the single eye.
            // Its VR option (on by default) would hand both eyes to a frontend that shows stereo; this one doesn't.
            return ["vb_3dmode": "anaglyph", "vb_anaglyph_preset": "disabled", "vb_color_mode": "black & red",
                    "vb_vr": "disabled", "vb_right_analog_to_digital": "enabled"]
        case .zcdi:
            // zcdi starts on the NTSC BIOS (cdi200.rom); with only the PAL one (cdi220b.rom) in System files, on that.
            let folder = URL.applicationSupportDirectory.appending(path: "System", directoryHint: .isDirectory)
            let ntsc = FileManager.default.fileExists(atPath: folder.appending(path: "cdi200.rom").path)
            let pal = FileManager.default.fileExists(atPath: folder.appending(path: "cdi220b.rom").path)
            return ["zcdi_preferred_bios": !ntsc && pal ? "pal" : "ntsc"]
        case .puae where system == .cd32:
            // A CD32 disc starts on a CD32 (PUAE's preset: Kickstart 3.1 with its extended ROM, the CD32 pad), never AROS,
            // which can't run CD32 games; the player's own kick40060.CD32 and kick40060.CD32.ext are in System files.
            return ["puae_model": "CD32", "puae_model_cd": "CD32", "puae_kickstart": "auto"]
        case _ where isComputer:
            // PUAE: AROS without a Kickstart of the player's own; the second set's machine and video choices (Computers).
            return Computers.optionDefaults(for: self, file: file)
        case .mame:
            // Light-gun games (American Laser Games, Laser Ghost...) read the libretro light gun, which a finger on the
            // picture aims and fires (`GameInput.aimGun`). Reload shots go to the bottom right corner, off the picture
            // (some games ignore a reload at the top left).
            guard ArcadeSets.set(for: file)?.usesLightgun == true else { return [:] }
            return ["mame_lightgun_mode": "lightgun", "mame_lightgun_offscreen_mode": "fixed (bottom right)"]
        default:
            return [:]
        }
    }

    /// The System Cards Beetle PCE Fast opens from the system folder, with the value of its pce_fast_cdbios option, best
    /// first (mednafen's pce_fast/pce.cpp and libretro.cpp).
    static let pceSystemCards: [(file: String, option: String)] = [
        ("syscard3.pce", "System Card 3"), ("syscard3u.pce", "System Card 3 US"), ("syscard2.pce", "System Card 2"),
        ("syscard2u.pce", "System Card 2 US"), ("syscard1.pce", "System Card 1"), ("gexpress.pce", "Games Express"),
    ]

    /// Shrinks a save state to the bytes that matter. ARMSX2 reports a fixed 68 MB buffer and writes the
    /// real length in the first eight bytes; the core accepts the shortened block back.
    func compactState(_ state: Data) -> Data {
        guard self == .armsx2, state.count > 8 else { return state }
        let length = state.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
        guard length > 0, length <= UInt64(state.count - 8) else { return state }
        return state.prefix(8 + Int(length))
    }
}

/// libretro retains the directory pointer across calls. Keep its UTF-8 storage alive for the session.
final class CoreSaveDirectory {
    let path: UnsafeMutablePointer<CChar>

    init(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let storage = strdup(directory.path) else { throw CocoaError(.fileWriteOutOfSpace) }
        path = storage
    }

    deinit { free(path) }
}

/// The options one core declared, and the value each currently has.
final class CoreOptions {
    private let layoutLock = NSLock()
    private var threeDSLayout: String?
    private var layoutChanged = false
    private var swingEnabled: Bool?
    private var lynxRotation: String?

    /// The Lynx picture's turn (Handy's handy_rot), changed from the in-game menu. The core reads it again when told
    /// options changed, and turns the picture from the next frame.
    func setLynxRotation(_ value: String) {
        layoutLock.withLock {
            if lynxRotation != value { lynxRotation = value; layoutChanged = true }
        }
    }

    func setSwing(_ value: Bool) {
        layoutLock.withLock { swingEnabled = value; layoutChanged = true }
    }

    func setThreeDSLayout(_ value: String) {
        layoutLock.withLock {
            if threeDSLayout != value { threeDSLayout = value; layoutChanged = true }
        }
    }

    func consumeLayoutChange() -> Bool {
        layoutLock.withLock {
            defer { layoutChanged = false }
            return layoutChanged
        }
    }
    struct Option {
        let key: String
        let title: String
        let values: [String]
        let defaultValue: String
    }

    private(set) var options: [Option] = []
    private var presets: [String: String] = [:]
    private var strings: [String: UnsafeMutablePointer<CChar>] = [:]
    /// An online match: options that change what the game does come from the match (the presets), never from this
    /// phone's own choices, so both players' games run the same way.
    private let netplay: Bool

    init(presets: [String: String] = [:], netplay: Bool = false) {
        self.presets = presets
        self.netplay = netplay
    }

    deinit {
        strings.values.forEach { free($0) }
    }

    /// The player's choice (also settable as a launch argument, `-coreOption.<key> <value>`), then
    /// Texel's preset, then the core's default.
    func value(for key: String) -> String? {
        if key == "handy_rot", let value = layoutLock.withLock({ lynxRotation }) { return value }
        if key == "dolphin_swing_modifier", let enabled = layoutLock.withLock({ swingEnabled }) { return enabled ? "None" : "Disabled" }
        if key == "citra_layout_option", let value = layoutLock.withLock({ threeDSLayout }) {
            // The top-right arrangement is the core's Large Screen layout with its small screen moved up.
            return value == DualScreenLayout.touchTopRightOption ? "large_screen" : value
        }
        if key == "citra_small_screen_position", let value = layoutLock.withLock({ threeDSLayout }) {
            return value == DualScreenLayout.touchTopRightOption ? "top_right" : "bottom_right"
        }
        if key == "citra_large_screen_proportion", let value = layoutLock.withLock({ threeDSLayout }) {
            return value == DualScreenLayout.touchTopRightOption ? "1.50" : "2.00"
        }
        // Nintendo Wi-Fi on the DS (NintendoWFC.dsOptions): always the app's values, never a stored choice, and the DNS
        // server even when it isn't one of the few the core lists, so a DS game only ever asks the chosen community.
        if key == "melonds_network_mode" || key == "melonds_firmware_wfc_dns", let forced = presets[key] { return forced }
        let option = options.first { $0.key == key }
        let own = netplay && !Netplay.isLocalOption(key) ? nil : UserDefaults.standard.string(forKey: "coreOption.\(key)")
        for candidate in [own, presets[key]] {
            if let candidate, option == nil || option!.values.contains(candidate) { return candidate }
        }
        return option?.defaultValue
    }

    /// The same value as a C string that stays valid until the options are replaced.
    func pointer(for key: String) -> UnsafePointer<CChar>? {
        guard let value = value(for: key) else { return nil }
        let slot = key + "=" + value
        if let existing = strings[slot] { return UnsafePointer(existing) }
        let made = strdup(value)!
        strings[slot] = made
        return UnsafePointer(made)
    }

    /// Reads `struct retro_core_options_v2`.
    func declare(v2 data: UnsafeRawPointer) {
        guard let definitions = data.load(fromByteOffset: 8, as: UnsafeRawPointer?.self) else { return }
        // One definition: six strings, 128 (value, label) pairs, then the default value.
        let pointer = MemoryLayout<UnsafeRawPointer?>.stride
        let stride = (6 + 128 * 2 + 1) * pointer
        func string(_ base: UnsafeRawPointer, _ offset: Int) -> String? {
            base.load(fromByteOffset: offset, as: UnsafePointer<CChar>?.self).map { String(cString: $0) }
        }
        var found: [Option] = []
        var entry = definitions
        while let key = string(entry, 0) {
            var values: [String] = []
            for index in 0..<128 {
                guard let value = string(entry, (6 + index * 2) * pointer) else { break }
                values.append(value)
            }
            let fallback = string(entry, (6 + 256) * pointer) ?? values.first ?? ""
            found.append(Option(key: key, title: string(entry, pointer) ?? key, values: values, defaultValue: fallback))
            entry += stride
        }
        options = found
    }

    /// Reads the older `struct retro_variable` list, whose values are "Title; first|second|third".
    func declare(legacy data: UnsafeRawPointer) {
        var found: [Option] = []
        var entry = data.assumingMemoryBound(to: RetroVariable.self)
        while let key = entry.pointee.key, let value = entry.pointee.value {
            let text = String(cString: value)
            let parts = text.split(separator: ";", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let values = (parts.count > 1 ? parts[1] : "").split(separator: "|").map(String.init)
            found.append(Option(key: String(cString: key), title: parts.first ?? "", values: values, defaultValue: values.first ?? ""))
            entry += 1
        }
        options = found
    }
}

/// A core's rumble request, on its own thread: one motor of one player port (`ControllerRumble`).
private let rumbleCallback: retro_set_rumble_state_t = { port, effect, strength in
    let value = Float(strength) / 65535
    return effect == RETRO_RUMBLE_STRONG
        ? ControllerRumble.shared.set(port: Int(port), strong: value, weak: nil)
        : ControllerRumble.shared.set(port: Int(port), strong: nil, weak: value)
}

/// What the environment callback forwards here: everything the original software-only frontend did not answer.
enum LibretroHost {
    private(set) static var options = CoreOptions()
    private static var kind: LibretroCore.Kind?
    private(set) static var discs: retro_disk_control_callback?
    /// The last on-screen message the core asked for (RETRO_ENVIRONMENT_SET_MESSAGE). The 3DS core says this way why a
    /// game didn't load; `ThreeDSLoadProblem` turns it into plain words for the problem screen.
    private(set) static var lastCoreMessage: String?

    /// The Vulkan driver shipped in the app, loaded the first time a core needs it.
    private static let vulkanPath = (Bundle.main.privateFrameworksPath ?? "") + "/MoltenVK.framework/MoltenVK"

    /// Call before `retro_set_environment` for each new game.
    /// `exactOptions`: the presets are `overrides` alone, without Kestrel Lab's own defaults for the core (a game joining
    /// a PC's room plays with the host's options and the core's defaults, as the PC does).
    static func prepare(for kind: LibretroCore.Kind, overrides: [String: String] = [:], netplay: Bool = false, exactOptions: Bool = false) {
        let presets = exactOptions ? overrides : kind.optionDefaults.merging(overrides) { _, chosen in chosen }
        options = CoreOptions(presets: presets, netplay: netplay)
        self.kind = kind
        discs = nil
        lastCoreMessage = nil
        // A memory map belongs to the game that sent it; never let the next game read through an old one.
        kra_set_memory_map(nil)
        // Some cores need support files (fonts, compatibility lists) in the system directory.
        if let assets = kind.bundledAssets {
            let fm = FileManager.default
            let system = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("System", isDirectory: true)
            let target = system.appendingPathComponent(assets.folder, isDirectory: true)
            if !fm.fileExists(atPath: target.path) {
                try? fm.createDirectory(at: system, withIntermediateDirectories: true)
                // Shipped compressed (smaller download) and unpacked here once; older builds carried the folder itself.
                if BundledArchive.contains(assets.resource) {
                    do { try BundledArchive.expand(assets.resource, into: target) }
                    catch { NSLog("texel-emu couldn't unpack %@: %@", assets.resource, error.localizedDescription) }
                } else if let source = Bundle.main.url(forResource: assets.resource, withExtension: nil) {
                    try? fm.copyItem(at: source, to: target)
                }
            }
        }
        texel_log_set_sink { level, message in
            guard let message else { return }
            // Debug and info lines are for development; warnings and errors are always kept.
            #if !DEBUG
            guard level >= 2 else { return }
            #endif
            // Kept for crash reports (CrashReport.swift): the last lines, also after a crash.
            if level >= 1 { CoreLogBuffer.shared.append(level: level, message) }
            NSLog("texel-core [%@] %@", ["debug", "info", "warn", "error"][Int(max(0, min(3, level)))], String(cString: message))
        }
        texel_hw_reset()
        if kind.usesHardwareRender {
            // Cores that load Vulkan themselves look for it by name; on iOS it is inside the app bundle.
            setenv("LIBVULKAN_PATH", vulkanPath, 1)
            kind.driverEnvironment.forEach { setenv($0.key, $0.value, 1) }
            if !texel_hw_load_vulkan(vulkanPath) {
                NSLog("texel-emu hardware render unavailable: %@", String(cString: texel_hw_last_error()))
            }
        }
    }

    /// Returns nil for commands nothing here answers.
    static func environment(_ command: UInt32, _ data: UnsafeMutableRawPointer?) -> Bool? {
        switch command {
        case UInt32(RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER) where kind == .flycast || kind == .beetlePSX:
            // Flycast's iOS build supports GLES only, even if an earlier game loaded MoltenVK. Beetle PSX HW is built
            // with only its OpenGL ES 3 renderer.
            guard let data else { return false }
            data.storeBytes(of: UInt32(RETRO_HW_CONTEXT_OPENGLES3.rawValue), as: UInt32.self)
            return true
        case 25 | 0x10000 where kind == .dolphin:
            guard let data else { return false }
            let sensors = retro_sensor_interface(set_sensor_state: { port, action, _ in
                WiiPhoneMotion.shared.request(port: port, action: UInt32(action.rawValue))
            }, get_sensor_input: { port, id in WiiPhoneMotion.shared.value(port: port, id: id) })
            data.storeBytes(of: sensors, as: retro_sensor_interface.self)
            return true
        case 25 | 0x10000 where kind == .azahar:
            // The 3DS's gyroscope and accelerometer, from the phone or player 1's controller.
            guard let data else { return false }
            let sensors = retro_sensor_interface(set_sensor_state: { port, action, _ in
                HandheldMotion.shared.request(port: port, action: UInt32(action.rawValue))
            }, get_sensor_input: { port, id in HandheldMotion.shared.value(port: port, id: id) })
            data.storeBytes(of: sensors, as: retro_sensor_interface.self)
            return true
        case 57 where kind == .dolphin || kind?.isComputer == true: // GET_DISK_CONTROL_INTERFACE_VERSION
            data?.storeBytes(of: UInt32(1), as: UInt32.self)
            return data != nil
        // The extended interface starts with the basic one's fields, which are all this reads. The computers' disks
        // (a .m3u of floppies) change through it too.
        case 58 where kind == .dolphin || kind?.isComputer == true, 13 where kind == .pcsx || kind == .swanstation || kind == .beetlePSX || kind?.isComputer == true: // RETRO_ENVIRONMENT_SET_DISK_CONTROL_INTERFACE
            guard let data else { return false }
            discs = data.load(as: retro_disk_control_callback.self)
            return true
        case RetroEnv.getCoreOptionsVersion:
            data?.storeBytes(of: 2, as: UInt32.self)
            return true
        case RetroEnv.setCoreOptionsV2:
            if let data { options.declare(v2: data) }
            return true
        case RetroEnv.setCoreOptionsV2Intl:
            // { us, local }: the English table is always present.
            if let table = data?.load(as: UnsafeRawPointer?.self) { options.declare(v2: table) }
            return true
        case RetroEnv.setVariables:
            if let data { options.declare(legacy: data) }
            return true
        case RetroEnv.getVariable:
            guard let variable = data?.assumingMemoryBound(to: RetroVariable.self), let key = variable.pointee.key else { return false }
            variable.pointee.value = options.pointer(for: String(cString: key))
            return variable.pointee.value != nil
        case RetroEnv.setSupportNoGame:
            return true
        case UInt32(RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE) where ControllerRumble.shared.isOn:
            // Controller rumble (ControllerRumble), offered only when it is on for this game; otherwise unanswered as before.
            guard let data else { return false }
            data.storeBytes(of: retro_rumble_interface(set_rumble_state: rumbleCallback), as: retro_rumble_interface.self)
            return true
        case 38 where kind == .melondsDS: // RETRO_ENVIRONMENT_GET_USERNAME: this phone's id, for the DS's Wi-Fi MAC address
            data?.storeBytes(of: NintendoWFC.dsUsernamePointer, as: UnsafePointer<CChar>?.self)
            return data != nil
        case 38 where kind == .ppsspp: // RETRO_ENVIRONMENT_GET_USERNAME: the nickname for online play (OnlinePlay)
            guard let data, let name = OnlinePlay.pspNicknamePointer else { return false }
            data.storeBytes(of: name, as: UnsafePointer<CChar>?.self)
            return true
        case RetroEnv.setGeometry where kind == .azahar:
            // The core announces its two-screen layout this way. The size itself arrives with each frame.
            return true
        case UInt32(RETRO_ENVIRONMENT_SET_MEMORY_MAPS) where RetroAchievements.signedIn:
            // Where the game's memory is, for RetroAchievements. Not answered when signed out, as before.
            kra_set_memory_map(data?.assumingMemoryBound(to: retro_memory_map.self))
            return true
        case 6 where kind == .azahar: // RETRO_ENVIRONMENT_SET_MESSAGE: { const char *msg; unsigned frames; }
            if let text = data?.load(as: UnsafePointer<CChar>?.self) { lastCoreMessage = String(cString: text) }
            return true
        default:
            guard let data else { return nil }
            let answer = texel_hw_environment(command, data)
            return answer < 0 ? nil : answer != 0
        }
    }

    /// The layer a hardware-rendered core presents into. It exists before any view does, because the
    /// core needs a surface while it loads.
    static func makeLayer(directPS2: Bool = false) -> CAMetalLayer {
        let layer = directPS2 ? PS2MetalLayer() : CAMetalLayer()
        layer.isOpaque = true
        layer.framebufferOnly = true
        layer.pixelFormat = .bgra8Unorm
        layer.drawableSize = directPS2 ? PS2MetalLayer.output : CGSize(width: 1280, height: 896)
        return layer
    }
}

/// The view behind the game picture. For software cores its own layer shows the frames; for
/// hardware-rendered cores it hosts the session's Metal layer and keeps it the right size.
final class GameSurfaceView: PictureSurfaceView {
    /// Set for cores with a touch screen: touches on the picture are reported to the core as a pointer.
    weak var pointerInput: GameInput? {
        didSet {
            if oldValue !== pointerInput { releaseTouches(from: oldValue) }
            isUserInteractionEnabled = pointerInput != nil
        }
    }

    /// The part of the picture touches map to, when not the part shown (`layer.contentsRect`).
    var pointerCrop: CGRect?

    var tracksBothPanels = false {
        didSet {
            guard oldValue != tracksBothPanels else { return }
            releaseTouches(from: pointerInput)
            isMultipleTouchEnabled = tracksBothPanels || aimsLightgun || rightClickInput != nil
        }
    }

    /// Arcade light-gun games: a finger on the picture aims there and holds the trigger; a second finger (or two
    /// fingers together) reloads, which is a shot off the picture.
    var aimsLightgun = false {
        didSet {
            guard oldValue != aimsLightgun else { return }
            releaseTouches(from: pointerInput)
            isMultipleTouchEnabled = tracksBothPanels || aimsLightgun || rightClickInput != nil
        }
    }

    private var frontTouch: UITouch?
    private var rearTouch: UITouch?

    /// ScummVM: a second finger on the picture (or two landing together) is a right click at the cursor, through the
    /// mouse's right button (Tools/patches/scummvm-0001). Set for ScummVM only.
    var rightClickInput: ComputerInput? {
        didSet {
            guard rightClickInput !== oldValue else { return }
            rightClicked = false
            isMultipleTouchEnabled = tracksBothPanels || aimsLightgun || rightClickInput != nil
        }
    }
    /// After a two-finger right click, touches are ignored until every finger has lifted.
    private var rightClicked = false

    private func releaseTouches(from input: GameInput?) {
        if frontTouch != nil, aimsLightgun { input?.releaseGun() }
        if frontTouch != nil, !aimsLightgun { input?.setPointer(x: 0.5, y: 0.5, pressed: false) }
        if rearTouch != nil { input?.setRearPointer(x: 0.5, y: 0.5, pressed: false) }
        frontTouch = nil
        rearTouch = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { releaseTouches(from: pointerInput) }
    }

    private func update(_ touch: UITouch, pressed: Bool) {
        guard let pointerInput, bounds.width > 0, bounds.height > 0 else { return }
        let point = touch.location(in: self)
        let crop = pointerCrop ?? layer.contentsRect
        let x = Float(crop.minX + point.x / bounds.width * crop.width)
        let y = Float(crop.minY + point.y / bounds.height * crop.height)
        if aimsLightgun {
            if touch === frontTouch { pointerInput.aimGun(x: x, y: y, trigger: pressed) }
            return
        }
        if touch === frontTouch { pointerInput.setPointer(x: x, y: y, pressed: pressed) }
        else if touch === rearTouch { pointerInput.setRearPointer(x: x, y: y, pressed: pressed) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let mouse = rightClickInput {
            if rightClicked { return }
            if frontTouch != nil || touches.count > 1 {
                // The right button first, so the core never takes the first finger's lift for a click.
                mouse.click(right: true)
                if let frontTouch { update(frontTouch, pressed: false) }
                frontTouch = nil
                rightClicked = true
                return
            }
        }
        if aimsLightgun {
            // Two fingers landing together reload without firing; a finger added to a held one reloads too.
            if frontTouch != nil || touches.count > 1 {
                pointerInput?.reloadGun()
                return
            }
            frontTouch = touches.first
            if let touch = frontTouch { update(touch, pressed: true) }
            return
        }
        // For fingers landing together, give the leftmost the first slot. An existing
        // finger keeps its panel when the other lifts or crosses its position.
        let ordered = touches.sorted { lhs, rhs in
            if lhs.timestamp != rhs.timestamp { return lhs.timestamp < rhs.timestamp }
            return lhs.location(in: self).x < rhs.location(in: self).x
        }
        for touch in ordered {
            if frontTouch == nil { frontTouch = touch }
            else if tracksBothPanels && rearTouch == nil { rearTouch = touch }
            else { continue }
            update(touch, pressed: true)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { update(touch, pressed: true) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if rightClicked {
            let down = event?.allTouches?.filter { $0.view === self && $0.phase != .ended && $0.phase != .cancelled } ?? []
            if down.isEmpty { rightClicked = false }
            return
        }
        for touch in touches {
            update(touch, pressed: false)
            if touch === frontTouch { frontTouch = nil }
            if touch === rearTouch { rearTouch = nil }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }

    var hardwareLayer: CALayer? {
        didSet {
            if hardwareLayer !== oldValue, oldValue?.superlayer === layer { oldValue?.removeFromSuperlayer() }
            if let hardwareLayer, hardwareLayer.superlayer !== layer { layer.addSublayer(hardwareLayer) }
            else if hardwareLayer === oldValue { return }
            setNeedsLayout()
        }
    }

    // MARK: Screen effect (software-rendered frames)

    private var effectLayer: ScreenEffectLayer?
    /// The last frame shown through the effect, to draw again after a resize, a new crop or a new effect.
    private var effectFrame: CGImage?

    /// Draws this surface's frames through a screen effect, or plainly for `.none`. Hardware-rendered cores
    /// present on their own layer and ignore it (the PSP's effect is drawn by TexelHardwareRender.c).
    func setScreenEffect(_ effect: ScreenEffect, parameters: SIMD4<Float>) {
        let wanted = hardwareLayer == nil ? effect : .none
        if wanted == .none {
            guard let effectLayer else { return }
            effectLayer.removeFromSuperlayer()
            self.effectLayer = nil
            if layer.contents == nil, let effectFrame { layer.contents = effectFrame }
            effectFrame = nil
            return
        }
        if effectLayer?.effect == wanted, effectLayer?.parameters == parameters { return }
        let effectLayer = effectLayer ?? ScreenEffectLayer()
        effectLayer.configure(wanted, parameters: parameters)
        if effectLayer.superlayer !== layer {
            layer.addSublayer(effectLayer)
            self.effectLayer = effectLayer
            if let contents = layer.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID {
                effectFrame = (contents as! CGImage)
            }
            setNeedsLayout()
        }
        redrawEffect()
    }

    /// Shows a software frame: through the effect when there is one, else as the layer's image.
    static func show(_ image: CGImage, on layer: CALayer?) {
        guard let layer else { return }
        if let view = layer.delegate as? GameSurfaceView, let effectLayer = view.effectLayer {
            view.effectFrame = image
            if effectLayer.draw(image, crop: layer.contentsRect) {
                if layer.contents != nil { layer.contents = nil }
                return
            }
        }
        layer.contents = image
    }

    /// Draws the last frame again (the crop or size changed).
    func redrawEffect() {
        guard let effectLayer, let effectFrame else { return }
        if effectLayer.draw(effectFrame, crop: layer.contentsRect) { layer.contents = nil }
    }

    private func layoutEffect() {
        guard let effectLayer, bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.screen.scale ?? traitCollection.displayScale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectLayer.frame = bounds
        effectLayer.contentsScale = scale
        effectLayer.drawableSize = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        CATransaction.commit()
        redrawEffect()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutEffect()
        guard let metal = hardwareLayer as? CAMetalLayer, metal.superlayer === layer, bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.screen.scale ?? traitCollection.displayScale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metal.frame = bounds
        metal.contentsScale = scale
        let pixels = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        metal.drawableSize = metal is PS2MetalLayer ? PS2MetalLayer.outputSize(for: pixels) : pixels
        CATransaction.commit()
        if metal is SecondaryMetalLayer {
            texel_hw_set_second_drawable_size(UInt32(metal.drawableSize.width), UInt32(metal.drawableSize.height))
        } else {
            texel_hw_set_drawable_size(UInt32(metal.drawableSize.width), UInt32(metal.drawableSize.height))
        }
    }
}

/// TV mode's second hardware picture (a split 3DS): sized through `texel_hw_set_second_drawable_size`.
final class SecondaryMetalLayer: CAMetalLayer {}
