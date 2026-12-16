import SwiftUI

/// The colours of a built-in on-screen controller. Which buttons exist, and where, comes from the system's `PadSpec`.
struct PadStyle: Identifiable, Equatable {
    var id: String
    var name: String
    /// Two-stop shell gradient, or nil for no shell (buttons float over the background).
    var shell: [Color]?
    /// The right-hand Joy-Con's colours when it differs from the left one (`shell`); the Switch only.
    var rightShell: [Color]?
    var shellCorner: CGFloat = 36
    var dpad: Color
    var face: Color
    var faceText: Color
    var key: Color
    var keyText: Color
    /// Lettering printed on the shell, used when labels sit beside the buttons.
    var label: Color
    /// Start and Select as small tilted pills with their names printed underneath.
    var slantedKeys = false
    /// Face-button letters printed beside the buttons instead of on them.
    var labelsOutside = false
    /// Buttons use the brand gradient instead of a flat colour.
    var gradientFaces = false
    /// Original-hardware skins colour each button the way the console did; the others use one colour for all.
    var usesButtonColors = false
    var translucentResin = false
    /// Per-button colours by label, for finishes whose buttons differ from the system's usual ones.
    var faceFill: [String: Color] = [:]
    var faceInk: [String: Color] = [:]
    var stick: Color = Color(hex: 0x3A3C44)
    /// Gaming-handheld lights: a rainbow ring round each stick that turns slowly and breathes.
    var rgbLights = false
    /// Brushed-metal shell (the Kestrel colors' Gold Leaf, Silver and Gunmetal): a fine horizontal grain and a soft band
    /// of reflected light, drawn by `ConsoleShellArtwork`.
    var metallic = false

    /// The console's own buttons in white plastic with grey letters, for the full-screen overlay's White look.
    func whiteButtons(for system: GameSystem) -> PadStyle {
        var s = self
        let white = Color(hex: 0xF3F4F6), ink = Color(hex: 0x7E838D)
        s.dpad = Color(hex: 0xEEEFF2); s.face = white; s.faceText = ink
        s.key = white; s.keyText = ink; s.stick = Color(hex: 0xF4F5F7)
        s.translucentResin = false; s.rgbLights = false; s.metallic = false
        // Every face button white too, whatever colour the console gave it.
        s.faceFill = [:]; s.faceInk = [:]
        for face in PadSpec.spec(for: system).faces { s.faceFill[face.label] = white; s.faceInk[face.label] = ink }
        return s
    }

    static func == (a: PadStyle, b: PadStyle) -> Bool { a.id == b.id && a.name == b.name }

    static let texel = PadStyle(
        id: "texel", name: "Kestrel",
        shell: nil, dpad: .white.opacity(0.18), face: .white.opacity(0.2), faceText: .white,
        key: .white.opacity(0.16), keyText: .white, label: .white, stick: .white.opacity(0.2))

    static let duo = PadStyle(
        id: "duo", name: "Duo graphite",
        shell: [Color(hex: 0x263847), Color(hex: 0x111B25)],
        dpad: Color(hex: 0x425768), face: Color(hex: 0x9BD8E6), faceText: Color(hex: 0x11232C),
        key: Color(hex: 0x405361), keyText: .white, label: .white)

    static let midnight = PadStyle(
        id: "midnight", name: "Midnight",
        shell: [Color(hex: 0x1A1D2A), Color(hex: 0x07080D)],
        dpad: Color(hex: 0x2B3044), face: Theme.u, faceText: .white,
        key: Color(hex: 0x2B3044), keyText: .white, label: .white, gradientFaces: true)

    static let clear = PadStyle(
        id: "clear", name: "Clear",
        shell: [.white.opacity(0.2), .white.opacity(0.07)],
        dpad: .black.opacity(0.55), face: .black.opacity(0.55), faceText: .white,
        key: .black.opacity(0.45), keyText: .white, label: .white, stick: .black.opacity(0.5))

    static let sorbet = PadStyle(
        id: "sorbet", name: "Sorbet",
        shell: [Color(hex: 0xFF8FB6), Color(hex: 0xE2588E)],
        dpad: Color(hex: 0x0E5F68), face: Color(hex: 0x17A5A8), faceText: .white,
        key: Color(hex: 0x0E5F68), keyText: .white, label: .white, stick: Color(hex: 0x0E5F68))

    // Kestrel palettes: four colourways offered on every console, moulded as its own controller (`themed`, which
    // holds the colours actually drawn). Free for everyone.
    static let ember = PadStyle(
        id: "ember", name: "Ember",
        shell: [Color(hex: 0xD9482B), Color(hex: 0x7A1A12)],
        dpad: Color(hex: 0x2A0E0B), face: Color(hex: 0xFFC46B), faceText: Color(hex: 0x4A1406),
        key: Color(hex: 0x2A0E0B), keyText: .white, label: Color(hex: 0xFFE9D6), stick: Color(hex: 0x2A0E0B))

    static let glacier = PadStyle(
        id: "glacier", name: "Glacier",
        shell: [Color(hex: 0xDCEFFA), Color(hex: 0x9CC6E4)],
        dpad: Color(hex: 0x2D4A63), face: Color(hex: 0x2D4A63), faceText: Color(hex: 0xDCEFFA),
        key: Color(hex: 0x3A5A75), keyText: .white, label: Color(hex: 0x1E3448), stick: Color(hex: 0x2D4A63))

    static let plum = PadStyle(
        id: "plum", name: "Plum",
        shell: [Color(hex: 0x7B2D6B), Color(hex: 0x3A0F35)],
        dpad: Color(hex: 0x24081F), face: Color(hex: 0xF2A7D8), faceText: Color(hex: 0x4A1240),
        key: Color(hex: 0x24081F), keyText: .white, label: Color(hex: 0xF7DDF0), stick: Color(hex: 0x24081F))

    static let moss = PadStyle(
        id: "moss", name: "Moss",
        shell: [Color(hex: 0x6E7B3A), Color(hex: 0x3B4420)],
        dpad: Color(hex: 0x1E2310), face: Color(hex: 0xE3D9A6), faceText: Color(hex: 0x3B4420),
        key: Color(hex: 0x1E2310), keyText: .white, label: Color(hex: 0xF0ECD2), stick: Color(hex: 0x262C15))

    /// The Kestrel palettes, offered on every console after its other finishes.
    static let palettes = [ember, glacier, plum, moss]

    /// The skin modelled on a system's own controller: its shell colour, button colours and lettering.
    static func original(for system: GameSystem) -> PadStyle {
        func make(
            shell: [UInt32], corner: CGFloat = 36, dpad: UInt32, face: UInt32, faceText: UInt32 = 0xFFFFFF,
            key: UInt32, keyText: UInt32 = 0xFFFFFF, label: UInt32, slanted: Bool = false, outside: Bool = false, stick: UInt32 = 0x3A3C44
        ) -> PadStyle {
            PadStyle(
                id: "original", name: originalName(for: system),
                shell: shell.map { Color(hex: $0) }, shellCorner: corner, dpad: Color(hex: dpad), face: Color(hex: face),
                faceText: Color(hex: faceText), key: Color(hex: key), keyText: Color(hex: keyText), label: Color(hex: label),
                slantedKeys: slanted, labelsOutside: outside, usesButtonColors: true, stick: Color(hex: stick))
        }
        switch system {
        case .nes:
            return make(shell: [0xD9D8D4, 0xBEBDB9], corner: 16, dpad: 0x1B1B1E, face: 0xD8392F, key: 0x3A3A3E, label: 0xD8392F, outside: true)
        case .snes:
            // Letters are printed on the face plate beside the buttons, not on them.
            return make(shell: [0xD3CFD8, 0xB7B2BF], corner: 60, dpad: 0x55565D, face: 0x4B3FA8, key: 0x5A5A63, label: 0x6E6A7A, slanted: true, outside: true)
        case .genesis:
            // Smooth satin black, letters moulded into the caps, a pale START pill in a dark slot.
            return make(shell: [0x2C2C2F, 0x141415], corner: 54, dpad: 0x2B2B2E, face: 0x2A2A2D, faceText: 0xE2403A,
                        key: 0xB9BABF, keyText: 0x26262A, label: 0xC9CACF)
        case .gb:
            return make(shell: [0xCFCCC2, 0xB2AFA6], corner: 30, dpad: 0x26262A, face: 0xA3215F, key: 0x86838B, label: 0x2B2F86, slanted: true, outside: true)
        case .gbc:
            // A and B and the d-pad arrows are moulded into the dark buttons, not printed beside them.
            return make(shell: [0x8257E0, 0x5631AE], dpad: 0x26232F, face: 0x26232F, faceText: 0xD9CCFF, key: 0x26232F, keyText: 0xD9CCFF, label: 0xE4DAFF, slanted: true)
        case .n64:
            return make(shell: [0xD4D4D8, 0xB2B2B8], corner: 48, dpad: 0x86878E, face: 0x1C5FD6, key: 0xC8232B, label: 0x55555C, stick: 0xE6E7EC)
        case .dreamcast, .ps1:
            return make(shell: [0xC6C7CD, 0xA4A6AE], corner: 50, dpad: 0x2B2C31, face: 0x2B2C31, key: 0x2B2C31, label: 0x4A4C55)
        case .masterSystem:
            // The Master System Control Pad: black, with a black square d-pad, black 1 and 2 buttons with white numbers and
            // red print.
            return make(shell: [0x29292D, 0x111113], corner: 24, dpad: 0x1C1C1F, face: 0x1C1C1F, faceText: 0xEDEDF0,
                        key: 0x3A3A3F, label: 0xD8392F)
        case .sg1000:
            // The SG-1000 II pad: dark grey with red buttons.
            return make(shell: [0x4C4D53, 0x2E2F34], corner: 20, dpad: 0x1E1F22, face: 0xC8312B, key: 0x2A2B2F, label: 0xE7E7EA)
        case .gameGear:
            // The black Game Gear: dark buttons with pale blue numbers and a blue START.
            return make(shell: [0x2C2C31, 0x111114], corner: 44, dpad: 0x1E1E22, face: 0x25263A, faceText: 0xC9D3F2,
                        key: 0x2F57B8, label: 0x8FA6E0)
        case .atari2600:
            // The CX40 joystick and the wood-grain console: black, with the red fire button and silver switches.
            return make(shell: [0x2A2522, 0x13100E], corner: 20, dpad: 0x1C1C1E, face: 0xC8312B, key: 0x8E8F95, keyText: 0x1E1E22,
                        label: 0xE0B77A)
        case .jaguar:
            // The Jaguar pad: black, black C B A buttons with pale letters, grey PAUSE and OPTION, red print.
            return make(shell: [0x26262A, 0x0D0D0F], corner: 50, dpad: 0x1C1C1F, face: 0x1F1F22, faceText: 0xD9DADF,
                        key: 0x5A5B61, keyText: 0xEDEDF0, label: 0xD8392F)
        case .virtualBoy:
            // The Virtual Boy pad: dark grey, black d-pads, grey A and B, red print.
            return make(shell: [0x35363B, 0x18191C], corner: 40, dpad: 0x17171A, face: 0x55565C, faceText: 0xEDEDF0, key: 0x232327,
                        keyText: 0xD5D6DA, label: 0xD8392F)
        case .lynx:
            // The Lynx II: dark grey, a black d-pad, grey A and B, black option buttons.
            return make(shell: [0x3A3B40, 0x1E1F23], corner: 40, dpad: 0x17171A, face: 0x6A6C73, faceText: 0xEDEDF0, key: 0x1C1C20,
                        keyText: 0xD5D6DA, label: 0xE7A33B)
        case .ngp:
            // The Neo Geo Pocket Color in Carbon Black: a silver clicky stick, white A and B.
            return make(shell: [0x2E2F34, 0x141518], corner: 48, dpad: 0xB9BBC2, face: 0xE9E9EC, faceText: 0x24252A, key: 0x55565C,
                        label: 0xC9CACF)
        case .wonderSwan:
            // The WonderSwan Color in pearl white: pale grey X and Y pads, blue-grey A and B.
            return make(shell: [0xEDEDEF, 0xCFD0D5], corner: 36, dpad: 0xA9ABB3, face: 0x7E8798, faceText: 0xFFFFFF, key: 0xA9ABB3,
                        keyText: 0x2B2D33, label: 0x4B5568)
        case .pcEngine:
            // The PC Engine pad: white plastic, a dark d-pad, black I and II buttons, dark SELECT and RUN.
            return make(shell: [0xE6E6E3, 0xC9C9C5], corner: 22, dpad: 0x26262A, face: 0x1E1E21, faceText: 0xEDEDF0,
                        key: 0x4A4B51, label: 0x2A2A2E)
        case .segaCD, .sega32x:
            // The black six-button Genesis pad sold alongside the Sega CD and the 32X: dark caps with red letters, a grey START.
            return make(shell: [0x2A2A2D, 0x121213], corner: 52, dpad: 0x2B2B2E, face: 0x2A2A2D, faceText: 0xE2403A,
                        key: 0x9C9DA3, keyText: 0x202024, label: 0xC9CACF)
        case .arcade:
            // A black control panel; the buttons keep their own arcade colours (PadSpec.arcadeFaces).
            return make(shell: [0x26262B, 0x0E0E10], corner: 40, dpad: 0x1C1C20, face: 0xD8343A, faceText: 0xFFFFFF,
                        key: 0xE9E9EC, keyText: 0x1E1E22, label: 0xC9CACF)
        case .neoGeo, .neoGeoCD:
            // The AES arcade stick and the Neo Geo CD pad: a black body, A to D in red, yellow, green and blue
            // (PadSpec.neoGeoFaces), pale SELECT and START.
            return make(shell: [0x232327, 0x0B0B0D], corner: 34, dpad: 0x1C1C20, face: 0xD8343A, faceText: 0xFFFFFF,
                        key: 0xD9DADF, keyText: 0x1E1E22, label: 0xC9CACF)
        case .saturn:
            // The black Saturn pad: dark grey caps with pale letters, a grey START.
            return make(shell: [0x2E2E33, 0x151517], corner: 52, dpad: 0x2B2B2F, face: 0x3A3A40, faceText: 0xD9DADF,
                        key: 0x8E8F96, keyText: 0x1E1E22, label: 0xC9CACF)
        case .gba:
            return make(shell: [0x5D58C2, 0x3B3690], corner: 44, dpad: 0xDCDDE6, face: 0xDCDDE6, faceText: 0x3B3690, key: 0xC4C6D4, keyText: 0x3B3690, label: 0xFFFFFF)
        case .ps2:
            return make(shell: [0x24252B, 0x0C0D10], corner: 50, dpad: 0x3A3C44, face: 0x3A3C44, key: 0x3A3C44, label: 0xD8D9DE)
        case .gamecube:
            return make(shell: [0x5E52C8, 0x3E3496], corner: 52, dpad: 0xCDCED6, face: 0x19A974, key: 0x8D8FA0, label: 0xFFFFFF, stick: 0xD2D3DA)
        case .nds:
            // Platinum DS Lite: pale silver controls ringed in dark grey, dark grey letters.
            return make(shell: [0xE5E7EC, 0xC3C6CE], corner: 30, dpad: 0xD3D5DA, face: 0xCDCFD5, faceText: 0x50535C, key: 0xCDCFD5,
                        keyText: 0x50535C, label: 0x5B5E68)
        case .psp, .vita:
            // Piano black: glossy black plastic, black buttons with grey symbols and printed names.
            return make(shell: [0x1C1D21, 0x050506], corner: 60, dpad: 0x17181B, face: 0x141518, faceText: 0xB4B6BD, key: 0x17181B,
                        keyText: 0xC8CAD0, label: 0xC8CAD0, stick: 0x2A2B30)
        case .wii:
            // Gloss white with pale caps and light grey lettering, as on the Remote.
            return make(shell: [0xF8F8FA, 0xE1E2E8], corner: 28, dpad: 0xF1F2F5, face: 0xF4F5F8, faceText: 0x8E9198, key: 0xF4F5F8,
                        keyText: 0x8E9198, label: 0x8A90A0, stick: 0xF6F7F9)
        case .n3ds:
            // Aqua Blue: the cross and the buttons in the shell's own blue with pale letters, the Circle Pad a pale
            // lavender disc.
            return make(shell: [0x2191BD, 0x0F5F84], corner: 30, dpad: 0x2797C4, face: 0x2797C4, faceText: 0xE6F4FA, key: 0x1A7FA9,
                        label: 0xE6F4FA, stick: 0xC8C9DA)
        case .wiiu:
            // The GamePad in piano black: glossy black plastic, black caps with grey lettering.
            return make(shell: [0x1C1D21, 0x050506], corner: 40, dpad: 0x17181B, face: 0x141518, faceText: 0xB4B6BD, key: 0x17181B,
                        keyText: 0xC8CAD0, label: 0xC8CAD0, stick: 0x2A2B30)
        case .nintendoSwitch:
            // Neon Blue (left) and Neon Red (right) Joy-Con: black buttons and sticks with white letters, minus and
            // plus moulded in black.
            var style = make(shell: [0x22C3EE, 0x069CCB], corner: 56, dpad: 0x2A2B2F, face: 0x1F2023, faceText: 0xF0F0F2, key: 0x2C2D31,
                             keyText: 0xD5D6DA, label: 0x1C1D20, stick: 0x26272B)
            style.rightShell = [Color(hex: 0xFF5849), Color(hex: 0xE53B2C)]
            return style
        case .intellivision:
            // The Intellivision hand controller: dark brown with gold print, a gold disc, black side action buttons.
            return make(shell: [0x3A2E24, 0x1C150F], corner: 18, dpad: 0xB8923F, face: 0x1C1C1F, faceText: 0xE0C27A,
                        key: 0x2A2A2E, keyText: 0xE0C27A, label: 0xE0C27A)
        case .colecoVision:
            // The ColecoVision controller: black, a black stick, red side buttons, a grey keypad.
            return make(shell: [0x2A2A2E, 0x111113], corner: 18, dpad: 0x1C1C1F, face: 0xC8312B, key: 0x8E8F95, keyText: 0x1E1E22,
                        label: 0xD9DADF)
        case .atari5200:
            // The 5200 controller: black, with red fire buttons and a silver keypad and keys.
            return make(shell: [0x2A2A2E, 0x0F0F11], corner: 20, dpad: 0x1C1C1F, face: 0xC8312B, key: 0x9C9DA3, keyText: 0x1E1E22,
                        label: 0xC9CACF)
        case .atari7800:
            // The ProLine joystick and the 7800's switches: black, red buttons, silver print.
            return make(shell: [0x2A2A2E, 0x101012], corner: 24, dpad: 0x1C1C1F, face: 0xC8312B, key: 0x55565C, label: 0xC9CACF)
        case .pcfx:
            // The PC-FX pad: pale grey, dark buttons, dark SELECT and RUN.
            return make(shell: [0xE3E3E0, 0xC4C4C0], corner: 40, dpad: 0x2A2A2E, face: 0x2A2A2E, faceText: 0xEDEDF0,
                        key: 0x55565C, label: 0x2A2A2E)
        case .pokemonMini:
            // The blue Pokémon Mini: grey A, B and C, a dark grey d-pad.
            return make(shell: [0x4C7FD0, 0x2C5AA6], corner: 30, dpad: 0x3A3C44, face: 0xB9BBC2, faceText: 0x24252A,
                        key: 0x3A3C44, label: 0xFFFFFF)
        // MARK: Home computers
        case .msx:
            // A black MSX joystick: grey stick, red triggers, pale print.
            return make(shell: [0x2A2A2E, 0x111113], corner: 26, dpad: 0x3A3B40, face: 0xC8312B, key: 0x6E6F75, keyText: 0xEDEDF0,
                        label: 0xD9DADF)
        case .c64:
            // The Competition Pro: black body, red fire buttons, a black stick on a grey base.
            return make(shell: [0x2B2B2F, 0x121214], corner: 30, dpad: 0x1C1C1F, face: 0xD02F2A, key: 0x8E8F95, keyText: 0x1E1E22,
                        label: 0xC9CACF)
        case .amiga:
            // Amiga beige: the case's warm off-white, a dark stick, red fire, blue-grey keys.
            return make(shell: [0xE4DFD3, 0xC7C1B2], corner: 30, dpad: 0x2E2E33, face: 0xC8312B, key: 0x7E8798, keyText: 0xFFFFFF,
                        label: 0x4B4F5C)
        case .dos:
            // A PC gamepad in grey: dark grey d-pad and buttons with pale numbers.
            return make(shell: [0x5A5C63, 0x33353A], corner: 40, dpad: 0x2B2C31, face: 0x2B2C31, faceText: 0xE6E7EB, key: 0x2B2C31,
                        keyText: 0xE6E7EB, label: 0xE6E7EB)
        // MARK: Game engines
        case .scummvm, .doom, .quake, .wolf3d, .caveStory, .rpgMaker:
            // A plain black twin-stick pad with pale print, the same for every engine.
            return make(shell: [0x2C2D31, 0x141416], corner: 40, dpad: 0x3A3B40, face: 0x3A3B40, faceText: 0xEDEDF0, key: 0x3A3B40,
                        keyText: 0xEDEDF0, label: 0xD9DADF)
        case .vic20, .c128, .plus4, .pet:
            // Commodore's own joystick (the VIC-1311): black, a red fire button.
            return make(shell: [0x2B2B2F, 0x121214], corner: 30, dpad: 0x1C1C1F, face: 0xD02F2A, key: 0x8E8F95, keyText: 0x1E1E22,
                        label: 0xC9CACF)
        case .zxSpectrum, .zx81:
            // Sinclair black with the Spectrum's rainbow red, yellow and cyan.
            return make(shell: [0x232326, 0x0E0E10], corner: 26, dpad: 0x3A3B40, face: 0xD8322A, faceText: 0xFFFFFF, key: 0x4A4B52,
                        keyText: 0xF2C230, label: 0x35B8D8)
        case .amstradCPC:
            // The CPC's JY2 joystick: black, red fire, the keyboard's green and blue print.
            return make(shell: [0x2A2A2E, 0x111113], corner: 26, dpad: 0x1C1C1F, face: 0xC8312B, key: 0x3C8D4A, keyText: 0xFFFFFF,
                        label: 0x5B8FD9)
        case .atari8bit:
            // The CX40: black, a red fire button, the XL's silver print.
            return make(shell: [0x2A2A2E, 0x0F0F11], corner: 22, dpad: 0x1C1C1F, face: 0xC8312B, key: 0x9C9DA3, keyText: 0x1E1E22,
                        label: 0xC9CACF)
        case .atariST:
            // The ST's grey, a black stick, red fire.
            return make(shell: [0xD9D8D2, 0xB9B8B0], corner: 28, dpad: 0x2E2E33, face: 0xC8312B, key: 0x6E6F75, keyText: 0xFFFFFF,
                        label: 0x3E3F45)
        case .mac:
            // Platinum, as the Macintosh II.
            return make(shell: [0xE4E2DC, 0xC9C7C0], corner: 30, dpad: 0x8E8F95, face: 0x8E8F95, faceText: 0xFFFFFF, key: 0x8E8F95,
                        keyText: 0xFFFFFF, label: 0x4B4F5C)
        case .x1, .pc98:
            // A Japanese PC's pale pad: grey keys, red buttons.
            return make(shell: [0xE3E3E0, 0xC4C4C0], corner: 36, dpad: 0x2A2A2E, face: 0xC8312B, faceText: 0xFFFFFF, key: 0x55565C,
                        label: 0x2A2A2E)
        case .appleII:
            // Apple beige with the paddles' black knobs and the rainbow logo's colours.
            return make(shell: [0xE6DDC6, 0xCBBF9F], corner: 30, dpad: 0x2E2E33, face: 0x3E3F45, faceText: 0xFFFFFF, key: 0x7E8798,
                        keyText: 0xFFFFFF, label: 0x4B4F5C)
        // MARK: The third batch and the fantasy consoles
        case .channelF:
            // The Channel F: wood grain and black, the hand controller's orange-capped knob.
            return make(shell: [0x5B3A22, 0x2E1D10], corner: 18, dpad: 0x1C1C1F, face: 0xE07A2E, key: 0x2A2A2E, label: 0xE9D2B0)
        case .odyssey2:
            // The Odyssey²: black with a red action button and silver print.
            return make(shell: [0x2A2A2E, 0x111113], corner: 20, dpad: 0x1C1C1F, face: 0xC8312B, key: 0x55565C, label: 0xC9CACF)
        case .gameAndWatch:
            // A Game & Watch: brushed silver face, orange buttons, black print.
            return make(shell: [0xD9D9DC, 0xB4B5BA], corner: 24, dpad: 0x2A2A2E, face: 0xE2622A, key: 0xD4553A, keyText: 0xFFFFFF, label: 0x2A2A2E)
        case .vectrex:
            // The Vectrex controller: black, four grey buttons, white print.
            return make(shell: [0x26262A, 0x0D0D0F], corner: 20, dpad: 0x1C1C1F, face: 0x6A6C73, faceText: 0xEDEDF0, key: 0x3A3A3F, label: 0xE9E9EC)
        case .superCassetteVision:
            // Epoch's console: red and black, white print.
            return make(shell: [0xB8262A, 0x7A1518], corner: 22, dpad: 0x1C1C1F, face: 0x1C1C1F, faceText: 0xEDEDF0, key: 0x2A2A2E, label: 0xFFFFFF)
        case .superGrafx:
            // The SuperGrafx's black, with the PC Engine pad's black buttons and grey SELECT and RUN.
            return make(shell: [0x2C2C30, 0x121214], corner: 22, dpad: 0x1C1C1F, face: 0x1E1E21, faceText: 0xEDEDF0, key: 0x6A6C73, label: 0xC9CACF)
        case .supervision:
            // The Watara Supervision: grey, dark buttons.
            return make(shell: [0x8E9096, 0x64666C], corner: 34, dpad: 0x2A2B2F, face: 0x2A2B2F, faceText: 0xE6E7EB, key: 0x3A3B40, label: 0x1E1F22)
        case .megaDuck:
            // The Mega Duck: pale grey, dark grey buttons.
            return make(shell: [0xC8C9CC, 0xA9AAAE], corner: 30, dpad: 0x2B2C31, face: 0x4A4B52, faceText: 0xEDEDF0, key: 0x4A4B52, label: 0x2B2C31)
        case .cd32:
            // The CD32 pad: black, the four coloured buttons, grey PLAY.
            return make(shell: [0x26262A, 0x0E0E10], corner: 44, dpad: 0x1C1C20, face: 0xD8343A, key: 0x8E8F95, keyText: 0x1E1E22, label: 0xC9CACF)
        case .naomi, .atomiswave:
            // A black control panel; the buttons keep their own arcade colours.
            return make(shell: [0x26262B, 0x0E0E10], corner: 40, dpad: 0x1C1C20, face: 0xD8343A, key: 0xE9E9EC, keyText: 0x1E1E22, label: 0xC9CACF)
        case .pico8:
            // PICO-8's own dark blue and pink.
            return make(shell: [0x1D2B53, 0x10172E], corner: 30, dpad: 0x7E2553, face: 0xFF77A8, faceText: 0x1D2B53, key: 0x7E2553, label: 0xFFF1E8)
        case .tic80:
            // TIC-80's dark navy with its green.
            return make(shell: [0x1A1C2C, 0x0C0D16], corner: 30, dpad: 0x333C57, face: 0x38B764, faceText: 0x1A1C2C, key: 0x333C57, label: 0xF4F4F4)
        case .wasm4:
            // WASM-4's four-colour palette: cream, sand, teal and dark.
            return make(shell: [0xE0F8CF, 0x86C06C], corner: 30, dpad: 0x306850, face: 0x306850, faceText: 0xE0F8CF, key: 0x306850, label: 0x071821)
        case .lowResNX:
            return make(shell: [0x2E2A4F, 0x17142E], corner: 30, dpad: 0x4B4580, face: 0xF2B544, faceText: 0x17142E, key: 0x4B4580, label: 0xF2EFE6)
        case .arduboy:
            // The Arduboy: a credit-card-sized board in white, black A and B.
            return make(shell: [0xEDEDEF, 0xCFD0D5], corner: 20, dpad: 0x2A2B2F, face: 0x2A2B2F, faceText: 0xEDEDF0, key: 0x2A2B2F, label: 0x2A2B2F)
        case .uzebox:
            // A SNES-style pad in grey.
            return make(shell: [0xD3CFD8, 0xB7B2BF], corner: 60, dpad: 0x55565D, face: 0x4B3FA8, key: 0x5A5A63, label: 0x6E6A7A)
        case .vircon32:
            return make(shell: [0x232733, 0x10121A], corner: 50, dpad: 0x3A3F52, face: 0x3A3F52, faceText: 0x7FD3FF, key: 0x3A3F52, label: 0x7FD3FF)
        case .lutro:
            return make(shell: [0x2B3A55, 0x162033], corner: 50, dpad: 0x41567D, face: 0xE8A33D, faceText: 0x162033, key: 0x41567D, label: 0xEDEDF0)
        case .chip8:
            // The COSMAC VIP's hex keypad: black keys with white print on a pale board.
            return make(shell: [0xD9D3C2, 0xB9B2A0], corner: 16, dpad: 0x2A2A2E, face: 0x2A2A2E, faceText: 0xFFFFFF, key: 0x2A2A2E, label: 0x2A2A2E)
        // MARK: The fourth batch
        case .cdi:
            // The CD-i's remote: black with grey buttons.
            return make(shell: [0x2A2B30, 0x121316], corner: 36, dpad: 0x4A4C54, face: 0x5E6069, faceText: 0xEDEDF0, key: 0x4A4C54, label: 0xC9CACF)
        case .creatiVision:
            // The CreatiVision's black with red fire buttons.
            return make(shell: [0x2C2C30, 0x121214], corner: 18, dpad: 0x1C1C1F, face: 0xC8312B, key: 0x3A3A3F, label: 0xE9E9EC)
        case .myVision:
            return make(shell: [0xE6E2D8, 0xC9C3B5], corner: 18, dpad: 0x2A2A2E, face: 0x2A2A2E, faceText: 0xEDEDF0, key: 0x55565C, label: 0x2A2A2E)
        case .vmu:
            // The VMU: white, grey d-pad, A and B.
            return make(shell: [0xF2F2F4, 0xD5D6DA], corner: 40, dpad: 0x8E9096, face: 0x8E9096, faceText: 0xFFFFFF, key: 0xB4B5BA, label: 0x2A2A2E)
        case .hyperScan:
            // The HyperScan's blue and silver, its buttons in their own colours.
            return make(shell: [0x2F5FB8, 0x1C3C7A], corner: 50, dpad: 0xB4B5BA, face: 0xD8343A, key: 0xB4B5BA, keyText: 0x1E1E22, label: 0xEDEDF0)
        case .playdia:
            return make(shell: [0xE9E4D6, 0xCFC8B6], corner: 50, dpad: 0x3A3B40, face: 0xD8343A, key: 0x6A6C73, label: 0x2A2A2E)
        case .microW8:
            return make(shell: [0x1B1B26, 0x0B0B12], corner: 30, dpad: 0x34344A, face: 0x7A5CFF, key: 0x34344A, label: 0xEDEDF0)
        case .gameTank:
            return make(shell: [0x3A6B3A, 0x22431F], corner: 24, dpad: 0x1C1C1F, face: 0xE8C547, faceText: 0x1C1C1F, key: 0x1C1C1F, label: 0xF2EFE6)
        case .uxn:
            return make(shell: [0x101010, 0x000000], corner: 30, dpad: 0x333333, face: 0x77DDCC, faceText: 0x000000, key: 0x333333, label: 0xFFFFFF)
        // MARK: The extras batch (ExtrasBatch.swift)
        case .fmTowns:
            // The FM Towns' grey, its pad's red Run button.
            return make(shell: [0x6A6C73, 0x45474D], corner: 36, dpad: 0x2A2B2F, face: 0x2A2B2F, faceText: 0xEDEDF0, key: 0xC8312B, keyText: 0xFFFFFF,
                        label: 0xEDEDF0)
        case .bbcMicro:
            // Acorn's beige case, black keys, red function keys.
            return make(shell: [0xE6DDC6, 0xCBBF9F], corner: 26, dpad: 0x2A2A2E, face: 0xC8312B, faceText: 0xFFFFFF, key: 0x2A2A2E, keyText: 0xF2EFE6,
                        label: 0x3E3F45)
        case .commanderX16:
            return make(shell: [0x3B2A5C, 0x1E1533], corner: 50, dpad: 0x5A4785, face: 0x8E7CC3, faceText: 0x1E1533, key: 0x5A4785, label: 0xEDEDF0)
        case .pcXT:
            // IBM's beige and grey keys.
            return make(shell: [0xE3DDCB, 0xC6BEA6], corner: 30, dpad: 0x55565C, face: 0x55565C, faceText: 0xFFFFFF, key: 0x8E8F95, keyText: 0xFFFFFF,
                        label: 0x3E3F45)
        case .p2000t:
            return make(shell: [0xC9C9C6, 0xA6A6A2], corner: 26, dpad: 0x2A2A2E, face: 0x2F6FDE, faceText: 0xFFFFFF, key: 0x55565C, label: 0x2A2A2E)
        case .bk:
            return make(shell: [0x2A2A2E, 0x111113], corner: 24, dpad: 0x3A3B40, face: 0xC8312B, faceText: 0xFFFFFF, key: 0x55565C, label: 0xE9E9EC)
        case .enterprise:
            // The Enterprise's black case and its built-in joystick's red.
            return make(shell: [0x26262A, 0x0E0E10], corner: 30, dpad: 0x3A3B40, face: 0xD8343A, faceText: 0xFFFFFF, key: 0x4A4B52, label: 0x35B8D8)
        case .cassetteVision:
            // Epoch's red with the console's yellow knobs.
            return make(shell: [0xB8262A, 0x7A1518], corner: 20, dpad: 0x1C1C1F, face: 0xF2C230, faceText: 0x1C1C1F, key: 0x2A2A2E, label: 0xFFFFFF)
        case .ti83:
            // The TI-83's grey with its blue 2nd and green Alpha keys.
            return make(shell: [0x4A4C54, 0x2A2B30], corner: 22, dpad: 0x8E9096, face: 0x2F6FDE, faceText: 0xFFFFFF, key: 0x2FA35A, keyText: 0xFFFFFF,
                        label: 0xE9E9EC)
        case .dice:
            return make(shell: [0x26262B, 0x0E0E10], corner: 40, dpad: 0x1C1C20, face: 0xD8343A, key: 0xE9E9EC, keyText: 0x1E1E22, label: 0xC9CACF)
        case .doom3, .quake2, .freeGames, .gameMusic, .iphoneOS:
            // As the other engines: a plain black twin-stick pad.
            return make(shell: [0x2C2D31, 0x141416], corner: 40, dpad: 0x3A3B40, face: 0x3A3B40, faceText: 0xEDEDF0, key: 0x3A3B40,
                        keyText: 0xEDEDF0, label: 0xD9DADF)
        }
    }

    private static func originalName(for system: GameSystem) -> String {
        switch system {
        case .dreamcast, .gb, .ps1, .n64: "Classic Gray"
        case .gba: "Indigo"
        case .gbc: "Grape"
        case .genesis, .segaCD, .sega32x, .saturn, .ps2, .masterSystem, .gameGear: "Carbon Black"
        case .sg1000: "Classic Gray"
        case .pcEngine: "Classic White"
        case .atari2600: "Wood Grain"
        case .lynx: "Carbon Black"
        case .jaguar: "Carbon Black"
        case .virtualBoy: "Carbon Black"
        case .ngp: "Carbon Black"
        case .wonderSwan: "Pearl White"
        case .arcade: "Control Panel"
        case .neoGeo, .neoGeoCD: "Arcade Stick"
        case .wii: "Porcelain White"
        case .nes: "Classic Two-Tone"
        case .snes: "Lavender"
        case .gamecube: "Indigo"
        case .nds: "Platinum"
        case .psp, .vita: "Piano Black"
        case .n3ds: "Aqua Blue"
        case .wiiu: "Piano Black"
        case .nintendoSwitch: "Neon Blue and Red"
        case .intellivision: "Classic Gold"
        case .colecoVision, .atari5200, .atari7800: "Carbon Black"
        case .pcfx: "Classic White"
        case .pokemonMini: "Blue"
        case .msx: "Joystick"
        case .c64: "Competition Pro"
        case .amiga: "Amiga Beige"
        case .dos: "PC Gamepad"
        case .scummvm, .doom, .quake, .wolf3d, .caveStory, .rpgMaker: "Twin-Stick Black"
        case .vic20, .c128, .plus4, .pet: "Commodore Joystick"
        case .zxSpectrum, .zx81: "Sinclair Black"
        case .amstradCPC: "JY2 Joystick"
        case .atari8bit: "CX40 Joystick"
        case .atariST: "ST Grey"
        case .mac: "Platinum"
        case .x1, .pc98: "PC Pad"
        case .appleII: "Apple Beige"
        case .channelF, .odyssey2, .gameAndWatch, .vectrex, .superCassetteVision, .superGrafx, .supervision, .megaDuck, .cd32, .naomi, .atomiswave, .pico8, .tic80, .wasm4, .lowResNX, .arduboy, .uzebox, .vircon32, .lutro, .chip8, .cdi, .creatiVision, .myVision, .vmu, .hyperScan, .playdia, .microW8, .gameTank, .uxn: system.thirdBatchOriginalName
        case .fmTowns, .bbcMicro, .commanderX16, .pcXT, .p2000t, .bk, .enterprise, .cassetteVision, .ti83, .dice, .doom3, .quake2, .freeGames, .gameMusic, .iphoneOS: system.extrasOriginalName
        }
    }

    static let legacy = [duo, texel, midnight, clear, sorbet]

    /// One of the older themes moulded as the console's own controller: the original's housing and layout in the
    /// theme's palette. It keeps the theme's id and name, so existing selections carry over.
    static func themed(_ theme: PadStyle, on original: PadStyle, system: GameSystem) -> PadStyle {
        var style = original
        style.id = theme.id
        style.name = theme.name
        func hex(_ value: UInt32) -> Color { Color(hex: value) }
        let palette: (shell: [UInt32], dpad: UInt32, face: UInt32, text: UInt32, key: UInt32, label: UInt32, stick: UInt32, clear: Bool)
        switch theme.id {
        case "duo": palette = ([0x2C4152, 0x111B25], 0x425768, 0x9BD8E6, 0x11232C, 0x405361, 0xD7E6EE, 0x425768, false)
        case "texel": palette = ([0x1B1C22, 0x060608], 0x2E3038, 0x59D0CA, 0x0D2B2A, 0x2E3038, 0xC9CBD3, 0x2E3038, false)
        case "midnight": palette = ([0x1E2231, 0x07080D], 0x2B3044, 0x5B5BF0, 0xFFFFFF, 0x2B3044, 0xC5C9DC, 0x2B3044, false)
        case "clear": palette = ([0x7A7F8A, 0x2F323A], 0x2E2C34, 0x2E2C34, 0xE6E1EE, 0x2E2C34, 0xEEE8F8, 0x3A3842, true)
        case "ember": palette = ([0xD9482B, 0x7A1A12], 0x2A0E0B, 0xFFC46B, 0x4A1406, 0x2A0E0B, 0xFFE9D6, 0x2A0E0B, false)
        case "glacier": palette = ([0xDCEFFA, 0x9CC6E4], 0x2D4A63, 0x2D4A63, 0xDCEFFA, 0x3A5A75, 0x1E3448, 0x2D4A63, false)
        case "plum": palette = ([0x7B2D6B, 0x3A0F35], 0x24081F, 0xF2A7D8, 0x4A1240, 0x24081F, 0xF7DDF0, 0x24081F, false)
        case "moss": palette = ([0x6E7B3A, 0x3B4420], 0x1E2310, 0xE3D9A6, 0x3B4420, 0x1E2310, 0xF0ECD2, 0x262C15, false)
        default: palette = ([0xFF8FB6, 0xE2588E], 0x0E5F68, 0x17A5A8, 0xFFFFFF, 0x0E5F68, 0xFFFFFF, 0x0E5F68, false)
        }
        style.shell = palette.shell.map(hex)
        style.dpad = hex(palette.dpad)
        style.face = hex(palette.face); style.faceText = hex(palette.text)
        style.key = hex(palette.key); style.keyText = .white
        style.label = hex(palette.label)
        style.stick = hex(palette.stick)
        style.translucentResin = palette.clear
        // Every face button takes the theme's colour, whatever the console's own buttons were.
        for face in PadSpec.spec(for: system).faces {
            style.faceFill[face.label] = hex(palette.face)
            style.faceInk[face.label] = hex(palette.text)
        }
        if system == .snes {
            // Two tones, as on the Super NES pad: X and Y pale, A and B deep, in the theme's colour.
            let base = hex(palette.face)
            for label in ["X", "Y"] {
                style.faceFill[label] = base.mix(with: .white, by: palette.clear ? 0.38 : 0.45)
                style.faceInk[label] = base.mix(with: .black, by: 0.45)
            }
            for label in ["A", "B"] {
                style.faceFill[label] = base.mix(with: .black, by: palette.clear ? 0.05 : 0.18)
                style.faceInk[label] = .white
            }
        }
        return style
    }

    static func choices(for system: GameSystem) -> [PadStyle] {
        let original = original(for: system)
        do {
            let colors: [(String, UInt32, UInt32)] = [
                ("Teal", 0x39BFAF, 0x087977), ("Blue", 0x538CE1, 0x244C99), ("Purple", 0xA17ADD, 0x61429E)
            ]
            // The DS's solid finishes take their colours from the Texel icon's aqua, violet and blue panels.
            let iconColors: [(String, UInt32, UInt32)] = [
                ("Teal", 0x59D0CA, 0x2BA6B7), ("Purple", 0x885CE7, 0x6653BC), ("Blue", 0x4F7DF0, 0x375FDC)
            ]
            // Translucent shells glow: vivid resin, deep at the rim.
            let crystal: [(String, UInt32, UInt32)] = [
                ("Teal", 0x16C4BB, 0x06636B), ("Purple", 0x9A2EFF, 0x4A0CA6), ("Blue", 0x3478FF, 0x1336A8)
            ]
            func finish(_ color: (name: String, light: UInt32, dark: UInt32), clear: Bool) -> PadStyle {
                var style = original
                let hue = color.name.lowercased()
                style.id = clear ? "clear-\(hue)" : "solid-\(hue)"
                style.name = clear ? String(format: "Translucent %@".localized, color.name.localized) : color.name
                style.shell = [Color(hex: color.light), Color(hex: color.dark)]
                // Both Joy-Con in the same plastic.
                style.rightShell = nil
                // Printing on the shell must read against it: dark ink on light plastic, white on deep colours.
                style.label = clear ? Color(hex: 0xEEE8F8) : (Color(hex: color.light).luminance < 0.55 ? .white : Color(hex: 0x141A30))
                style.translucentResin = clear
                if clear {
                    // Letters sit on the caps, as on the crystal shells.
                    // The Super NES keeps its letters on the face plate.
                    style.labelsOutside = system == .snes
                    // Charcoal buttons with pale lettering, as on the crystal shells. The N64 keeps its coloured faces.
                    let charcoal = Color(hex: 0x3A3542), letter = Color(hex: 0xE6E1EE)
                    style.dpad = charcoal; style.key = charcoal; style.keyText = letter; style.stick = Color(hex: 0x4A4553)
                    style.face = charcoal; style.faceText = letter
                    if system == .genesis {
                        // The Genesis's cross and A/B/C are moulded in the shell's own colour, a little lighter than
                        // the ring and pod they sit in.
                        let moulded = Color(hex: color.dark).mix(with: Color(hex: color.light), by: 0.3)
                        style.dpad = moulded; style.face = moulded
                    }
                }
                return style
            }
            let solid: [PadStyle] = switch system {
            case .gba, .gbc: colors.map { finish($0, clear: false) }
            case .nds: iconColors.map { finish($0, clear: false) }
            default: []
            }
            // Other finishes the console itself came in.
            var variants: [PadStyle] = []
            switch system {
            case .snes:
                // The Super Famicom and European pad: lighter grey, four coloured buttons.
                var famicom = original
                famicom.id = "super-famicom"
                famicom.name = "Super Famicom"
                famicom.shell = [Color(hex: 0xDCDBDF), Color(hex: 0xBEBDC3)]
                famicom.faceFill = ["A": Color(hex: 0xD0313B), "B": Color(hex: 0xE9BE2E), "X": Color(hex: 0x2C4FB5), "Y": Color(hex: 0x23934A)]
                famicom.faceInk = ["A": .white, "B": .white, "X": .white, "Y": .white]
                variants = [famicom]
            case .n3ds:
                // Purple RGB (first of a new set, tried on the 3DS): purple plastic, dark buttons with pale letters, and a
                // rainbow light ring round the Circle Pad, as on gaming handhelds.
                var rgb = original
                rgb.id = "rgb-purple"
                rgb.name = "Purple RGB"
                rgb.shell = [Color(hex: 0x7C4FE2), Color(hex: 0x3F2190)]
                rgb.dpad = Color(hex: 0x241F2E); rgb.face = Color(hex: 0x241F2E); rgb.faceText = Color(hex: 0xEDE6FF)
                rgb.key = Color(hex: 0x2B2537); rgb.keyText = Color(hex: 0xEDE6FF); rgb.label = Color(hex: 0xEAE1FF)
                rgb.stick = Color(hex: 0x2C2735)
                rgb.rgbLights = true
                // Blue RGB: the same, in blue plastic.
                var blue = rgb
                blue.id = "rgb-blue"
                blue.name = "Blue RGB"
                blue.shell = [Color(hex: 0x3F7FEE), Color(hex: 0x1C3FA6)]
                blue.label = Color(hex: 0xE3ECFF)
                variants = [rgb, blue]
            case .nintendoSwitch:
                // Grey Joy-Con, and a pair in the Texel icon's aqua and violet.
                var gray = original
                gray.id = "gray"
                gray.name = "Gray"
                gray.shell = [Color(hex: 0x9C9EA3), Color(hex: 0x7A7C81)]
                gray.rightShell = nil
                var texel = original
                texel.id = "texel"
                texel.name = "Kestrel Lab"
                texel.shell = [Color(hex: 0x59D0CA), Color(hex: 0x2BA6B7)]
                texel.rightShell = [Color(hex: 0x885CE7), Color(hex: 0x6653BC)]
                variants = [gray, texel]
            case .wiiu:
                // The white GamePad: matte white plastic, white caps and sticks with grey lettering.
                var white = original
                white.id = "matte-white"
                white.name = "Matte White"
                white.shell = [Color(hex: 0xF5F6F8), Color(hex: 0xDADCE1)]
                white.dpad = Color(hex: 0xEEEFF2); white.face = Color(hex: 0xF3F4F6); white.faceText = Color(hex: 0x8A8F99)
                white.key = Color(hex: 0xF3F4F6); white.keyText = Color(hex: 0x8A8F99); white.label = Color(hex: 0x8A8F99)
                white.stick = Color(hex: 0xF4F5F7)
                variants = [white]
            default: break
            }
            // The plain themed pads stay on the systems that offered them before.
            let keepsLegacy: Set<GameSystem> = [.nes, .snes, .gamecube, .psp, .nds, .n3ds, .wiiu]
            var all: [PadStyle] = [original]
            all += variants
            all += solid
            all += crystal.map { finish($0, clear: true) }
            if keepsLegacy.contains(system) { all += legacy.map { themed($0, on: original, system: system) } }
            all += palettes.map { themed($0, on: original, system: system) }
            return all
        }
    }
}

// MARK: - Kestrel colors

extension PadStyle {
    /// One of the Kestrel colors: a shell (two-stop, top to bottom), the buttons, and the ink printed on the shell.
    private struct KestrelColor {
        let id: String
        let name: String
        let light: UInt32
        let deep: UInt32
        var dpad: UInt32
        var face: UInt32
        var faceText: UInt32
        /// Ink for names printed on the shell (Select, Start, shoulders); chosen to read at both ends of the gradient.
        var label: UInt32
        var stick: UInt32? = nil
        /// Two-tone gradients split across the Switch's Joy-Con: the left one in the first colour, the right in the second.
        var pair = false
        var metallic = false
        var resin = false
    }

    private static let kestrelPalette: [KestrelColor] = [
        // Two-tone gradients.
        KestrelColor(id: "kc-wing", name: "Kestrel Wing", light: 0x46E3CC, deep: 0x8466F2,
                     dpad: 0x251650, face: 0x5534C4, faceText: 0xF1ECFF, label: 0x170E3A, pair: true),
        KestrelColor(id: "kc-ember", name: "Ember", light: 0xFFB347, deep: 0xE2476F,
                     dpad: 0x3A1324, face: 0xFFF0DA, faceText: 0x7A1E36, label: 0x3A0E1E, pair: true),
        KestrelColor(id: "kc-lagoon", name: "Lagoon", light: 0x6AD4F7, deep: 0x3F74E0,
                     dpad: 0x0C1D3F, face: 0x0F2553, faceText: 0xA9E8FF, label: 0x0A1838, pair: true),
        KestrelColor(id: "kc-berry", name: "Berry Fizz", light: 0xF27BB0, deep: 0xA052C4,
                     dpad: 0x37103F, face: 0xFFE2EF, faceText: 0x6A2386, label: 0x2A0A33, pair: true),
        KestrelColor(id: "kc-mint", name: "Mint Chip", light: 0xBDF5DC, deep: 0x52C7A2,
                     dpad: 0x2D201B, face: 0x3A2A23, faceText: 0xCDF7E5, label: 0x123A2E),
        // Neon.
        KestrelColor(id: "kc-hivis", name: "Hi-Vis", light: 0xDDFF45, deep: 0x86CC24,
                     dpad: 0x141619, face: 0x15171A, faceText: 0xD9FF3B, label: 0x15200A),
        // Metallics.
        KestrelColor(id: "kc-gold", name: "Gold Leaf", light: 0xF4D88E, deep: 0xB58D3E,
                     dpad: 0x1D1911, face: 0x17150F, faceText: 0xEBCB72, label: 0x2A1F0A, metallic: true),
        KestrelColor(id: "kc-silver", name: "Silver", light: 0xF0F2F6, deep: 0x9AA1AC,
                     dpad: 0x2A2D34, face: 0x2B2E35, faceText: 0xE8EBF0, label: 0x1E2128, metallic: true),
        KestrelColor(id: "kc-gunmetal", name: "Gunmetal", light: 0x5E6570, deep: 0x22262D,
                     dpad: 0x111317, face: 0x14161A, faceText: 0x2EE6C5, label: 0xE8EBF0, metallic: true),
        // Translucent plastics.
        KestrelColor(id: "kc-glow", name: "Glow in the Dark", light: 0xD4FBB6, deep: 0x7CCB5C,
                     dpad: 0x8CCB70, face: 0xB2E894, faceText: 0x1E4A1B, label: 0x173D15, stick: 0x9AD67E, resin: true),
        KestrelColor(id: "kc-atomic", name: "Atomic Violet", light: 0x8A55DA, deep: 0x3E1A80,
                     dpad: 0x2C2240, face: 0x372A52, faceText: 0xEBE0FF, label: 0xF4F0FF, resin: true),
        KestrelColor(id: "kc-glacier", name: "Glacier", light: 0xA6E1F8, deep: 0x3D93CC,
                     dpad: 0x1D5A85, face: 0xEAF8FF, faceText: 0x1A5480, label: 0x0C2D47, resin: true),
    ]

    /// The Kestrel colors: finishes laid over each console's own drawn controller, so every system gets them. Their ids
    /// start with "kc-", apart from every other built-in skin's.
    static func kestrelColors(for system: GameSystem) -> [PadStyle] {
        let original = original(for: system)
        let spec = PadSpec.spec(for: system)
        func hex(_ value: UInt32) -> Color { Color(hex: value) }
        /// Letters that read on a cap of this colour: a deep shade of it on pale caps, a pale one on dark caps.
        func ink(on cap: Color) -> Color { cap.luminance > 0.55 ? cap.mix(with: .black, by: 0.72) : cap.mix(with: .white, by: 0.88) }
        return kestrelPalette.map { (color: KestrelColor) -> PadStyle in
            var style = original
            style.id = color.id
            style.name = color.name
            let light = hex(color.light), deep = hex(color.deep)
            style.shell = [light, deep]
            style.rightShell = nil
            if system == .nintendoSwitch && color.pair {
                // Each Joy-Con in one end of the gradient, as the two-colour Joy-Con pairs come.
                style.shell = [light, light.mix(with: deep, by: 0.25)]
                style.rightShell = [deep.mix(with: light, by: 0.25), deep]
            }
            style.translucentResin = color.resin
            style.metallic = color.metallic
            style.rgbLights = false
            style.gradientFaces = false
            // Letters sit on the caps, in an ink picked for the cap, rather than printed on a shell whose colour changes.
            style.labelsOutside = false
            let dpad = hex(color.dpad), face = hex(color.face), text = hex(color.faceText)
            style.dpad = dpad
            style.face = face; style.faceText = text
            style.key = dpad; style.keyText = ink(on: dpad)
            style.stick = color.stick.map(hex) ?? dpad
            style.label = hex(color.label)
            // Every face button in the finish's colour, whatever colours the console's own buttons had.
            style.faceFill = [:]; style.faceInk = [:]
            for button in spec.faces {
                style.faceFill[button.label] = face
                // PlayStation shapes keep their own colours on dark caps, where they read; on lighter caps they take the
                // finish's ink.
                if button.symbol != nil, button.text != nil, face.luminance < 0.3 { continue }
                style.faceInk[button.label] = text
            }
            if system == .snes {
                // Two tones, as on the Super NES pad: X and Y paler, A and B deeper, each with letters that read on it.
                let pale = face.mix(with: .white, by: 0.35), dark = face.mix(with: .black, by: 0.22)
                for label in ["X", "Y"] { style.faceFill[label] = pale; style.faceInk[label] = ink(on: pale) }
                for label in ["A", "B"] { style.faceFill[label] = dark; style.faceInk[label] = ink(on: dark) }
            }
            return style
        }
    }
}

/// Which buttons a system's controller has and how they are arranged.
struct PadSpec {
    struct Face: Identifiable {
        let label: String
        /// The core button this presses. Nil for controls the cores can't take yet.
        let pad: RetroPad?
        /// Offset from the centre of the face-button cluster.
        let x: CGFloat
        let y: CGFloat
        var size: CGFloat = 54
        var color: Color?
        var text: Color?
        /// An SF Symbol drawn instead of the label.
        var symbol: String?
        var id: String { label }
    }

    struct Key: Identifiable {
        let label: String
        let pad: RetroPad?
        var id: String { label }
        /// The Wii U skin's key that swaps the TV and GamePad pictures.
        static let swapScreens = "Swap"
    }

    var faces: [Face]
    var leftShoulders: [Key] = []
    var rightShoulders: [Key] = []
    var keys: [Key]
    var leftStick = false
    var rightStick = false
    var rightStickColor: Color?

    private static func diamond(
        top: (String, RetroPad?), right: (String, RetroPad?), bottom: (String, RetroPad?), left: (String, RetroPad?),
        size: CGFloat = 52, spread: CGFloat = 50, colors: [Color?] = [nil, nil, nil, nil], text: [Color?] = [nil, nil, nil, nil],
        symbols: [String?] = [nil, nil, nil, nil]
    ) -> [Face] {
        [
            Face(label: top.0, pad: top.1, x: 0, y: -spread, size: size, color: colors[0], text: text[0], symbol: symbols[0]),
            Face(label: right.0, pad: right.1, x: spread, y: 0, size: size, color: colors[1], text: text[1], symbol: symbols[1]),
            Face(label: bottom.0, pad: bottom.1, x: 0, y: spread, size: size, color: colors[2], text: text[2], symbol: symbols[2]),
            Face(label: left.0, pad: left.1, x: -spread, y: 0, size: size, color: colors[3], text: text[3], symbol: symbols[3]),
        ]
    }

    /// Triangle, circle, cross and square, in the colours those buttons have always had.
    private static var shapes: [Face] {
        diamond(
            top: ("Triangle", .x), right: ("Circle", .a), bottom: ("Cross", .b), left: ("Square", .y),
            text: [Color(hex: 0x39C29A), Color(hex: 0xE5604F), Color(hex: 0x6C97EE), Color(hex: 0xE08FC9)],
            symbols: ["triangle", "circle", "xmark", "square"])
    }

    private static let selectStart = [Key(label: "Select", pad: .select), Key(label: "Start", pad: .start)]

    /// The Wii's other two controllers, with the core buttons Dolphin reads for each (see its libretro Input.cpp).
    private static func wiiSpec(_ controller: WiiController) -> PadSpec {
        let minusPlus = [Key(label: "−", pad: .select), Key(label: "+", pad: .start)]
        switch controller {
        case .sideways:
            // Held like an NES pad: 1 and 2 under the right thumb with A and B beside them, as in ZETA. The stick tilts
            // the Remote (steering in Mario Kart Wii).
            return PadSpec(
                faces: [
                    Face(label: "1", pad: .b, x: 0, y: -54, size: 56), Face(label: "2", pad: .a, x: -54, y: 0, size: 56),
                    Face(label: "A", pad: .x, x: 54, y: 0, size: 56), Face(label: "B", pad: .y, x: 0, y: 54, size: 56),
                ],
                leftShoulders: [Key(label: "Shake", pad: .r2)], keys: minusPlus, leftStick: true)
        case .classic:
            // Dolphin reads L and R from the analog triggers and ZL and ZR from the shoulder buttons.
            return PadSpec(
                faces: diamond(top: ("x", .x), right: ("a", .a), bottom: ("b", .b), left: ("y", .y), size: 44, spread: 44),
                leftShoulders: [Key(label: "L", pad: .l2), Key(label: "ZL", pad: .l)],
                rightShoulders: [Key(label: "ZR", pad: .r), Key(label: "R", pad: .r2)],
                keys: minusPlus, leftStick: true, rightStick: true)
        case .nunchuk:
            return spec(for: .wii)
        }
    }
    private static let lr = ([Key(label: "L", pad: .l)], [Key(label: "R", pad: .r)])

    /// The running arcade game's buttons (1 to 6) and whether it is a Neo Geo game (A B C D). Set when an arcade game
    /// starts (EmulatorSession), from the core's game list.
    static var arcadeButtons = 6
    static var arcadeNeoGeo = false

    /// Arcade buttons in arcade colours: one row for up to four (rising to the right, as on a Neo Geo panel), two rows of
    /// three for six-button games, punches over kicks as on a Street Fighter panel. Each presses the core button MAME
    /// reads as that button (input_retro.cpp: 1 to 6 on B, A, Y, X, L, R).
    private static var arcadeFaces: [Face] {
        let pads: [RetroPad] = [.b, .a, .y, .x, .l, .r]
        let colors: [UInt32] = arcadeNeoGeo ? [0xD8343A, 0xF2C230, 0x2FA35A, 0x2F6FDE] : [0xD8343A, 0xF2C230, 0x2F6FDE, 0x2FA35A, 0xE9E9EC, 0x8A4FD0]
        let count = min(max(arcadeButtons, 1), 6)
        let spots: [(CGFloat, CGFloat)]
        switch count {
        case 1: spots = [(0, 0)]
        case 2: spots = [(-36, 14), (36, -14)]
        case 3: spots = [(-56, 18), (0, 0), (56, -12)]
        case 4: spots = [(-81, 22), (-27, 4), (27, -6), (81, -10)]
        case 5: spots = [(-56, -26), (0, -38), (56, -48), (-56, 30), (0, 18)]
        default: spots = [(-56, -26), (0, -38), (56, -48), (-56, 30), (0, 18), (56, 8)]
        }
        let size: CGFloat = count >= 4 ? 46 : 54
        return (0..<count).map { index in
            let label = arcadeNeoGeo && count <= 4 ? ["A", "B", "C", "D"][index] : String(index + 1)
            let color = colors[index % colors.count]
            let ink = color == 0xF2C230 || color == 0xE9E9EC ? Color(hex: 0x1E1E22) : Color.white
            return Face(label: label, pad: pads[index], x: spots[index].0, y: spots[index].1, size: size, color: Color(hex: color), text: ink)
        }
    }

    /// On the Neo Geo running the arcade BIOS (no aes.zip), Select drops a coin. Set when a Neo Geo game starts.
    static var neoGeoCoin = false

    /// A to D in a row rising to the right, in the Neo Geo's red, yellow, green and blue. Geolith reads them on the core's
    /// B, A, Y and X (libretro.c), as MAME does for its Neo Geo games.
    private static var neoGeoFaces: [Face] {
        let buttons: [(String, RetroPad, UInt32)] = [("A", .b, 0xD8343A), ("B", .a, 0xF2C230), ("C", .y, 0x2FA35A), ("D", .x, 0x2F6FDE)]
        let spots: [(CGFloat, CGFloat)] = [(-81, 22), (-27, 4), (27, -6), (81, -10)]
        return buttons.enumerated().map { index, button in
            let ink = button.2 == 0xF2C230 ? Color(hex: 0x1E1E22) : Color.white
            return Face(label: button.0, pad: button.1, x: spots[index].0, y: spots[index].1, size: 48, color: Color(hex: button.2), text: ink)
        }
    }

    static func spec(for system: GameSystem, wii: WiiController = .nunchuk) -> PadSpec {
        if system == .wii && wii != .nunchuk { return wiiSpec(wii) }
        switch system {
        case .intellivision:
            // The three side action buttons; the keypad is the keypad button at the top of the screen (JaguarKeypad).
            return PadSpec(
                faces: [
                    Face(label: "Top", pad: .y, x: 0, y: -40, size: 52), Face(label: "Left", pad: .a, x: -40, y: 22, size: 52),
                    Face(label: "Right", pad: .b, x: 40, y: 22, size: 52),
                ],
                keys: [Key(label: "Pause", pad: .start)])
        case .colecoVision:
            // The two side buttons; * and # between the grips, the whole keypad on the keypad button.
            return PadSpec(
                faces: [Face(label: "L", pad: .b, x: -38, y: 0, size: 60), Face(label: "R", pad: .a, x: 38, y: 0, size: 60)],
                keys: [Key(label: "*", pad: .start), Key(label: "#", pad: .select)])
        case .atari5200:
            // The two fire buttons; START and PAUSE between the grips, the whole keypad on the keypad button.
            return PadSpec(
                faces: [Face(label: "2", pad: .b, x: -38, y: 14, size: 58), Face(label: "1", pad: .a, x: 38, y: -14, size: 58)],
                keys: [Key(label: "Pause", pad: .select), Key(label: "Start", pad: .start)])
        case .atari7800:
            // The ProLine stick's two buttons; the console's switches between the grips, its difficulty switches on the shoulders.
            return PadSpec(
                faces: [Face(label: "1", pad: .b, x: -38, y: 0, size: 60), Face(label: "2", pad: .a, x: 38, y: 0, size: 60)],
                leftShoulders: [Key(label: "Diff L", pad: .l)], rightShoulders: [Key(label: "Diff R", pad: .r)],
                keys: [Key(label: "Reset", pad: .x), Key(label: "Select", pad: .select), Key(label: "Pause", pad: .start)])
        case .pcfx:
            // Two rows of three: III II I along the bottom, IV V VI above; the mode switches on the shoulders.
            return PadSpec(
                faces: [
                    Face(label: "III", pad: .x, x: -54, y: 28, size: 46), Face(label: "II", pad: .b, x: 0, y: 16, size: 46),
                    Face(label: "I", pad: .a, x: 54, y: 4, size: 46),
                    Face(label: "IV", pad: .y, x: -54, y: -28, size: 40), Face(label: "V", pad: .l, x: 0, y: -40, size: 40),
                    Face(label: "VI", pad: .r, x: 54, y: -52, size: 40),
                ],
                leftShoulders: [Key(label: "Mode 1", pad: .l2)], rightShoulders: [Key(label: "Mode 2", pad: .r2)],
                keys: [Key(label: "Select", pad: .select), Key(label: "Run", pad: .start)])
        case .pokemonMini:
            // B and A as on the handheld, C beside them; the shake sensor on a shoulder, the power button between the grips.
            return PadSpec(
                faces: [
                    Face(label: "B", pad: .b, x: -44, y: 24, size: 54), Face(label: "A", pad: .a, x: 20, y: -4, size: 54),
                    Face(label: "C", pad: .r, x: 66, y: -48, size: 40),
                ],
                leftShoulders: [Key(label: "Shake", pad: .l)],
                keys: [Key(label: "Power", pad: .select)])
        case .neoGeo, .neoGeoCD:
            return PadSpec(faces: neoGeoFaces, keys: [Key(label: neoGeoCoin && system == .neoGeo ? "Coin" : "Select", pad: .select),
                                                       Key(label: "Start", pad: .start)])
        case .arcade:
            // COIN is the core's Select (MAME's default coin input), START its Start.
            return PadSpec(faces: arcadeFaces, keys: [Key(label: "Coin", pad: .select), Key(label: "Start", pad: .start)])
        case .nes, .gb, .gbc:
            return PadSpec(
                faces: [Face(label: "B", pad: .b, x: -40, y: 26, size: 64), Face(label: "A", pad: .a, x: 40, y: -26, size: 64)],
                keys: selectStart)
        case .gba:
            return PadSpec(
                faces: [Face(label: "B", pad: .b, x: -40, y: 26, size: 64), Face(label: "A", pad: .a, x: 40, y: -26, size: 64)],
                leftShoulders: lr.0, rightShoulders: lr.1, keys: selectStart)
        case .snes:
            let dark = Color(hex: 0x4A2E9E), light = Color(hex: 0xC4BAEE)
            return PadSpec(
                faces: diamond(
                    top: ("X", .x), right: ("A", .a), bottom: ("B", .b), left: ("Y", .y),
                    colors: [light, dark, dark, light], text: [dark, .white, .white, dark]),
                leftShoulders: lr.0, rightShoulders: lr.1, keys: selectStart)
        case .genesis:
            return PadSpec(
                faces: [
                    Face(label: "A", pad: .y, x: -58, y: 24, size: 56), Face(label: "B", pad: .b, x: 0, y: -8, size: 56),
                    Face(label: "C", pad: .a, x: 58, y: -20, size: 56),
                ],
                keys: [Key(label: "Start", pad: .start)])
        case .n64:
            let yellow = Color(hex: 0xF2C230), ink = Color(hex: 0x4A3B00)
            return PadSpec(
                faces: [
                    Face(label: "A", pad: .b, x: -30, y: 46, size: 56, color: Color(hex: 0x1C5FD6)),
                    Face(label: "B", pad: .y, x: -66, y: 2, size: 50, color: Color(hex: 0x1E9E4A)),
                    Face(label: "C up", pad: .x, x: 44, y: -62, size: 36, color: yellow, text: ink, symbol: "arrowtriangle.up.fill"),
                    Face(label: "C left", pad: .l, x: 12, y: -30, size: 36, color: yellow, text: ink, symbol: "arrowtriangle.left.fill"),
                    Face(label: "C right", pad: .r, x: 76, y: -30, size: 36, color: yellow, text: ink, symbol: "arrowtriangle.right.fill"),
                    Face(label: "C down", pad: .a, x: 44, y: 2, size: 36, color: yellow, text: ink, symbol: "arrowtriangle.down.fill"),
                ],
                leftShoulders: [Key(label: "L", pad: .select), Key(label: "Z", pad: .l2)], rightShoulders: [Key(label: "R", pad: .r2)],
                keys: [Key(label: "Start", pad: .start)], leftStick: true)
        case .sg1000:
            return PadSpec(
                faces: [Face(label: "1", pad: .b, x: -38, y: 0, size: 60), Face(label: "2", pad: .a, x: 38, y: 0, size: 60)],
                keys: [Key(label: "Pause", pad: .start)])
        case .masterSystem:
            // Pause and Reset are on the console, not the pad; they sit between the grips here.
            return PadSpec(
                faces: [Face(label: "1", pad: .b, x: -38, y: 0, size: 60), Face(label: "2", pad: .a, x: 38, y: 0, size: 60)],
                keys: [Key(label: "Reset", pad: .select), Key(label: "Pause", pad: .start)])
        case .gameGear:
            return PadSpec(
                faces: [Face(label: "1", pad: .b, x: -38, y: 14, size: 58), Face(label: "2", pad: .a, x: 38, y: -14, size: 58)],
                keys: [Key(label: "Start", pad: .start)])
        case .atari2600:
            // One fire button; the console's switches as keys, and its difficulty switches on the shoulders.
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: 0, y: 0, size: 72)],
                leftShoulders: [Key(label: "Diff A", pad: .l), Key(label: "Diff B", pad: .l2)],
                rightShoulders: [Key(label: "Diff B", pad: .r2), Key(label: "Diff A", pad: .r)],
                keys: [Key(label: "Select", pad: .select), Key(label: "Reset", pad: .start)])
        case .jaguar:
            // C, B and A in a row rising to the right, as on the pad; Pause and Option between the grips. The keypad is the
            // keypad button at the top of the screen (JaguarKeypad).
            return PadSpec(
                faces: [
                    Face(label: "C", pad: .y, x: -58, y: 24, size: 56), Face(label: "B", pad: .b, x: 0, y: -8, size: 56),
                    Face(label: "A", pad: .a, x: 58, y: -20, size: 56),
                ],
                keys: [Key(label: "Pause", pad: .select), Key(label: "Option", pad: .start)])
        case .virtualBoy:
            // B and A low on the right; the right-hand d-pad above them, as four small arrows.
            return PadSpec(
                faces: [
                    Face(label: "B", pad: .b, x: -34, y: 34, size: 52), Face(label: "A", pad: .a, x: 34, y: 14, size: 52),
                    Face(label: "Right pad up", pad: .l2, x: 0, y: -74, size: 32, symbol: "arrowtriangle.up.fill"),
                    Face(label: "Right pad left", pad: .r2, x: -32, y: -44, size: 32, symbol: "arrowtriangle.left.fill"),
                    Face(label: "Right pad right", pad: .r3, x: 32, y: -44, size: 32, symbol: "arrowtriangle.right.fill"),
                    Face(label: "Right pad down", pad: .l3, x: 0, y: -14, size: 32, symbol: "arrowtriangle.down.fill"),
                ],
                leftShoulders: [Key(label: "L", pad: .l)], rightShoulders: [Key(label: "R", pad: .r)],
                keys: [Key(label: "Select", pad: .select), Key(label: "Start", pad: .start)])
        case .lynx:
            return PadSpec(
                faces: [Face(label: "B", pad: .b, x: -34, y: 18, size: 56), Face(label: "A", pad: .a, x: 34, y: -18, size: 56)],
                leftShoulders: [Key(label: "Opt 1", pad: .l)], rightShoulders: [Key(label: "Opt 2", pad: .r)],
                keys: [Key(label: "Pause", pad: .start)])
        case .ngp:
            return PadSpec(
                faces: [Face(label: "A", pad: .b, x: -34, y: 18, size: 56), Face(label: "B", pad: .a, x: 34, y: -18, size: 56)],
                keys: [Key(label: "Option", pad: .start)])
        case .wonderSwan:
            // A and B on the right; the Y pad, which games played upright use as their d-pad, on the shoulders.
            return PadSpec(
                faces: [Face(label: "B", pad: .b, x: -34, y: 18, size: 56), Face(label: "A", pad: .a, x: 34, y: -18, size: 56)],
                leftShoulders: [Key(label: "Y4", pad: .l), Key(label: "Y3", pad: .l2)],
                rightShoulders: [Key(label: "Y1", pad: .r2), Key(label: "Y2", pad: .r)],
                keys: [Key(label: "Rotate", pad: .select), Key(label: "Start", pad: .start)])
        case .pcEngine:
            // II on the left, I on the right, SELECT and RUN between the grips.
            return PadSpec(
                faces: [Face(label: "II", pad: .b, x: -38, y: 0, size: 60), Face(label: "I", pad: .a, x: 38, y: 0, size: 60)],
                keys: [Key(label: "Select", pad: .select), Key(label: "Run", pad: .start)])
        case .segaCD, .sega32x:
            // The six-button pad: A B C along the bottom, the smaller X Y Z above, both rising to the right, MODE beside
            // START. clownmdemu reads them as on the Genesis.
            return PadSpec(
                faces: [
                    Face(label: "A", pad: .y, x: -54, y: 28, size: 48), Face(label: "B", pad: .b, x: 0, y: 16, size: 48),
                    Face(label: "C", pad: .a, x: 54, y: 4, size: 48),
                    Face(label: "X", pad: .l, x: -54, y: -28, size: 38), Face(label: "Y", pad: .x, x: 0, y: -40, size: 38),
                    Face(label: "Z", pad: .r, x: 54, y: -52, size: 38),
                ],
                keys: [Key(label: "Mode", pad: .select), Key(label: "Start", pad: .start)])
        case .saturn:
            // Two rows of three, as on the pad: A B C along the bottom, the smaller X Y Z above, both rising to the right.
            // Both cores take A as libretro B, B as A, C as R, X as Y, Y as X, Z as L, and L and R on the trigger pair.
            return PadSpec(
                faces: [
                    Face(label: "A", pad: .b, x: -54, y: 28, size: 48), Face(label: "B", pad: .a, x: 0, y: 16, size: 48),
                    Face(label: "C", pad: .r, x: 54, y: 4, size: 48),
                    Face(label: "X", pad: .y, x: -54, y: -28, size: 38), Face(label: "Y", pad: .x, x: 0, y: -40, size: 38),
                    Face(label: "Z", pad: .l, x: 54, y: -52, size: 38),
                ],
                leftShoulders: [Key(label: "L", pad: .l2)], rightShoulders: [Key(label: "R", pad: .r2)],
                keys: [Key(label: "Start", pad: .start)])
        case .dreamcast:
            return PadSpec(faces: diamond(top: ("Y", .x), right: ("B", .a), bottom: ("A", .b), left: ("X", .y)),
                           leftShoulders: [Key(label: "L", pad: .l2)], rightShoulders: [Key(label: "R", pad: .r2)],
                           keys: [Key(label: "Start", pad: .start)], leftStick: true)
        case .ps1:
            return PadSpec(
                faces: shapes,
                leftShoulders: [Key(label: "L1", pad: .l), Key(label: "L2", pad: .l2)],
                rightShoulders: [Key(label: "R2", pad: .r2), Key(label: "R1", pad: .r)], keys: selectStart,
                leftStick: true, rightStick: true)
        case .ps2:
            return PadSpec(
                faces: shapes,
                leftShoulders: [Key(label: "L1", pad: .l), Key(label: "L2", pad: .l2)],
                rightShoulders: [Key(label: "R2", pad: .r2), Key(label: "R1", pad: .r)], keys: selectStart,
                leftStick: true, rightStick: true)
        case .psp:
            return PadSpec(faces: shapes, leftShoulders: lr.0, rightShoulders: lr.1, keys: selectStart, leftStick: true)
        case .vita:
            return PadSpec(faces: shapes, leftShoulders: lr.0, rightShoulders: lr.1, keys: selectStart, leftStick: true, rightStick: true)
        case .gamecube:
            let grey = Color(hex: 0xC9CBD3), ink = Color(hex: 0x3E3496)
            return PadSpec(
                faces: [
                    Face(label: "A", pad: .a, x: 4, y: 12, size: 74, color: Color(hex: 0x19A974)),
                    Face(label: "B", pad: .b, x: -56, y: 48, size: 44, color: Color(hex: 0xD7373F)),
                    Face(label: "X", pad: .x, x: 66, y: 2, size: 44, color: grey, text: ink),
                    Face(label: "Y", pad: .y, x: -6, y: -54, size: 44, color: grey, text: ink),
                ],
                // The core reads L and R from the trigger pair and Z from the right shoulder.
                leftShoulders: [Key(label: "L", pad: .l2)], rightShoulders: [Key(label: "Z", pad: .r), Key(label: "R", pad: .r2)],
                keys: [Key(label: "Start", pad: .start)], leftStick: true, rightStick: true, rightStickColor: Color(hex: 0xF2C230))
        case .nds:
            return PadSpec(
                faces: diamond(top: ("X", .x), right: ("A", .a), bottom: ("B", .b), left: ("Y", .y), size: 46, spread: 44),
                leftShoulders: lr.0, rightShoulders: lr.1, keys: selectStart)
        case .n3ds:
            // The New 3DS adds ZL and ZR inboard of L and R (the core reads them as L2 and R2).
            return PadSpec(
                faces: diamond(top: ("X", .x), right: ("A", .a), bottom: ("B", .b), left: ("Y", .y), size: 46, spread: 44),
                leftShoulders: [Key(label: "L", pad: .l), Key(label: "ZL", pad: .l2)],
                rightShoulders: [Key(label: "ZR", pad: .r2), Key(label: "R", pad: .r)], keys: selectStart, leftStick: true)
        case .wii:
            return PadSpec(
                // The Remote and Nunchuk together, as the core maps them: the stick is the Nunchuk's, C and Z
                // are its two buttons, and Shake is a flick of the Remote (the spin in Super Mario Galaxy).
                faces: [
                    Face(label: "A", pad: .a, x: 30, y: -6, size: 66), Face(label: "B", pad: .b, x: -38, y: 44, size: 50),
                    Face(label: "C", pad: .x, x: -44, y: -40, size: 42), Face(label: "Z", pad: .y, x: 34, y: 62, size: 42),
                ],
                // Nothing sits top right, where Texel's menu button is.
                leftShoulders: [Key(label: "Shake", pad: .r2)],
                keys: [Key(label: "−", pad: .l), Key(label: "1", pad: .start), Key(label: "2", pad: .select), Key(label: "+", pad: .r)],
                leftStick: true, rightStick: true)
        case .wiiu, .nintendoSwitch:
            return PadSpec(
                faces: diamond(top: ("X", .x), right: ("A", .a), bottom: ("B", .b), left: ("Y", .y), size: 44, spread: 42),
                leftShoulders: [Key(label: "L", pad: .l), Key(label: "ZL", pad: .l2)],
                rightShoulders: [Key(label: "ZR", pad: .r2), Key(label: "R", pad: .r)],
                // The GamePad's stick clicks, and a key that swaps the TV and GamePad pictures (no console button: the
                // skin hands it to the player).
                keys: [Key(label: "−", pad: .select), Key(label: "+", pad: .start), Key(label: "L3", pad: .l3), Key(label: "R3", pad: .r3)]
                    + (system == .wiiu ? [Key(label: PadSpec.Key.swapScreens, pad: nil)] : []),
                leftStick: true, rightStick: true)
        // MARK: Home computers
        // The keyboard is the keyboard button at the top of the screen (ComputerKeyboard).
        case .msx:
            return PadSpec(
                faces: [Face(label: "B", pad: .b, x: -38, y: 22, size: 60), Face(label: "A", pad: .a, x: 38, y: -10, size: 60)],
                keys: [])
        case .c64:
            // One fire button, Space beside it; F1 and Return, which most games start with.
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: -30, y: 22, size: 72), Face(label: "Space", pad: .x, x: 50, y: -22, size: 50)],
                keys: [Key(label: "F1", pad: .select), Key(label: "Return", pad: .start)])
        case .amiga:
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: -30, y: 22, size: 72), Face(label: "Fire 2", pad: .a, x: 50, y: -22, size: 50)],
                leftShoulders: [Key(label: "Left click", pad: .l2)], rightShoulders: [Key(label: "Right click", pad: .r2)],
                keys: [Key(label: "Esc", pad: .select), Key(label: "Return", pad: .start)])
        case .dos:
            return PadSpec(
                faces: diamond(top: ("4", .x), right: ("2", .a), bottom: ("1", .b), left: ("3", .y), size: 48, spread: 42),
                keys: [])
        // MARK: Game engines
        // Each engine's own pad layout (its libretro core's), named for what the buttons do.
        case .scummvm:
            // The picture is the mouse (tap to click, two fingers or a long press to right-click); the buttons are the
            // keys games ask for (Engines.optionDefaults). The d-pad moves the cursor.
            return PadSpec(
                faces: diamond(top: ("Menu", .x), right: ("Click", .a), bottom: ("Right", .b), left: ("Esc", .y), size: 46, spread: 44),
                keys: [Key(label: "Skip line", pad: .select), Key(label: "ScummVM", pad: .start)])
        case .doom:
            // PrBoom's modern pad: the left stick moves and strafes, the right stick turns.
            return PadSpec(
                faces: diamond(top: ("Use", .y), right: ("Next", .a), bottom: ("Msg", .b), left: ("Prev", .x), size: 44, spread: 42),
                leftShoulders: [Key(label: "Run", pad: .l2), Key(label: "Load", pad: .l)],
                rightShoulders: [Key(label: "Fire", pad: .r2), Key(label: "Save", pad: .r)],
                keys: [Key(label: "Map", pad: .select), Key(label: "Menu", pad: .start)], leftStick: true, rightStick: true)
        case .quake:
            // TyrQuake's modern pad: the left stick moves, the right stick looks.
            return PadSpec(
                faces: diamond(top: ("Swim ↑", .y), right: ("Strafe →", .a), bottom: ("Swim ↓", .b), left: ("Strafe ←", .x), size: 44, spread: 42),
                leftShoulders: [Key(label: "Jump", pad: .l2), Key(label: "Prev", pad: .l)],
                rightShoulders: [Key(label: "Fire", pad: .r2), Key(label: "Next", pad: .r)],
                keys: [Key(label: "Scores", pad: .select), Key(label: "Menu", pad: .start)], leftStick: true, rightStick: true)
        case .wolf3d:
            // ECWolf: the d-pad moves and turns.
            return PadSpec(
                faces: diamond(top: ("Status", .y), right: ("Fire", .a), bottom: ("Use", .b), left: ("Run", .x), size: 48, spread: 44),
                leftShoulders: [Key(label: "Strafe ←", pad: .l), Key(label: "Prev", pad: .l2)],
                rightShoulders: [Key(label: "Next", pad: .r2), Key(label: "Strafe →", pad: .r)],
                keys: [Key(label: "Map", pad: .select), Key(label: "Menu", pad: .start)])
        case .caveStory:
            // NXEngine: B jumps, A fires, L and R change weapons, X the map, Start the inventory.
            return PadSpec(
                faces: [Face(label: "Fire", pad: .a, x: 38, y: -10, size: 60), Face(label: "Jump", pad: .b, x: -30, y: 26, size: 60),
                        Face(label: "Map", pad: .x, x: 0, y: -62, size: 40)],
                leftShoulders: [Key(label: "Prev", pad: .l)], rightShoulders: [Key(label: "Next", pad: .r)],
                keys: [Key(label: "Options", pad: .select), Key(label: "Items", pad: .start)])
        case .rpgMaker:
            // EasyRPG Player: A confirms, B cancels (and opens the menu), Y is Shift; Start opens the Player's settings.
            return PadSpec(
                faces: diamond(top: ("Shift", .y), right: ("OK", .a), bottom: ("Cancel", .b), left: ("Menu", .x), size: 48, spread: 44),
                keys: [Key(label: "Settings", pad: .start)])
        case .vic20, .c128, .plus4, .pet:
            // As the C64: fire, Space, F1 and Return.
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: -30, y: 22, size: 72), Face(label: "Space", pad: .x, x: 50, y: -22, size: 50)],
                keys: [Key(label: "F1", pad: .select), Key(label: "Return", pad: .start)])
        case .zxSpectrum:
            // Fire, and Enter and Space, which start most games.
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: -30, y: 22, size: 72)],
                keys: [Key(label: "Enter", pad: .l), Key(label: "Space", pad: .r)])
        case .zx81:
            return PadSpec(faces: [Face(label: "Fire", pad: .b, x: -10, y: 10, size: 72)], keys: [])
        case .amstradCPC:
            return PadSpec(
                faces: [Face(label: "Fire 1", pad: .b, x: -30, y: 22, size: 64), Face(label: "Fire 2", pad: .a, x: 50, y: -22, size: 56)],
                keys: [])
        case .atari8bit:
            // Fire, and the console keys most games start with.
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: -30, y: 22, size: 72), Face(label: "Space", pad: .y, x: 50, y: -22, size: 50)],
                keys: [Key(label: "Option", pad: .l), Key(label: "Select", pad: .select), Key(label: "Start", pad: .start)])
        case .atariST:
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: -30, y: 22, size: 72), Face(label: "Jump", pad: .y, x: 50, y: -22, size: 50)],
                keys: [])
        case .mac:
            // Drag on the picture to move the mouse; the pad can move it instead (Select), with A clicking.
            return PadSpec(
                faces: [Face(label: "Click", pad: .a, x: -10, y: 10, size: 72)],
                keys: [Key(label: "Pad mouse", pad: .select)])
        case .x1, .pc98:
            return PadSpec(
                faces: diamond(top: ("3", .x), right: ("1", .a), bottom: ("2", .b), left: ("4", .y), size: 48, spread: 42),
                keys: [])
        case .appleII:
            return PadSpec(
                faces: [Face(label: "0", pad: .a, x: 38, y: -10, size: 60), Face(label: "1", pad: .b, x: -38, y: 22, size: 60)],
                keys: [])
        // MARK: The third batch and the fantasy consoles (ThirdBatch.swift)
        case .channelF, .odyssey2, .gameAndWatch, .vectrex, .superCassetteVision, .superGrafx, .supervision, .megaDuck, .cd32, .naomi, .atomiswave, .pico8, .tic80, .wasm4, .lowResNX, .arduboy, .uzebox, .vircon32, .lutro, .chip8, .cdi, .creatiVision, .myVision, .vmu, .hyperScan, .playdia, .microW8, .gameTank, .uxn:
            return thirdBatchSpec(for: system)
        // MARK: The extras batch (ExtrasBatch.swift)
        case .fmTowns:
            return PadSpec(
                faces: [Face(label: "B", pad: .b, x: -40, y: 26, size: 64), Face(label: "A", pad: .a, x: 40, y: -26, size: 64)],
                keys: [Key(label: "Select", pad: .select), Key(label: "Run", pad: .start)])
        case .bbcMicro:
            // Fire and Space; Return, and Shift-Break, which boots a disc.
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: -30, y: 22, size: 72), Face(label: "Space", pad: .a, x: 50, y: -22, size: 50)],
                keys: [Key(label: "Boot", pad: .select), Key(label: "Return", pad: .start)])
        case .commanderX16, .freeGames:
            return PadSpec(
                faces: diamond(top: ("X", .x), right: ("A", .a), bottom: ("B", .b), left: ("Y", .y), size: 48, spread: 44),
                leftShoulders: lr.0, rightShoulders: lr.1, keys: selectStart)
        case .pcXT, .bk:
            return PadSpec(
                faces: [Face(label: "1", pad: .b, x: -30, y: 22, size: 64), Face(label: "2", pad: .a, x: 50, y: -22, size: 56)],
                keys: [])
        case .p2000t:
            return PadSpec(faces: [Face(label: "Space", pad: .b, x: -10, y: 10, size: 72)], keys: [Key(label: "Return", pad: .start)])
        case .enterprise:
            return PadSpec(
                faces: [Face(label: "Fire", pad: .b, x: -30, y: 22, size: 72), Face(label: "Space", pad: .a, x: 50, y: -22, size: 50)],
                keys: [Key(label: "Return", pad: .start)])
        case .cassetteVision:
            return PadSpec(
                faces: [Face(label: "1", pad: .b, x: -38, y: 0, size: 60), Face(label: "2", pad: .a, x: 38, y: 0, size: 60)],
                keys: [Key(label: "Game", pad: .select), Key(label: "Start", pad: .start)])
        case .ti83:
            // The keys most programs use; the rest are tapped on the calculator's picture.
            return PadSpec(
                faces: diamond(top: ("Enter", .x), right: ("2nd", .a), bottom: ("Alpha", .b), left: ("Mode", .y), size: 46, spread: 44),
                keys: [Key(label: "Clear", pad: .select), Key(label: "On", pad: .start)])
        case .dice:
            return PadSpec(
                faces: [Face(label: "1", pad: .b, x: -38, y: 0, size: 60), Face(label: "2", pad: .a, x: 38, y: 0, size: 60)],
                keys: [Key(label: "Coin", pad: .select), Key(label: "Start", pad: .start)])
        case .doom3:
            return PadSpec(
                faces: diamond(top: ("Light", .y), right: ("Use", .a), bottom: ("Crouch", .b), left: ("Reload", .x), size: 44, spread: 42),
                leftShoulders: [Key(label: "Jump", pad: .l2), Key(label: "Prev", pad: .l)],
                rightShoulders: [Key(label: "Fire", pad: .r2), Key(label: "Next", pad: .r)],
                keys: [Key(label: "PDA", pad: .select), Key(label: "Menu", pad: .start)], leftStick: true, rightStick: true)
        case .quake2:
            return PadSpec(
                faces: diamond(top: ("Y", .y), right: ("Item", .a), bottom: ("Crouch", .b), left: ("X", .x), size: 44, spread: 42),
                leftShoulders: [Key(label: "Jump", pad: .l2), Key(label: "Prev", pad: .l)],
                rightShoulders: [Key(label: "Fire", pad: .r2), Key(label: "Next", pad: .r)],
                keys: [Key(label: "Items", pad: .select), Key(label: "Menu", pad: .start)], leftStick: true, rightStick: true)
        case .gameMusic:
            return PadSpec(
                faces: [Face(label: "Play", pad: .a, x: 0, y: 0, size: 64)],
                leftShoulders: [Key(label: "Previous", pad: .l)], rightShoulders: [Key(label: "Next", pad: .r)], keys: [])
        // Old iPhone games are played by touching the game itself (touchHLE), with no pad.
        case .iphoneOS:
            return PadSpec(faces: [], leftShoulders: [], rightShoulders: [], keys: [])
        }
    }

    /// The third batch's controllers, each pressing the core button its engine reads (ThirdBatch.thirdBatchPadButtons).
    private static func thirdBatchSpec(for system: GameSystem) -> PadSpec {
        let ab = [Face(label: "B", pad: .b, x: -40, y: 26, size: 64), Face(label: "A", pad: .a, x: 40, y: -26, size: 64)]
        switch system {
        case .channelF:
            // The knob: push and pull, twist either way; the console's own buttons behind Start (Console).
            return PadSpec(
                faces: diamond(top: ("Pull", .x), right: ("Twist ↻", .a), bottom: ("Push", .b), left: ("Twist ↺", .y), size: 50, spread: 48),
                keys: [Key(label: "Swap", pad: .select), Key(label: "Console", pad: .start)])
        case .odyssey2:
            // One action button; the console's keyboard is drawn on the picture (Keys), its number keys on the shoulders.
            return PadSpec(
                faces: [Face(label: "Action", pad: .b, x: 0, y: 0, size: 72)],
                leftShoulders: [Key(label: "1", pad: .l), Key(label: "3", pad: .l2)], rightShoulders: [Key(label: "4", pad: .r2), Key(label: "2", pad: .r)],
                keys: [Key(label: "Keys", pad: .select), Key(label: "0", pad: .x)])
        case .gameAndWatch:
            // Most games need only the d-pad or two buttons; Game A, Game B and Time between the grips, as on the units.
            return PadSpec(faces: ab, keys: [Key(label: "Game A", pad: .l), Key(label: "Game B", pad: .r), Key(label: "Time", pad: .l2)])
        case .vectrex:
            // The four buttons in a row along the controller.
            return PadSpec(
                faces: [
                    Face(label: "1", pad: .a, x: -81, y: 10, size: 46), Face(label: "2", pad: .b, x: -27, y: 10, size: 46),
                    Face(label: "3", pad: .x, x: 27, y: 10, size: 46), Face(label: "4", pad: .y, x: 81, y: 10, size: 46),
                ],
                keys: [])
        case .superCassetteVision:
            return PadSpec(
                faces: [Face(label: "2", pad: .b, x: -38, y: 0, size: 60), Face(label: "1", pad: .a, x: 38, y: 0, size: 60)],
                keys: [Key(label: "Console", pad: .select), Key(label: "Pause", pad: .start)])
        case .superGrafx:
            // II on the left, I on the right, as on the PC Engine pad.
            return PadSpec(
                faces: [Face(label: "II", pad: .b, x: -38, y: 0, size: 60), Face(label: "I", pad: .a, x: 38, y: 0, size: 60)],
                keys: [Key(label: "Select", pad: .select), Key(label: "Run", pad: .start)])
        case .supervision, .megaDuck, .arduboy, .lowResNX:
            let keys: [Key] = system == .arduboy ? [] : system == .lowResNX ? [Key(label: "Pause", pad: .start)] : selectStart
            return PadSpec(faces: ab, keys: keys)
        case .cd32:
            // The CD32 pad: red, blue, green and yellow in a diamond, Play between the grips, the shoulders for reverse and forward.
            return PadSpec(
                faces: diamond(top: ("Yellow", .x), right: ("Blue", .a), bottom: ("Red", .b), left: ("Green", .y),
                               colors: [Color(hex: 0xF2C230), Color(hex: 0x2F6FDE), Color(hex: 0xD8343A), Color(hex: 0x2FA35A)],
                               text: [Color(hex: 0x1E1E22), .white, .white, .white]),
                leftShoulders: [Key(label: "Reverse", pad: .l)], rightShoulders: [Key(label: "Forward", pad: .r)],
                keys: [Key(label: "Play", pad: .start)])
        case .naomi, .atomiswave:
            // Arcade buttons, two rows of three as on a Sega panel; Flycast reads 5 on R and 6 on L (the Atomiswave has 5).
            let pads: [RetroPad] = system == .naomi ? [.b, .a, .y, .x, .r, .l] : [.b, .a, .y, .x, .r]
            let colors: [UInt32] = [0xD8343A, 0xF2C230, 0x2F6FDE, 0x2FA35A, 0xE9E9EC, 0x8A4FD0]
            let spots: [(CGFloat, CGFloat)] = [(-56, -26), (0, -38), (56, -48), (-56, 30), (0, 18), (56, 8)]
            let faces = pads.enumerated().map { index, pad in
                let ink = colors[index] == 0xF2C230 || colors[index] == 0xE9E9EC ? Color(hex: 0x1E1E22) : Color.white
                return Face(label: String(index + 1), pad: pad, x: spots[index].0, y: spots[index].1, size: 46, color: Color(hex: colors[index]), text: ink)
            }
            return PadSpec(faces: faces, keys: [Key(label: "Coin", pad: .select), Key(label: "Start", pad: .start)])
        case .pico8:
            return PadSpec(
                faces: [Face(label: "O", pad: .b, x: -40, y: 26, size: 64), Face(label: "X", pad: .a, x: 40, y: -26, size: 64)],
                keys: [Key(label: "Pause", pad: .start)])
        case .tic80:
            return PadSpec(
                faces: diamond(top: ("Y", .x), right: ("B", .a), bottom: ("A", .b), left: ("X", .y), size: 48, spread: 44),
                keys: [])
        case .wasm4:
            return PadSpec(
                faces: [Face(label: "Z", pad: .b, x: -40, y: 26, size: 64), Face(label: "X", pad: .a, x: 40, y: -26, size: 64)],
                keys: [])
        case .uzebox, .lutro:
            return PadSpec(
                faces: diamond(top: ("X", .x), right: ("A", .a), bottom: ("B", .b), left: ("Y", .y), size: 48, spread: 44),
                leftShoulders: lr.0, rightShoulders: lr.1, keys: selectStart)
        case .cdi:
            // The d-pad moves the pointer; buttons 1 and 2 as on the CD-i's remote.
            return PadSpec(
                faces: [Face(label: "1", pad: .b, x: -40, y: 26, size: 64), Face(label: "2", pad: .a, x: 40, y: -26, size: 64)],
                keys: [Key(label: "1 + 2", pad: .y)])
        case .creatiVision:
            return PadSpec(
                faces: [Face(label: "Left", pad: .b, x: -40, y: 26, size: 60), Face(label: "Right", pad: .a, x: 40, y: -26, size: 60)],
                leftShoulders: [Key(label: "Shift", pad: .l2)],
                keys: [Key(label: "Start 1", pad: .select), Key(label: "Start 2", pad: .start)])
        case .myVision:
            return PadSpec(
                faces: diamond(top: ("4", .x), right: ("2", .a), bottom: ("1", .b), left: ("3", .y), size: 48, spread: 44),
                leftShoulders: [Key(label: "Shift 1", pad: .l2)], rightShoulders: [Key(label: "Shift 2", pad: .r2), Key(label: "13", pad: .r)],
                keys: [Key(label: "E", pad: .select), Key(label: "14", pad: .start)])
        case .vmu:
            return PadSpec(faces: ab, keys: [])
        case .hyperScan:
            return PadSpec(
                faces: diamond(top: ("Blue", .x), right: ("Green", .a), bottom: ("Red", .b), left: ("Yellow", .y),
                               colors: [Color(hex: 0x2F6FDE), Color(hex: 0x2FA35A), Color(hex: 0xD8343A), Color(hex: 0xF2C230)],
                               text: [.white, .white, .white, Color(hex: 0x1E1E22)]),
                leftShoulders: [Key(label: "L", pad: .l), Key(label: "L2", pad: .l2)], rightShoulders: [Key(label: "R2", pad: .r2), Key(label: "R", pad: .r)],
                keys: selectStart)
        case .playdia:
            return PadSpec(faces: ab, keys: selectStart)
        case .microW8:
            return PadSpec(
                faces: diamond(top: ("Y", .x), right: ("B", .a), bottom: ("A", .b), left: ("X", .y), size: 48, spread: 44),
                keys: [])
        case .gameTank:
            return PadSpec(
                faces: [Face(label: "C", pad: .x, x: -62, y: 30, size: 54), Face(label: "B", pad: .b, x: 0, y: 0, size: 54),
                        Face(label: "A", pad: .a, x: 62, y: -30, size: 54)],
                keys: [Key(label: "Start", pad: .start)])
        case .uxn:
            return PadSpec(faces: ab, keys: selectStart)
        case .vircon32:
            return PadSpec(
                faces: diamond(top: ("Y", .y), right: ("B", .b), bottom: ("A", .a), left: ("X", .x), size: 48, spread: 44),
                leftShoulders: lr.0, rightShoulders: lr.1, keys: [Key(label: "Start", pad: .start)])
        case .chip8:
            // The hex keypad: the d-pad is 5, 7, 8 and 9; the rest of the keys on the buttons, shoulders and between the grips.
            return PadSpec(
                faces: diamond(top: ("C", .x), right: ("6", .a), bottom: ("0", .b), left: ("2", .y), size: 46, spread: 44),
                leftShoulders: [Key(label: "4", pad: .l), Key(label: "B", pad: .l2)], rightShoulders: [Key(label: "D", pad: .r2), Key(label: "A", pad: .r)],
                keys: [Key(label: "3", pad: .select), Key(label: "1", pad: .start), Key(label: "E", pad: .l3), Key(label: "F", pad: .r3)])
        default:
            return PadSpec(faces: ab, keys: selectStart)
        }
    }
}

/// The built-in on-screen controller: a system's buttons (`PadSpec`) drawn in a `PadStyle`.
struct SkinnedPad: View {
    let input: GameInput
    let style: PadStyle
    let system: GameSystem
    /// Landscape: buttons sit over the picture, so the shell is left out.
    let compact: Bool
    /// Where the player moved each part, and the editor while they are rearranging.
    var layout = TouchLayout()
    var editor: PadLayoutEditor?

    private func movable(_ group: PadGroup) -> MovablePadGroup {
        MovablePadGroup(group: group, layout: layout, landscape: compact, editor: editor)
    }

    private var spec: PadSpec { PadSpec.spec(for: system, wii: input.wiiController) }
    private var showsShell: Bool { style.shell != nil && !compact }
    private var hasSticks: Bool { spec.leftStick || spec.rightStick }
    /// Consoles with two sticks put the left stick first and the d-pad below it.
    private var stickFirst: Bool { spec.leftStick && spec.rightStick }

    var body: some View {
        VStack(spacing: compact ? 6 : 12) {
            if !spec.leftShoulders.isEmpty || !spec.rightShoulders.isEmpty {
                HStack(spacing: 8) {
                    HStack(spacing: 8) { ForEach(spec.leftShoulders) { pill($0, width: spec.leftShoulders.count > 1 ? 58 : 80) } }
                        .modifier(movable(.leftShoulders))
                    Spacer()
                    HStack(spacing: 8) { ForEach(spec.rightShoulders) { pill($0, width: spec.rightShoulders.count > 1 ? 58 : 80) } }
                        // In landscape the game menu button sits in the top-right corner.
                        .padding(.trailing, compact ? 50 : 0)
                        .modifier(movable(.rightShoulders))
                }
            }
            if compact { Spacer(minLength: 0) }
            HStack(alignment: .center) {
                if stickFirst {
                    // Twin-stick consoles: games move with the left stick, so it gets the thumb's resting place.
                    SkinStick(input: input, index: 0, color: style.stick, size: 128).frame(width: 136, height: 136).modifier(movable(.leftStick))
                } else {
                    SkinDPad(input: input, color: style.dpad).frame(width: 136, height: 136).modifier(movable(.dpad))
                }
                Spacer(minLength: 0)
                ZStack {
                    ForEach(spec.faces) { face in
                        faceButton(face).offset(x: face.x, y: face.y)
                    }
                }
                .frame(width: 176, height: 176)
                .modifier(movable(.faces))
            }
            HStack(spacing: style.slantedKeys ? 22 : 12) {
                if stickFirst {
                    SkinDPad(input: input, color: style.dpad).frame(width: 92, height: 92).modifier(movable(.dpad))
                } else if hasSticks {
                    stick(visible: spec.leftStick, color: style.stick).modifier(movable(.leftStick))
                }
                Spacer(minLength: 0)
                Group {
                    if stickFirst && !compact {
                        // Portrait twin-stick pads: d-pad, Select/Start and the right stick share one row, which only
                        // fits a phone's width with the two keys stacked.
                        VStack(spacing: 8) { ForEach(spec.keys) { small($0) } }
                    } else {
                        HStack(spacing: style.slantedKeys ? 22 : 12) { ForEach(spec.keys) { small($0) } }
                    }
                }
                .modifier(movable(.keys))
                Spacer(minLength: 0)
                if hasSticks {
                    SkinStick(input: input, index: 1, color: style.usesButtonColors ? (spec.rightStickColor ?? style.stick) : style.stick,
                              size: stickFirst ? 92 : 62)
                        .opacity(spec.rightStick ? 1 : 0).allowsHitTesting(spec.rightStick)
                        .modifier(movable(.rightStick))
                }
            }
            if !compact { Spacer(minLength: 0) }
        }
        .padding(showsShell ? 18 : 0)
        .background {
            if showsShell, let colors = style.shell {
                let shape = UnevenRoundedRectangle(
                    topLeadingRadius: style.shellCorner, bottomLeadingRadius: style.shellCorner,
                    bottomTrailingRadius: system == .gb && style.usesButtonColors ? 78 : style.shellCorner,
                    topTrailingRadius: style.shellCorner, style: .continuous)
                shape.fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                    .overlay(shape.strokeBorder(.white.opacity(0.22), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
            }
        }
        .opacity(compact && style.shell != nil ? 0.82 : 1)
    }

    private func faceButton(_ face: PadSpec.Face) -> some View {
        let fill = style.usesButtonColors ? (face.color ?? style.face) : style.face
        let ink = style.usesButtonColors ? (face.text ?? style.faceText) : style.faceText
        return hold(face.pad, name: face.label) { pressed in
            VStack(spacing: 3) {
                ZStack {
                    if style.gradientFaces {
                        Circle().fill(Theme.brand)
                    } else {
                        Circle().fill(fill)
                    }
                    // A soft highlight so the button reads as raised.
                    Circle().fill(RadialGradient(
                        colors: [.white.opacity(0.32), .clear], center: .init(x: 0.32, y: 0.26), startRadius: 0, endRadius: face.size * 0.6))
                    if let symbol = face.symbol {
                        Image(systemName: symbol).font(.system(size: face.size * 0.4, weight: .bold)).foregroundStyle(ink)
                    } else if !style.labelsOutside {
                        Text(face.label).font(Theme.display(face.size * 0.36)).foregroundStyle(ink)
                    }
                }
                .frame(width: face.size, height: face.size)
                .shadow(color: .black.opacity(0.35), radius: pressed ? 1 : 5, y: pressed ? 1 : 4)
                .scaleEffect(pressed ? 0.93 : 1)
                .brightness(pressed ? -0.12 : 0)
                if style.labelsOutside && face.symbol == nil {
                    Text(face.label).font(Theme.display(13)).foregroundStyle(compact ? .white : style.label)
                }
            }
        }
    }

    private func pill(_ key: PadSpec.Key, width: CGFloat) -> some View {
        hold(key.pad, name: key.label) { pressed in
            Text(key.label)
                .font(Theme.mono(13, weight: .bold))
                .foregroundStyle(style.keyText)
                .frame(width: width, height: 36)
                .background(style.key, in: Capsule())
                .shadow(color: .black.opacity(0.3), radius: pressed ? 0 : 3, y: pressed ? 0 : 2)
                .brightness(pressed ? -0.15 : 0)
        }
    }

    @ViewBuilder
    private func small(_ key: PadSpec.Key) -> some View {
        if style.slantedKeys {
            hold(key.pad, name: key.label) { pressed in
                VStack(spacing: 8) {
                    Capsule().fill(style.key)
                        .frame(width: 56, height: 17)
                        .rotationEffect(.degrees(-25))
                        .shadow(color: .black.opacity(0.3), radius: pressed ? 0 : 2, y: pressed ? 0 : 2)
                        .brightness(pressed ? -0.15 : 0)
                    Text(key.label.uppercased()).font(Theme.mono(9, weight: .bold)).foregroundStyle(compact ? .white : style.label)
                }
                .frame(width: 66, height: 48)
            }
        } else {
            pill(key, width: key.label.count <= 1 ? 48 : 78)
        }
    }

    /// An analog stick. Index 0 is the left stick, 1 the right.
    @ViewBuilder
    private func stick(visible: Bool, color: Color, index: Int = 0) -> some View {
        if visible {
            SkinStick(input: input, index: index, color: color)
        } else {
            Color.clear.frame(width: 62, height: 62).accessibilityHidden(true)
        }
    }

    /// A button the core understands holds while touched; one it doesn't is drawn but does nothing.
    @ViewBuilder
    private func hold<Label: View>(_ pad: RetroPad?, name: String, @ViewBuilder label: @escaping (Bool) -> Label) -> some View {
        if let pad {
            PadButton(input: input, button: pad, label: label)
        } else {
            label(false).accessibilityLabel("\(name), not available yet")
        }
    }
}

/// The finger positions the stick inside a circular gate. Only the cap coasts on release.
/// A drag walks immediately. Holding the center before dragging temporarily turns
/// the same touch into a Nunchuk swing, leaving the other thumb free for the Remote.
struct WiiNunchukStickContact {
    private var centerDeadline: TimeInterval?
    private(set) var swinging = false

    mutating func move(first: Bool, radius: CGFloat, time: TimeInterval) {
        if first {
            swinging = false
            centerDeadline = radius <= 0.3 ? time + 0.35 : nil
        } else if let deadline = centerDeadline {
            if time >= deadline { swinging = true; centerDeadline = nil }
            else if radius > 0.3 { centerDeadline = nil }
        }
    }
}

/// The light ring of an RGB finish round a stick, live: the rainbow turns once every few seconds and breathes softly.
/// Drawn past its frame, never touched; still when Reduce Motion is on.
struct RGBStickLights: View {
    /// The player's choice to light the sticks on RGB finishes (on unless turned off in the touch-control settings).
    static let preference = "skins.stickLights"
    /// The stick's diameter on screen.
    let size: CGFloat
    /// Where in the cycle this ring starts, so two sticks don't move in step.
    var offset: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let period: Double = 6

    var body: some View {
        let bleed = size * 0.4
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let phase = reduceMotion ? offset : (t / Self.period + offset).truncatingRemainder(dividingBy: 1)
            Canvas { ctx, _ in
                ConsoleControlArtwork.rgbRing(around: CGRect(x: bleed, y: bleed, width: size, height: size), phase: phase, ctx)
            }
        }
        .frame(width: size + bleed * 2, height: size + bleed * 2)
        .padding(-bleed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// On the full-screen overlay: a small round button in the middle of the d-pad (left stick) or of the face buttons
/// (right stick). Press and hold it and it works as that analogue stick: the stick's ring opens round the finger, a drag
/// tilts it, letting go centres it.
struct SkinStickNub: View {
    let input: GameInput
    let index: Int
    /// The button's diameter on screen.
    let size: CGFloat
    var tint: Color?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGSize = .zero
    @State private var held = false
    @State private var atRim = false
    /// The ring that opens while held, and how far the thumb travels in it (as on the overlay's own sticks).
    private var gate: CGFloat { size * 3.6 }
    private var travel: CGFloat { gate * 0.245 }

    var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .overlay {
                Canvas { ctx, canvas in
                    let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                    if held {
                        let ring = CGRect(x: center.x - gate / 2, y: center.y - gate / 2, width: gate, height: gate)
                        ConsoleControlArtwork.stick(in: ring, color: .white, system: nil, offset: offset, held: true, outline: true, tint: tint, ctx)
                    } else {
                        ConsoleControlArtwork.stickNub(in: CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size), tint: tint, ctx)
                    }
                }
                // Room for the thumb pushed to the edge of its travel (it reaches past the ring) and its glow.
                .frame(width: gate * 1.5, height: gate * 1.5)
                .allowsHitTesting(false)
            }
            .overlay {
                PadContact { point, bounds in
                    let dx = point.x - bounds.width / 2, dy = point.y - bounds.height / 2
                    let radius = hypot(dx, dy) / travel
                    let limit = max(1, radius)
                    if !held { held = true; PadHaptics.stickEngaged() }
                    if !atRim && radius >= 0.96 {
                        atRim = true
                        PadHaptics.rim()
                    } else if radius < 0.76 { atRim = false }
                    offset = CGSize(width: dx / limit, height: dy / limit)
                    input.setTouchStick(index, x: Float(offset.width / travel), y: Float(offset.height / travel))
                } finish: { cancelled in
                    input.setTouchStick(index, x: 0, y: 0)
                    if !cancelled { PadHaptics.recenter(distance: hypot(offset.width, offset.height) / travel) }
                    atRim = false
                    withAnimation(reduceMotion || cancelled ? nil : .spring(response: 0.26, dampingFraction: 0.66)) { offset = .zero }
                    held = false
                }
            }
            .accessibilityElement()
            .accessibilityLabel(index == 0 ? "Left stick button" : "Right stick button")
            .accessibilityHint("Touch and hold, then drag to move the stick.")
    }
}

struct SkinStick: View {
    let input: GameInput
    let index: Int
    let color: Color
    var size: CGFloat = 62
    var invisible = false
    var hardwareSystem: GameSystem?
    var outline = false
    var tint: Color?
    var artwork: UIImage?
    var artworkSize: CGSize?
    var hitSize: CGSize?
    var restOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGSize = .zero
    @State private var held = false
    @State private var atRim = false
    @State private var nunchukContact = WiiNunchukStickContact()
    private var travel: CGFloat { max(1, size * 0.245) }

    var body: some View {
        ZStack {
            if let artwork, let artworkSize {
                Image(uiImage: artwork).resizable().frame(width: artworkSize.width, height: artworkSize.height).offset(offset)
            } else {
                StickCap(color: invisible ? .white.opacity(0.65) : color, system: hardwareSystem, offset: offset, held: held, outline: outline, tint: tint)
                    .opacity(invisible && !held ? 0 : 1)
                    .frame(width: size, height: size)
            }
        }
            .offset(restOffset)
            .frame(width: hitSize?.width ?? size, height: hitSize?.height ?? size)
            .overlay {
                PadContact { point, bounds in
                    let dx = point.x - bounds.width / 2 - restOffset.width, dy = point.y - bounds.height / 2 - restOffset.height
                    let radius = hypot(dx, dy) / travel
                    let limit = max(1, radius)
                    if index == 0, input.system == .wii, input.sticksSwing {
                        let wasSwinging = nunchukContact.swinging
                        nunchukContact.move(first: !held, radius: radius, time: ProcessInfo.processInfo.systemUptime)
                        if nunchukContact.swinging && !wasSwinging {
                            input.setTouch(.l3, pressed: true)
                            PadHaptics.stickEngaged()
                        }
                    }
                    if !held { held = true; PadHaptics.stickEngaged() }
                    if !atRim && radius >= 0.96 {
                        atRim = true
                        PadHaptics.rim()
                    } else if radius < 0.76 { atRim = false }
                    offset = CGSize(width: dx / limit, height: dy / limit)
                    input.setTouchStick(index, x: Float(offset.width / travel), y: Float(offset.height / travel))
                } finish: { cancelled in
                    input.setTouchStick(index, x: 0, y: 0)
                    if nunchukContact.swinging { input.setTouch(.l3, pressed: false) }
                    nunchukContact = WiiNunchukStickContact()
                    if !cancelled { PadHaptics.recenter(distance: hypot(offset.width, offset.height) / travel) }
                    held = false
                    atRim = false
                    withAnimation(reduceMotion || cancelled ? nil : .spring(response: 0.26, dampingFraction: 0.66)) { offset = .zero }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(index == 0 ? "Left stick" : "Right stick")
    }
}

private struct StickCap: View, Animatable {
    let color: Color
    let system: GameSystem?
    var offset: CGSize
    let held: Bool
    let outline: Bool
    var tint: Color?
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(offset.width, offset.height) }
        set { offset = CGSize(width: newValue.first, height: newValue.second) }
    }
    /// Room round the stick for its cap, ring and shadow when it is pushed towards an edge (the Joy-Con's cap
    /// overhangs its opening): drawn, never touched.
    private static let bleed: CGFloat = 16

    var body: some View {
        let bleed = Self.bleed
        Canvas { ctx, size in
            let rect = CGRect(x: bleed, y: bleed, width: size.width - bleed * 2, height: size.height - bleed * 2)
            ConsoleControlArtwork.stick(in: rect, color: color, system: system, offset: offset, held: held, outline: outline, tint: tint, ctx)
        }
        .padding(-bleed)
        .allowsHitTesting(false)
    }
}

/// A socket stays in place while its cap follows touch-down, release or cancellation.
struct PadButton<Label: View>: View {
    let input: GameInput
    let button: RetroPad
    var name: String?
    @ViewBuilder let label: (Bool) -> Label
    @State private var pressed = false
    /// A hold button (`GameInput.holdButtons`) kept pressed by an earlier tap.
    @State private var latched = false

    var body: some View {
        label(pressed || latched)
            .overlay {
                PadContact(slides: true) { _, _ in
                    guard !pressed else { return }
                    pressed = true
                    if input.holds(button) {
                        // A tap keeps the button down; the next tap lets it go.
                        latched.toggle()
                        input.setTouch(button, pressed: latched)
                    } else {
                        input.setTouch(button, pressed: true)
                    }
                    PadHaptics.press()
                } finish: { cancelled in
                    pressed = false
                    if !latched { input.setTouch(button, pressed: false) }
                    if !cancelled { PadHaptics.release() }
                }
            }
            .onDisappear {
                // The controls closed (the menu, a controller): a held button doesn't stay down unseen.
                if latched { latched = false; input.setTouch(button, pressed: false) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name ?? "\(String(describing: button)) button")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                input.setTouch(button, pressed: true)
                PadHaptics.press()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if !pressed { input.setTouch(button, pressed: false) } }
            }
    }
}

/// Presses one or more buttons simultaneously while held (for overlay extra and combo buttons).
struct PadComboButton<Label: View>: View {
    let input: GameInput
    let buttons: [RetroPad]
    let name: String
    @ViewBuilder let label: (Bool) -> Label
    @State private var pressed = false

    var body: some View {
        label(pressed)
            .overlay {
                PadContact(slides: true) { _, _ in
                    guard !pressed else { return }
                    pressed = true
                    for button in buttons { input.setTouch(button, pressed: true) }
                    PadHaptics.press()
                } finish: { cancelled in
                    pressed = false
                    for button in buttons { input.setTouch(button, pressed: false) }
                    if !cancelled { PadHaptics.release() }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                for button in buttons { input.setTouch(button, pressed: true) }
                PadHaptics.press()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    if !pressed { for button in buttons { input.setTouch(button, pressed: false) } }
                }
            }
    }
}

/// The same eight-way gate drives the game's direction bits and the visible rocker.
struct SkinDPad: View {
    let input: GameInput
    var color: Color = .white.opacity(0.18)
    var invisible = false
    var segmented = false
    var outline = false
    var well = true
    var crystal = false
    /// The Genesis pad: a round rocker set in a ring with printed arrows.
    var disc = false
    /// Arrows moulded into the cross in its own plastic (the Game Boy Color).
    var engraved = false
    /// The NES cross in its pale cross-shaped frame.
    var framed = false
    /// The Game Boy cross: grip ridges instead of arrows.
    var ridged = false
    /// The DS Lite cross: a dark outline and a groove along each arm.
    var lined = false
    /// The Wii Remote's cross: rounder arm ends and a thinner outline.
    var rounded = false
    /// The 3DS cross: short pale lines on the arms instead of dark grooves.
    var paleLines = false
    /// The GameCube cross: outlined arrows and a dark slot round it, in a shallow hollow of the shell's colour.
    var cube = false
    /// The PSP's keys: thin outlined arrows.
    var hollowArrows = false
    /// The left Joy-Con's four separate round direction buttons.
    var joyCon = false
    /// Tinted glass, for the full-screen overlay.
    var tint: Color?
    /// The shell's colour on clear shells, for parts moulded in it (the Genesis ring).
    var housing: Color?
    var authoredFrame: CGRect?
    @State private var bits: UInt32 = 0

    /// Room round the cross for shadows and the Joy-Con's round buttons, which reach the frame's edge: drawn, never
    /// touched.
    private static let bleed: CGFloat = 14

    var body: some View {
        let bleed = Self.bleed
        Canvas { ctx, size in
            if !invisible || bits != 0 {
                let own = CGRect(x: bleed, y: bleed, width: size.width - bleed * 2, height: size.height - bleed * 2)
                ConsoleControlArtwork.dpad(in: authoredFrame?.offsetBy(dx: bleed, dy: bleed) ?? own,
                                          color: invisible ? .white.opacity(0.22) : color, bits: bits, segmented: segmented, outline: outline, well: well,
                                          crystal: crystal && !outline, disc: disc && !outline, engraved: engraved && !outline,
                                          framed: framed && !outline, ridged: ridged && !outline, lined: lined && !outline, rounded: rounded && !outline, paleLines: paleLines, cube: cube && !outline, hollowArrows: hollowArrows, joyCon: joyCon && !outline, housing: outline ? nil : housing, tint: outline ? tint : nil, ctx)
            }
        }
        .padding(-bleed)
        .allowsHitTesting(false)
        .overlay {
            PadContact { point, size in
                let r = authoredFrame ?? CGRect(origin: .zero, size: size)
                let dx = point.x - r.midX, dy = point.y - r.midY
                let dead = min(r.width, r.height) * 0.14
                var next: UInt32 = 0
                if dx < -dead { next |= RetroPad.left.bit }
                if dx > dead { next |= RetroPad.right.bit }
                if dy < -dead { next |= RetroPad.up.bit }
                if dy > dead { next |= RetroPad.down.bit }
                if next != bits, next != 0 { PadHaptics.direction() }
                apply(next)
            } finish: { cancelled in
                if bits != 0 && !cancelled { PadHaptics.release() }
                apply(0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Direction pad")
    }

    private func apply(_ next: UInt32) {
        guard bits != next else { return }
        let directions = RetroPad.up.bit | RetroPad.down.bit | RetroPad.left.bit | RetroPad.right.bit
        input.touchBits = (input.touchBits & ~directions) | next
        bits = next
    }
}
