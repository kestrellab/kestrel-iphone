import Foundation

/// A retro look drawn over the game picture: the pixel grid of a handheld's LCD, or the scanlines, mask and curve of
/// a tube TV. Only for consoles whose frames Texel draws itself (`supports`); the shaders are in ScreenEffects.metal.
/// Software-rendered frames are drawn by ScreenEffectLayer.swift; the PSP's Vulkan frames by the hardware presenter
/// (HardwareRender/TexelScreenEffectHW.m).
///
/// The player picks a default in Settings for handhelds and one for TV consoles, and can override it per game.
/// Pocket Green, Soft Panel and Arcade Tube each suit only some consoles (`suits`); anywhere else they draw as None.
enum ScreenEffect: String, Codable, CaseIterable, Identifiable {
    case none, lcd, crt, scanlines, pocketGreen, softPanel, arcadeTube
    /// Only the curve of a tube, for a skin that draws the glass around it (`AppleIIMonitor`). Never offered as a choice.
    case curvedGlass

    var id: Self { self }

    var title: String {
        switch self {
        case .none: "No effect"
        case .lcd: "LCD grid"
        case .crt: "CRT"
        case .scanlines: "Scanlines"
        case .pocketGreen: "Pocket Green"
        case .softPanel: "Soft Panel"
        case .arcadeTube: "Arcade Tube"
        case .curvedGlass: "Curved glass"
        }
    }

    /// One line under the choice.
    var summary: String {
        switch self {
        case .none: "The game's pixels as they are."
        case .lcd: "The fine grid between the pixels of a handheld's screen."
        case .crt: "A tube TV: scanlines, a colour mask, a soft glow and a slight curve."
        case .scanlines: "Flat scanlines and a light mask. The lightest on the battery."
        case .pocketGreen: "Four shades of pea green on a dotted screen, like the first pocket handhelds."
        case .softPanel: "A gently blurred, slightly washed-out handheld panel with a faint pixel grid."
        case .arcadeTube: "A cabinet monitor: a stronger curve, rounded dark corners, bold scanlines and a stripe mask."
        case .curvedGlass: "The curve of a tube and nothing else."
        }
    }

    /// Whether this effect is offered for a console, among those `supports` allows. Pocket Green is for the Game Boy
    /// family, Soft Panel for handhelds and Arcade Tube for TV consoles; the first four suit every supported console.
    func suits(_ system: GameSystem) -> Bool {
        guard Self.supports(system) else { return false }
        switch self {
        case .pocketGreen: return Self.gameBoyFamily.contains(system)
        case .softPanel: return Self.handhelds.contains(system)
        case .arcadeTube: return Self.tvConsoles.contains(system)
        case .none, .lcd, .crt, .scanlines: return true
        case .curvedGlass: return false
        }
    }

    /// The effects a game's own settings offer, in order.
    static func choices(for system: GameSystem) -> [Self] { allCases.filter { $0.suits(system) } }

    /// The effects Settings offers for a group of consoles (`handhelds` or `tvConsoles`): any that suits one of them.
    static func choices(forGroup systems: Set<GameSystem>) -> [Self] {
        allCases.filter { effect in systems.contains { effect.suits($0) } }
    }

    static let gameBoyFamily: Set<GameSystem> = [.gb, .gbc, .gba]

    /// The consoles whose frames go through Texel's own presentation, early enough that the effect suits them.
    /// The PSP renders with Vulkan, but its presenter draws the effect too. Later consoles (PS2, GameCube, Wii,
    /// Wii U, 3DS, Vita, Switch) aren't offered it.
    static func supports(_ system: GameSystem) -> Bool { handhelds.contains(system) || tvConsoles.contains(system) }

    static let handhelds: Set<GameSystem> = [.gb, .lynx, .gameGear, .gbc, .ngp, .wonderSwan, .gba, .nds, .psp, .pokemonMini,
                                             .gameAndWatch, .supervision, .megaDuck, .arduboy, .vmu]
    static let tvConsoles: Set<GameSystem> = [.atari2600, .nes, .sg1000, .masterSystem, .snes, .pcEngine, .genesis, .segaCD, .sega32x, .jaguar, .n64, .saturn, .ps1, .arcade, .neoGeo, .neoGeoCD,
                                              .intellivision, .colecoVision, .atari5200, .atari7800, .pcfx,
                                              .msx, .c64, .amiga, .dos,
                                              .pet, .appleII, .atari8bit, .vic20, .zx81, .zxSpectrum, .x1, .pc98, .amstradCPC, .plus4, .mac, .c128, .atariST,
                                              .channelF, .odyssey2, .superCassetteVision, .superGrafx, .cd32, .naomi, .atomiswave, .uzebox,
                                              .cdi, .creatiVision, .myVision, .hyperScan, .playdia,
                                              .fmTowns, .bbcMicro, .commanderX16, .pcXT, .p2000t, .bk, .enterprise, .cassetteVision]

    /// Where Settings keeps the default for each group of consoles.
    static let handheldPreferenceKey = "screenEffect.handheld"
    static let tvPreferenceKey = "screenEffect.tv"

    static func preferenceKey(for system: GameSystem) -> String? {
        if handhelds.contains(system) { return handheldPreferenceKey }
        if tvConsoles.contains(system) { return tvPreferenceKey }
        return nil
    }

    /// Settings' default for this console's group; None until the player picks one, and None for a console the
    /// chosen effect doesn't suit (Pocket Green for a DS game).
    static func global(for system: GameSystem, _ defaults: UserDefaults = .standard) -> Self {
        guard let key = preferenceKey(for: system), let effect = defaults.string(forKey: key).flatMap(Self.init),
              effect.suits(system) else { return .none }
        return effect
    }

    /// Shader settings for one console, packed as the fourth vector of `ScreenEffectUniforms`.
    /// LCD grid: x is how dark the lines between pixels are, y darkens mid-tones like the unlit screens of the
    /// Game Boy family (games were drawn for them; DS and PSP screens are lit). CRT and Arcade Tube: x is the
    /// brightness boost. Pocket Green: x is how much of the bare panel shows between the dots. Soft Panel: x is how strong the grid is,
    /// y how far the colours wash towards grey, z darkens mid-tones as the LCD grid's y does. The PSP's presenter
    /// passes only x and y.
    func parameters(for system: GameSystem) -> SIMD4<Float> {
        let unlit: Float = Self.gameBoyFamily.contains(system) ? 1 : 0
        switch self {
        case .lcd: return SIMD4(18, unlit, 0, 0)
        case .crt: return SIMD4(1.25, 0, 0, 0)
        case .pocketGreen: return SIMD4(0.35, 0, 0, 0)
        case .softPanel: return SIMD4(0.22, 0.12, unlit, 0)
        case .arcadeTube: return SIMD4(1.55, 0, 0, 0)
        case .scanlines, .none, .curvedGlass: return .zero
        }
    }

    /// The code `texel_hw_set_screen_effect` takes.
    var hardwareCode: Int32 {
        switch self {
        case .none, .curvedGlass: 0
        case .lcd: 1
        case .crt: 2
        case .scanlines: 3
        case .pocketGreen: 4
        case .softPanel: 5
        case .arcadeTube: 6
        }
    }
}

extension GamePreferences {
    /// The effect this game is drawn with: its own choice, else Settings' default for its kind of console. An effect
    /// that doesn't suit the console draws as None.
    func screenEffect(for system: GameSystem, defaults: UserDefaults = .standard) -> ScreenEffect {
        guard ScreenEffect.supports(system) else { return .none }
        let effect = screenEffect ?? ScreenEffect.global(for: system, defaults)
        return effect.suits(system) ? effect : .none
    }
}

/// Watches a game's speed while a screen effect is on, so the player can be offered to turn the effect off when the
/// game can't keep full speed. Fed once a second with the frames the core produced (`EmulatorSession.measuredFPS`).
/// The first seconds after starting are skipped (loading runs slow on its own), and so is any second the watch is
/// told not to count (no effect, paused, fast-forward), which also starts the count again.
struct ScreenEffectSpeedWatch: Equatable {
    /// Below this share of full speed a second counts as slow.
    static let slowShare = 0.9
    /// Slow seconds in a row before the notice.
    static let slowSeconds = 8
    /// Seconds of play skipped after the game starts.
    static let warmUpSeconds = 10

    private(set) var playedSeconds = 0
    private(set) var slowInARow = 0

    /// Records one second. True on the second that completes a slow run (the notice is due).
    mutating func record(framesPerSecond measured: Double, fullSpeed: Double, counting: Bool) -> Bool {
        guard counting, fullSpeed > 0 else { slowInARow = 0; return false }
        playedSeconds += 1
        guard playedSeconds > Self.warmUpSeconds else { return false }
        if measured < fullSpeed * Self.slowShare { slowInARow += 1 } else { slowInARow = 0 }
        return slowInARow == Self.slowSeconds
    }
}
