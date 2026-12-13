import SwiftUI

/// Persisted by library UUID so another title on the same core keeps its own defaults.
struct GamePreferences: Codable, Equatable {
    enum Aspect: String, Codable, CaseIterable {
        /// fill: the picture is stretched to the whole space it is shown in (the screen with a controller, or the
        /// skin's screen), whatever the game's shape.
        case original = "Original", standard = "4:3", wide = "16:9", fill = "Fill screen"

        var ratio: CGFloat? {
            switch self {
            case .original, .fill: nil
            case .standard: 4.0 / 3
            case .wide: 16.0 / 9
            }
        }
    }

    var aspect = Aspect.original
    var smoothPixels = false
    var resolution = ""
    // Optional for preferences saved before local play supported mixed inputs.
    var touchPlayerOne: Bool?
    var dsTopScreenOnTV: Bool?
    /// DS: the touch screen first (on top, or on the left in landscape) and the top screen second.
    var dsSwapScreens: Bool?
    /// DS: played on its side like a book (Brain Age); nil is the usual upright DS.
    var dsBook: DSBook?
    var translateText: Bool?

    enum VitaTouchMode: String, Codable, CaseIterable {
        case front, rear, both

        var title: String {
            switch self {
            case .front: "Front screen"
            case .rear: "Rear pad"
            case .both: "Front and rear"
            }
        }

        func next(_ step: Int) -> Self {
            let choices = Self.allCases
            let index = choices.firstIndex(of: self) ?? 0
            return choices[(index + step + choices.count) % choices.count]
        }
    }
    var vitaTouchMode: VitaTouchMode?
    /// How the picture fills the screen while the on-screen controls show. Nil follows Settings' default.
    var touchPicture: TouchPicture?
    /// On-screen buttons a tap keeps pressed until the next tap (`GameInput.holdButtons`), as `RetroPad` bits. Nil: none.
    var holdButtons: UInt32?
    /// Where Adjust picture put the game picture, held upright and held sideways (`PicturePlacement`). Nil: as usual.
    var picturePortrait: PicturePlacement?
    var pictureLandscape: PicturePlacement?

    private static func key(_ id: UUID) -> String { "game.preferences." + id.uuidString }

    static func read(_ id: UUID, from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key(id)), let stored = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return stored
    }

    func save(_ id: UUID, to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key(id)) }
    }

    // An unset switch inherits the setting chosen in older versions of Texel.
    var wiiMotionPlus: Bool?
    var wiiPhoneMotion: Bool?
    /// Aim with iPhone, while iPhone motion is on; nil is on.
    var wiiPhoneAim: Bool?
    var wiiStickSwing: Bool?
    /// 3DS: motion from the device or player 1's controller; nil uses the default (on).
    var n3dsMotion: Bool?
    /// Nil starts the game with the controller `WiiController.suggested(forGameID:)` picks for it.
    var wiiController: WiiController?
    /// Nil is Automatic: a Pro Controller, or handheld for a Switch game that refuses one.
    var switchController: SwitchController?
    /// Switch graphics (`SwitchGraphics`); nil follows Settings' default. Render scale ("0.5"..."2"), anisotropic
    /// filtering ("auto", "2"..."16") and docked mode.
    var switchResolutionScale: String?
    var switchAnisotropy: String?
    var switchDocked: Bool?
    /// Kestrel Lab graphics test letters for the Switch engine (`SwitchGraphics.gfxTests`); nil is none.
    var switchGfxTest: String?
    /// True turns controller rumble off for this game (`ControllerRumble`); nil follows Settings.
    var rumbleOff: Bool?

    // Per-game PlayStation 2 (ARMSX2) core options; nil uses the core default.
    var ps2EEFloatMode: String?
    var ps2GSQueueMode: String?
    var ps2Speedups: String?

    // Enhancements; nil is off.
    /// GameCube/Wii: Dolphin's widescreen hack. PS2: the game's widescreen patch, shown at 16:9.
    var widescreen: Bool?
    /// PS2: the game's patch that renders progressive frames instead of interlaced ones.
    var noInterlacing: Bool?
    /// Loads the HD texture packs installed for the game (`TexturePacks`).
    var hdTextures: Bool?
    /// Upscales the core's picture to the screen with MetalFX instead of plain filtering (Vulkan-rendered consoles).
    /// Nil follows the performance profile (on in Performance, off otherwise).
    var metalFX: Bool?
    /// Nil follows the default profile chosen in Settings.
    var performanceProfile: PerformanceProfile?
    /// The language the console tells the game to use. Nil follows Settings' default, else the iPhone's language.
    var gameLanguage: GameLanguage?
    /// LCD grid, CRT or scanlines over the picture (`ScreenEffect`). Nil follows Settings' default for the console.
    var screenEffect: ScreenEffect?
    /// True once the player chose to keep the effect when the game ran below full speed: no more notices for this game.
    var keepsScreenEffectWhenSlow: Bool?
    /// Frames the game runs ahead out of sight to answer buttons sooner (`RunAhead`). Nil follows Settings' default.
    var runAhead: RunAhead?
    /// How much sound is queued ahead of the speaker (`SoundLatency`). Nil follows Settings' default.
    var soundLatency: SoundLatency?

    // Home computers.
    /// Commodore 64: the controller is the joystick in port 1 instead of port 2. Most games read port 2, some port 1.
    var c64JoystickPortOne: Bool?
    /// The machine a computer game runs on, as the core's own option value (`Computers.modelChoices`). Nil: the default.
    var computerModel: String?
    /// ZX Spectrum: the joystick interface the game reads (`Computers.spectrumJoysticks`). Nil: Kempston.
    var computerJoystick: String?
    /// Game Boy and Game Boy Color: run on SameBoy (Super Game Boy borders and colours) instead of mGBA. Its save states
    /// aren't mGBA's, so states made on one engine don't load on the other.
    var gameBoySameBoy: Bool?
    /// The core this game runs on, as `LibretroCore.Kind`'s raw value, on consoles with more than one (`CoreChoice`).
    /// Nil follows Settings › Emulator cores (and `gameBoySameBoy` above, kept from older versions).
    var core: String?

    func profile(global: PerformanceProfile = .global()) -> PerformanceProfile { performanceProfile ?? global }

    /// The picture's fit while the on-screen controls show: this game's choice, else Settings' default.
    func touchPictureFit(global: TouchPicture = .global()) -> TouchPicture { touchPicture ?? global }

    func usesMetalFX(for system: GameSystem, global: PerformanceProfile = .global()) -> Bool {
        metalFX ?? profile(global: global).metalFX(for: system)
    }

    /// The language this game starts in, or nil on a console that takes no language.
    func language(for system: GameSystem, global: GameLanguage? = GameLanguage.global(),
                  preferred: [String] = Locale.preferredLanguages) -> GameLanguage? {
        GameLanguage.resolve(gameLanguage, for: system, global: global, preferred: preferred)
    }

    /// The core options a game starts with: the profile's and the language, then this game's own, so a resolution
    /// chosen for the game wins.
    func launchOptions(for system: GameSystem, kind: LibretroCore.Kind, global: PerformanceProfile = .global(),
                       language: GameLanguage? = GameLanguage.global(),
                       preferred: [String] = Locale.preferredLanguages) -> [String: String] {
        return profile(global: global).coreOptions(for: kind)
            .merging(GameLanguage.coreOptions(for: system, kind: kind, language: self.language(for: system, global: language, preferred: preferred))) { _, new in new }
            .merging(coreOptions(for: system)) { _, chosen in chosen }
    }

    static func supportsMetalFX(_ system: GameSystem) -> Bool { [.gamecube, .wii, .ps2, .psp, .n3ds].contains(system) }

    static func supportsWidescreen(_ system: GameSystem) -> Bool { [.gamecube, .wii, .ps2].contains(system) }

    static let ps2EEFloatChoices = ["Native", "Exact"]
    static let ps2GSQueueChoices = ["Park", "Spin", "Ordinary"]
    static let ps2SpeedupsChoices = ["Auto", "Enabled", "Disabled"]

    static func resolutions(for system: GameSystem) -> (key: String, values: [String])? {
        switch system {
        case .dreamcast: ("reicast_internal_resolution", ["640x480", "1280x960", "1920x1440"])
        case .gamecube, .wii: ("dolphin_efb_scale", ["1", "2", "3", "4"])
        case .n3ds: ("citra_resolution_factor", ["1", "2", "3"])
        case .n64: ("mupen64plus-43screensize", ["320x240", "640x480", "960x720", "1280x960"])
        case .psp: ("ppsspp_internal_resolution", ["480x272", "960x544", "1440x816"])
        case .ps2: ("armsx2_upscale", ["1x", "2x", "3x", "4x"])
        default: nil
        }
    }

    /// A note on the heavier resolutions (three times native and up), stronger on iPhones with less than 8 GB of
    /// memory (before the iPhone 15 Pro), where they are least likely to keep full speed.
    static func resolutionWarning(_ value: String, system: GameSystem,
                                  memory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> String? {
        guard let values = resolutions(for: system)?.values, let index = values.firstIndex(of: value), index >= 2 else { return nil }
        return memory < 7_500_000_000
            ? "Likely too heavy for this iPhone: the game may slow down and the phone run warm."
            : "Heavy: needs a recent iPhone. If the game slows down, pick a lower one."
    }

    func coreOptions(for system: GameSystem) -> [String: String] {
        var result: [String: String] = [:]
        if let choices = Self.resolutions(for: system), choices.values.contains(resolution) {
            result[choices.key] = resolution
        }
        if system == .ps2 {
            if let fpu = ps2EEFloatMode, Self.ps2EEFloatChoices.contains(fpu) { result["armsx2_ee_fpu"] = fpu }
            if let queue = ps2GSQueueMode, Self.ps2GSQueueChoices.contains(queue) { result["armsx2_gs_queue_mode"] = queue }
            if let speed = ps2Speedups, Self.ps2SpeedupsChoices.contains(speed) { result["armsx2_speedups"] = speed }
            if widescreen == true { result["armsx2_widescreen_patches"] = "enabled"; result["armsx2_aspect_ratio"] = "16:9" }
            if noInterlacing == true { result["armsx2_no_interlacing_patches"] = "enabled" }
        }
        if system == .gamecube || system == .wii {
            if widescreen == true { result["dolphin_widescreen_hack"] = "enabled" }
            if hdTextures == true { result["dolphin_load_custom_textures"] = "enabled" }
        }
        if system == .psp, hdTextures == true { result["ppsspp_texture_replacement"] = "enabled" }
        if system == .n3ds, hdTextures == true { result["citra_custom_textures"] = "enabled" }
        // GLideN64 packs; full alpha is what packs made for GLideN64 expect.
        if system == .n64, hdTextures == true {
            result["mupen64plus-txHiresEnable"] = "True"
            result["mupen64plus-txHiresFullAlphaChannel"] = "True"
        }
        if system == .c64, c64JoystickPortOne == true { result["vice_joyport"] = "1" }
        if let model = computerModel, let choices = Computers.modelChoices(for: system), choices.models.contains(where: { $0.id == model }) {
            result[choices.key] = model
        }
        return result
    }
}

/// How the game picture fills its space while the on-screen controls show: the whole picture in its own shape (Fit),
/// the space filled with the picture's edges cut off (Fill), or the space filled out of shape (Stretch). Settings holds
/// the default for every game; each game can choose its own in Game settings.
enum TouchPicture: String, Codable, CaseIterable, Identifiable {
    case fit, fill, stretch

    var id: Self { self }
    static let preferenceKey = "touchPicture.default"

    var title: String {
        switch self {
        case .fit: "Fit"
        case .fill: "Fill"
        case .stretch: "Stretch"
        }
    }

    var summary: String {
        switch self {
        case .fit: "The whole picture in its own shape, with bars where it doesn't reach."
        case .fill: "Fills the space; the picture's edges are cut off."
        case .stretch: "Fills the space; the picture is pulled out of shape."
        }
    }

    static func global(_ defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .fit
    }

    /// Games drawn by the main player. The Switch, Wii U and web PS2 players and the DS and 3DS (two screens) keep their
    /// own layouts.
    static func supports(_ game: Game) -> Bool {
        ![GameSystem.nds, .n3ds, .nintendoSwitch, .wiiu].contains(game.system) && !game.usesWebPS2Core
    }
}

struct GamePreferencesView: View {
    private enum Row: String, Identifiable {
        case performanceProfile, aspect, smooth, resolution, wiiuScreens, dualLayout, dsSwap, dsBook, ps2EEFloat, ps2GSQueue, ps2Speedups, tv, dsTopScreenOnTV, touchPlayerOne, wiiController, switchController, profile, controls
        case gameLanguage, screenEffect, runAhead, soundLatency
        case widescreen, noInterlacing, hdTextures, texturePack, metalFX
        // Home computers.
        case c64JoystickPort, computerModel, computerJoystick
        case core
        case online
        case touchPicture, holdButtons
        case switchResolution, switchAnisotropy, switchDocked, switchGfxTest, rumble
        case cheats
        var id: Self { self }
        var title: String {
            switch self {
            case .performanceProfile: "Performance profile"
            case .aspect: "Aspect ratio"
            case .smooth: "Smooth pixels"
            case .resolution: "Internal resolution"
            case .wiiuScreens: "Screens"
            case .dualLayout: "Screen layout"
            case .dsSwap: "Swap screens"
            case .dsBook: "Hold sideways"
            case .wiiController: "Wii controller"
            case .switchController: "Switch controller"
            case .ps2EEFloat: "EE floating point"
            case .ps2GSQueue: "GS packet queue"
            case .ps2Speedups: "Interpreter speed-ups"
            case .tv: "Play on a TV"
            case .dsTopScreenOnTV: "Screens split between TV and phone"
            case .touchPlayerOne: "Touch controls for Player 1"
            case .profile: "Profile"
            case .controls: "Touch controls"
            case .widescreen: "Widescreen"
            case .noInterlacing: "Sharper picture (no interlacing)"
            case .hdTextures: "HD textures"
            case .texturePack: "Add HD texture pack"
            case .metalFX: "Sharper upscaling (MetalFX)"
            case .gameLanguage: "Game language"
            case .screenEffect: "Screen effect"
            case .runAhead: "Run-ahead"
            case .soundLatency: "Sound latency"
            case .c64JoystickPort: "Joystick in port 1"
            case .computerModel: "Model"
            case .computerJoystick: "Joystick"
            case .core: "Core"
            case .online: "Online"
            case .touchPicture: "Picture with touch controls"
            case .holdButtons: "Hold buttons"
            case .switchResolution: "Resolution scale"
            case .switchAnisotropy: "Anisotropic filtering"
            case .switchDocked: "Console mode"
            case .switchGfxTest: "Graphics test"
            case .rumble: "Rumble"
            case .cheats: "Cheats"
            }
        }
    }

    private struct Choice: Identifiable {
        let id: String
        let title: String
        var detail: String?
    }

    let game: Game
    /// The paused game's picture when Game settings opens from the pause menu: the screen effect list previews on it.
    let pausedFrame: CGImage?
    @Environment(MappingStore.self) private var mappings
    @Environment(ControllerManager.self) private var pad
    @Environment(SkinStore.self) private var skins
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var preferences: GamePreferences
    @State private var focus: Row = .aspect
    @State private var picker: Row?
    @State private var optionFocus = ""
    @State private var tvExpanded = false
    @State private var showTouchControls = false
    @State private var showCheats = false
    @State private var cheatsOn = 0
    /// Which Wii U pictures the player shows; the same switches as the pause menu's Display row.
    @AppStorage("wiiu.showGamePadScreen") private var showGamePadScreen = true
    @AppStorage("wiiu.padOnly") private var padOnly = false
    @State private var importingPack = false
    @State private var installedPacks: [String] = []
    /// The screen effect list's picture of this game (the paused frame, else its newest save state's), loaded when the
    /// list opens; and whether the preview shows it or the sample scene.
    @State private var effectGamePicture: CGImage?
    @State private var effectShowsGame = true
    /// Bumped when a controller presses confirm on the Online row (`OnlineGameRow` turns it on or off).
    @State private var onlineSignal = 0
    /// A Switch game's title id, for its graphics cache (read from the file once, when Game settings opens).
    @State private var switchTitleID: UInt64?
    /// Adds packs in the background; keeps going (and keeps its result) if Game settings closes.
    private var packs: TexturePackInstaller { TexturePackInstaller.shared }

    init(game: Game, pausedFrame: CGImage? = nil) {
        self.game = game
        self.pausedFrame = pausedFrame
        _preferences = State(initialValue: .read(game.id))
        // A controller starts on the first row: the performance profile where the console has one.
        if PerformanceProfile.supports(game.system) && !game.usesWebPS2Core { _focus = State(initialValue: .performanceProfile) }
    }

    private var displayRows: [Row] {
        let system = game.system
        guard system != .wiiu else { return [.wiiuScreens] }
        var rows: [Row] = []
        if PerformanceProfile.supports(system) && !game.usesWebPS2Core { rows.append(.performanceProfile) }
        if ![GameSystem.nds, .n3ds].contains(system) { rows.append(.aspect) }
        if TouchPicture.supports(game) { rows.append(.touchPicture) }
        if ![GameSystem.wii, .gamecube, .ps2, .psp, .n3ds].contains(system) { rows.append(.smooth) }
        if ScreenEffect.supports(system) { rows.append(.screenEffect) }
        if GamePreferences.resolutions(for: system) != nil { rows.append(.resolution) }
        if system == .nds || system == .n3ds { rows.append(.dualLayout) }
        if system == .nds { rows.append(.dsSwap) }
        // Holding the DS like a book (Brain Age) is for the iPhone Duo, open with the fold down the middle.
        if system == .nds && FoldingPhone.isCurrent { rows.append(.dsBook) }
        // Consoles with more than one core (Settings › Emulator cores).
        if CoreChoice.supports(system) && !game.usesWebPS2Core { rows.append(.core) }
        return rows
    }

    private var ps2Rows: [Row] {
        game.system == .ps2 && !game.usesWebPS2Core ? [.ps2EEFloat, .ps2GSQueue, .ps2Speedups] : []
    }

    private var controllerRows: [Row] {
        var rows: [Row] = [.tv]
        if game.system == .nds || game.system == .n3ds { rows.append(.dsTopScreenOnTV) }
        if game.system.supportsTouchMultiplayer { rows.append(.touchPlayerOne) }
        if game.system == .wii { rows.append(.wiiController) }
        if game.system == .nintendoSwitch { rows.append(.switchController) }
        if game.system == .c64 { rows.append(.c64JoystickPort) }
        if Computers.modelChoices(for: game.system) != nil { rows.append(.computerModel) }
        if game.system == .zxSpectrum { rows.append(.computerJoystick) }
        if !holdChoices.isEmpty { rows.append(.holdButtons) }
        if ControllerRumble.supports(game.system) && !game.usesWebPS2Core { rows.append(.rumble) }
        return rows + [.profile, .controls]
    }

    /// The on-screen buttons of this console that a tap can keep pressed: face buttons, shoulders and keys with a
    /// console button behind them, each once.
    private var holdChoices: [(id: String, title: String, pad: RetroPad)] {
        guard !game.usesWebPS2Core else { return [] }
        let spec = PadSpec.spec(for: game.system)
        var seen = Set<UInt32>()
        var result: [(id: String, title: String, pad: RetroPad)] = []
        let named: [(String, RetroPad?)] = spec.faces.map { ($0.label, $0.pad) }
            + (spec.leftShoulders + spec.rightShoulders + spec.keys).map { ($0.label, $0.pad) }
        for (label, pad) in named {
            guard let pad, !seen.contains(pad.rawValue) else { continue }
            seen.insert(pad.rawValue)
            result.append((id: String(pad.rawValue), title: label, pad: pad))
        }
        return result
    }

    private var holdSummary: String {
        let mask = preferences.holdButtons ?? 0
        let names = holdChoices.filter { mask & $0.pad.bit != 0 }.map(\.title)
        return names.isEmpty ? "None".localized : names.joined(separator: ", ")
    }

    private var enhancementRows: [Row] {
        guard !game.usesWebPS2Core else { return [] }
        var rows: [Row] = []
        if GamePreferences.supportsWidescreen(game.system) { rows.append(.widescreen) }
        if game.system == .ps2 { rows.append(.noInterlacing) }
        if GamePreferences.supportsMetalFX(game.system) { rows.append(.metalFX) }
        if TexturePacks.supports(game.system) { rows += [.hdTextures, .texturePack] }
        return rows
    }

    /// The console's language, on consoles whose core can tell the game which one to use.
    private var languageRows: [Row] {
        GameLanguage.supports(game.system) && !game.usesWebPS2Core ? [.gameLanguage] : []
    }

    /// Run-ahead, on the lighter consoles that support it.
    private var responseRows: [Row] {
        game.system.supportsRunAhead ? [.runAhead] : []
    }

    /// Sound latency, on the games the libretro player runs (`SoundLatency`).
    private var soundRows: [Row] {
        SoundLatency.supports(game) ? [.soundLatency] : []
    }

    /// Online play, on the consoles whose cores have it (`OnlinePlay`).
    private var onlineRows: [Row] {
        OnlinePlay.Console(game.system) != nil && !game.usesWebPS2Core ? [.online] : []
    }

    /// Switch graphics: render scale, filtering and docked mode (`SwitchGraphics`).
    private var switchRows: [Row] {
        game.system == .nintendoSwitch ? [.switchResolution, .switchAnisotropy, .switchDocked, .switchGfxTest] : []
    }

    /// Cheats can be set up before the game starts, the same screen the pause menu opens.
    private var cheatRows: [Row] {
        game.system.cheatDirectory != nil && !game.usesWebPS2Core ? [.cheats] : []
    }

    private var allRows: [Row] { displayRows + cheatRows + responseRows + soundRows + languageRows + enhancementRows + onlineRows + switchRows + ps2Rows + controllerRows }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                AdaptiveForm {
                    if !displayRows.isEmpty {
                        Section {
                            ForEach(displayRows) { row($0) }
                        } header: {
                            Text(game.displayTitle)
                        } footer: {
                            Text(game.system == .wiiu ? "Shows the TV picture and the GamePad's screen together, or one of them. Applies to every Wii U game."
                                 : game.system == .nds ? "Screen layout is for every DS game, in landscape; Swap screens is for this game and changes at once. Other display changes apply the next time you start this game."
                                 : game.system == .n3ds ? "Screen layout is for every 3DS game, in landscape. Other display changes apply the next time you start this game."
                                 : ScreenEffect.supports(game.system) ? "The screen effect changes when you go back to the game. Other display changes apply the next time you start this game."
                                 : "Display changes apply the next time you start this game.")
                        }
                    }
                    if !cheatRows.isEmpty {
                        Section {
                            ForEach(cheatRows) { row($0) }
                        } footer: {
                            Text("Turn cheats on before you play. Codes that need the game running to be identified (3DS, GameCube and Wii) can be added here once the game has been started.")
                        }
                    }
                    if !responseRows.isEmpty {
                        Section {
                            ForEach(responseRows) { row($0) }
                        } footer: {
                            Text("Runs the game a frame or two ahead out of sight so buttons answer sooner. It takes more power; if the game slows down, run-ahead steps back on its own. Changes when you go back to the game.")
                        }
                    }
                    if !soundRows.isEmpty {
                        Section {
                            ForEach(soundRows) { row($0) }
                        } footer: {
                            Text("How much sound is kept ready ahead of the speaker. Lower answers sooner; higher rides out slow moments without crackling. Automatic plays the sound as the game sends it, as before. Changes when you go back to the game.")
                        }
                    }
                    if !languageRows.isEmpty {
                        Section {
                            ForEach(languageRows) { row($0) }
                        } footer: {
                            Text("The game uses this language if it includes it; otherwise the game picks its own. Changes apply the next time you start this game.")
                        }
                    }
                    if !enhancementRows.isEmpty {
                        Section {
                            ForEach(enhancementRows) { row($0) }
                        } header: {
                            Text("Enhancements")
                        } footer: {
                            Text(enhancementFooter.localized)
                        }
                    }
                    if !onlineRows.isEmpty {
                        Section {
                            ForEach(onlineRows) { row($0) }
                        } header: {
                            Text("Online")
                        } footer: {
                            Text("Servers, names and passphrases are in Settings › Online. While online, cheats, save-state loading, rewind and fast-forward are off.")
                        }
                    }
                    if !switchRows.isEmpty || switchTitleID != nil {
                        Section {
                            ForEach(switchRows) { row($0) }
                            if let titleID = switchTitleID {
                                SwitchGraphicsCacheButton(titleID: titleID)
                            }
                        } header: {
                            Text("Switch graphics")
                        } footer: {
                            Text(switchRows.isEmpty ? "" : "Lower resolution scales run faster; higher ones look sharper and run heavier. Defaults for every Switch game are in Settings › Nintendo Switch graphics. Changes apply the next time you start this game.")
                        }
                    }
                    if !ps2Rows.isEmpty {
                        Section {
                            ForEach(ps2Rows) { row($0) }
                        } header: {
                            Text("PlayStation 2 core")
                        } footer: {
                            Text("Applied before the console starts and isolated to this game.")
                        }
                    }
                } trailing: {
                    Section("Controller") {
                        ForEach(controllerRows) { row($0) }
                    }
                }
                .onChange(of: focus) { _, row in
                    if pad.isConnected { withAnimation { scroll.scrollTo(row.id, anchor: .center) } }
                }
            }
            .navigationTitle("Game settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationDestination(item: $picker) { row in choiceList(row) }
            .tint(Theme.v)
            .modifier(InGameControls(game: game, presented: $showTouchControls, supportsImports: game.system != .wiiu && !game.usesWebPS2Core))
        }
        .sheet(isPresented: $showCheats, onDismiss: countCheats) {
            Group {
                GameCheatsView(game: game, rom: library.fileURL(for: game), session: nil)
            }
            .texelEnvironment()
        }
        .onAppear {
            countCheats()
            if !allRows.contains(focus) { focus = allRows[0] }
            pad.push("game-preferences", handle)
        }
        .onDisappear { pad.pop("game-preferences") }
        .task {
            refreshPacks()
            if game.system == .nintendoSwitch { switchTitleID = SwitchPackage.titleID(of: library.fileURL(for: game)) }
        }
        .fileImporter(isPresented: $importingPack, allowedContentTypes: [.folder, .zip, .data]) { result in
            guard let url = try? result.get() else { return }
            packs.start(url, game: game, file: library.fileURL(for: game))
        }
        .onChange(of: packs.state(for: game)) { _, state in
            switch state {
            case .added?:
                preferences.hdTextures = true
                refreshPacks()
            case .failed?:
                refreshPacks()
            default: break
            }
        }
        .alert("Pack for another game", isPresented: Binding(get: {
            if case .confirm? = packs.state(for: game) { return true }
            return false
        }, set: { _ in })) {
            Button("Add anyway") { packs.answer(addAnyway: true, game: game, file: library.fileURL(for: game)) }
            Button("Cancel", role: .cancel) { packs.answer(addAnyway: false, game: game, file: library.fileURL(for: game)) }
        } message: {
            if case .confirm(let question)? = packs.state(for: game) { Text(question) }
        }
        .onChange(of: preferences) { _, value in value.save(game.id) }
    }

    @ViewBuilder private func row(_ item: Row) -> some View {
        Group {
            switch item {
            case .performanceProfile:
                // The profile in effect; the list says whether it is the default or this game's own.
                let current = effectiveProfile.title.localized
                Button {
                    open(item)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title.localized)
                            Text(effectiveProfile.summary.localized).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(current).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title.localized)
                .accessibilityValue(current)
                .accessibilityHint(effectiveProfile.summary.localized)
            case .holdButtons:
                Button {
                    open(item)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title.localized)
                            Text("A tap keeps the button pressed; another tap lets it go.").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(holdSummary).foregroundStyle(.secondary).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title.localized)
                .accessibilityValue(holdSummary)
            case .aspect, .touchPicture, .resolution, .wiiuScreens, .dualLayout, .dsBook, .wiiController, .switchController, .ps2EEFloat, .ps2GSQueue, .ps2Speedups, .profile, .gameLanguage, .screenEffect, .runAhead, .soundLatency, .computerModel, .computerJoystick, .switchResolution, .switchAnisotropy, .switchDocked, .switchGfxTest, .core:
                let current = (choices(item).first { $0.id == selected(item) }?.title ?? "").localized
                Button {
                    open(item)
                } label: {
                    HStack {
                        Text(item.title.localized)
                        Spacer()
                        Text(current.localized).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title.localized)
                .accessibilityValue(current)
            case .smooth:
                Toggle(item.title.localized, isOn: $preferences.smoothPixels)
            case .dsSwap:
                Toggle(isOn: Binding(get: { preferences.dsSwapScreens == true }, set: { preferences.dsSwapScreens = $0 })) {
                    Text(item.title.localized)
                    Text("Touch screen on top, or on the left in landscape.")
                }
            case .tv:
                DisclosureGroup(isExpanded: $tvExpanded) {
                    Toggle(isOn: Binding(get: { ExternalGameDisplay.shared.enabled }, set: { ExternalGameDisplay.shared.enabled = $0 })) {
                        Text("Game on the TV")
                        Text("Off: the TV mirrors this device's screen. Applies to every game.")
                    }
                    if ExternalGameDisplay.shared.connected {
                        Label("External display connected", systemImage: "tv")
                    }
                    Text("Connect an external display by cable, or open Screen Mirroring in Control Center and choose an AirPlay receiver on the same Wi-Fi network.")
                    Text("During play, the game fills the TV at the TV's own resolution and this device becomes the controller: use the touch controls here or pair a controller in Bluetooth settings. DS and 3DS put the top screen on the TV and the touch screen here; the Wii U puts the GamePad screen here. In the library the TV mirrors this device.")
                } label: {
                    Label(item.title.localized, systemImage: "airplayvideo")
                }
            case .dsTopScreenOnTV:
                Toggle(isOn: Binding(get: { preferences.dsTopScreenOnTV != false }, set: { preferences.dsTopScreenOnTV = $0 })) {
                    Text(item.title.localized)
                    Text("The top screen goes on the TV and the touch screen stays on this device. Swap them from the pause menu.")
                }
            case .touchPlayerOne:
                Toggle(isOn: Binding(get: { preferences.touchPlayerOne == true }, set: { preferences.touchPlayerOne = $0 })) {
                    Text(item.title.localized)
                    Text("Connected controllers start at Player 2.")
                }
            case .controls:
                Button(item.title.localized) { showTouchControls = true }
            case .cheats:
                Button {
                    showCheats = true
                } label: {
                    LabeledContent(item.title.localized) {
                        Text(cheatSummary)
                    }
                }
            case .online:
                OnlineGameRow(game: game, toggleSignal: onlineSignal)
            case .rumble:
                Toggle(isOn: Binding(get: { preferences.rumbleOff != true }, set: { preferences.rumbleOff = $0 ? nil : true })) {
                    Text(item.title.localized)
                    Text((ControllerRumble.isEnabled()
                          ? "Shakes your controller when the game rumbles, or taps the iPhone gently without one. Applies the next time you start this game."
                          : "Controller rumble is off for every game in Settings.").localized)
                }
            case .c64JoystickPort:
                Toggle(isOn: Binding(get: { preferences.c64JoystickPortOne == true }, set: { preferences.c64JoystickPortOne = $0 ? true : nil })) {
                    Text(item.title.localized)
                    Text("Most Commodore 64 games read the joystick in port 2. Turn this on for one that reads port 1. Applies the next time you start this game.")
                }
            case .widescreen:
                Toggle(isOn: Binding(get: { preferences.widescreen == true }, set: { preferences.widescreen = $0 ? true : nil })) {
                    Text(item.title.localized)
                    Text((game.system == .ps2 ? "Uses the game's widescreen patch, where there is one." : "Draws more of the scene at the sides. Some games show glitches at the edges.").localized)
                }
            case .metalFX:
                Toggle(isOn: Binding(get: { usesMetalFX }, set: { preferences.metalFX = $0 })) {
                    Text(item.title.localized)
                    Text("Enlarges the game's picture to your screen with Apple's MetalFX, for cleaner edges than plain smoothing. Uses a little GPU time.")
                }
            case .noInterlacing:
                Toggle(isOn: Binding(get: { preferences.noInterlacing == true }, set: { preferences.noInterlacing = $0 ? true : nil })) {
                    Text(item.title.localized)
                    Text("Uses the game's patch to draw full frames instead of alternating lines, where there is one.")
                }
            case .hdTextures:
                Toggle(isOn: Binding(get: { preferences.hdTextures == true }, set: { preferences.hdTextures = $0 ? true : nil })) {
                    Text(item.title.localized)
                    Text(packSummary)
                }
            case .texturePack:
                let state = packs.state(for: game)
                Button { importingPack = true } label: {
                    HStack {
                        Label(item.title.localized, systemImage: "photo.stack")
                        Spacer()
                        if state?.isBusy == true { ProgressView() }
                    }
                }
                .disabled(state?.isBusy == true)
                switch state {
                case .working(let line)?: Text(line).font(.caption).foregroundStyle(.secondary)
                case .added(let line)?: Label(line, systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.green)
                case .failed(let line)?: Text(line).font(.caption).foregroundStyle(.red)
                default: EmptyView()
                }
                if !installedPacks.isEmpty, state?.isBusy != true {
                    Button("Remove texture pack", role: .destructive) {
                        TexturePacks.remove(for: game, file: library.fileURL(for: game))
                        packs.clear(game)
                        preferences.hdTextures = nil
                        refreshPacks()
                    }
                }
            }
        }
        .id(item.id)
        .listRowBackground(pad.isConnected && focus == item ? Theme.brand.opacity(0.16) : nil)
        .accessibilityIdentifier("preferences." + item.rawValue)
    }

    /// The profile this game runs with: its own choice, or the default from Settings.
    private var effectiveProfile: PerformanceProfile { preferences.profile() }

    private var usesMetalFX: Bool { preferences.usesMetalFX(for: game.system) }

    private var enhancementFooter: String {
        switch game.system {
        case .gamecube, .wii: "Texture packs come as a folder or .zip named with the game's ID, such as GALE01. Changes apply the next time you start this game."
        case .ps2: "Texture packs come as a folder or .zip named with the game's serial, such as SLUS-20946. Widescreen and sharper-picture patches exist for many games, not all. Changes apply the next time you start this game."
        case .psp: "Texture packs come as a folder or .zip named with the game's ID, such as ULUS10041. Changes apply the next time you start this game."
        case .n64: "Texture packs come as a folder of PNGs named with the name inside the game file, such as SUPER MARIO 64, or as a ready-made .htc or .hts file. They also show in Files › Kestrel Lab › Texture Packs. Changes apply the next time you start this game."
        default: "Texture packs come as a folder or .zip named with the game's title ID. Changes apply the next time you start this game."
        }
    }

    private func refreshPacks() {
        let file = library.fileURL(for: game)
        let system = game
        Task.detached(priority: .utility) {
            let names = TexturePacks.installed(for: system, file: file)
            await MainActor.run { installedPacks = names }
        }
    }

    /// The HD textures row's second line: the pack this game uses, by its own name.
    private var packSummary: String {
        guard !installedPacks.isEmpty else { return "No pack added for this game yet.".localized }
        let names = installedPacks.filter { !$0.contains("_HIRESTEXTURES.") }
        let installed = (names.isEmpty ? installedPacks : names).joined(separator: ", ")
        if let own = TexturePacks.packName(for: game) {
            return String(format: "Pack: %@ (kept as %@)".localized, own, installed)
        }
        return String(format: "Pack: %@".localized, installed)
    }

    private func choices(_ row: Row) -> [Choice] {
        switch row {
        case .aspect:
            // Fill screen is drawn by the libretro player only; the Switch and the web PS2 player have their own views.
            let fills = game.system != .nintendoSwitch && !game.usesWebPS2Core
            return GamePreferences.Aspect.allCases.filter { $0 != .fill || fills }
                .map { Choice(id: $0.rawValue, title: $0.rawValue) }
        case .touchPicture:
            let global = TouchPicture.global()
            return [Choice(id: "", title: String(format: "Use default (%@)".localized, global.title.localized))]
                + TouchPicture.allCases.map { Choice(id: $0.rawValue, title: $0.title, detail: $0.summary) }
        case .holdButtons:
            return holdChoices.map { Choice(id: $0.id, title: $0.title) }
        case .performanceProfile:
            let global = PerformanceProfile.global()
            return [Choice(id: "", title: String(format: "Use default (%@)".localized, global.title.localized))]
                + PerformanceProfile.allCases.map {
                    Choice(id: $0.rawValue, title: $0.title.localized,
                           detail: $0.summary)
                }
        case .resolution:
            let values = GamePreferences.resolutions(for: game.system)?.values ?? []
            return [Choice(id: "", title: PerformanceProfile.supports(game.system) ? "Set by profile" : "Core default")] + values.map {
                Choice(id: $0, title: $0.count == 1 ? $0 + "×" : $0,
                       detail: GamePreferences.resolutionWarning($0, system: game.system))
            }
        case .ps2EEFloat:
            return [Choice(id: "", title: "Core default (Native)")] + GamePreferences.ps2EEFloatChoices.map { Choice(id: $0, title: $0) }
        case .ps2GSQueue:
            return [Choice(id: "", title: "Core default (Park)")] + GamePreferences.ps2GSQueueChoices.map { Choice(id: $0, title: $0) }
        case .ps2Speedups:
            return [Choice(id: "", title: "Core default (Auto)")] + GamePreferences.ps2SpeedupsChoices.map { Choice(id: $0, title: $0) }
        case .dualLayout:
            return DualScreenLayout.choices(for: game.system).map { Choice(id: $0.rawValue, title: $0.name) }
        case .dsBook:
            return [Choice(id: "", title: "Off", detail: "The DS held upright, as most games are played.")]
                + DSBook.allCases.map { Choice(id: $0.rawValue, title: $0.title,
                                               detail: "For games played with the DS on its side, like Brain Age.") }
        case .wiiuScreens:
            return [Choice(id: "both", title: "Both screens"), Choice(id: "tv", title: "TV only"), Choice(id: "gamepad", title: "GamePad only")]
        case .wiiController:
            return [Choice(id: "", title: "Automatic")] + WiiController.allCases.map { Choice(id: $0.rawValue, title: $0.title) }
        case .switchResolution:
            let fallback = SwitchGraphics.defaultScale() ?? preferences.profile().switchRenderScale
            return [Choice(id: "", title: String(format: "Use default (%@)".localized, SwitchGraphics.scaleTitle(fallback)))]
                + SwitchGraphics.scales.map { Choice(id: $0, title: SwitchGraphics.scaleTitle($0), detail: SwitchGraphics.scaleDetail($0)) }
        case .switchAnisotropy:
            let fallback = SwitchGraphics.anisotropyTitle(SwitchGraphics.defaultAnisotropy() ?? "").localized
            return [Choice(id: "", title: String(format: "Use default (%@)".localized, fallback)),
                    Choice(id: "auto", title: "Auto", detail: SwitchGraphics.anisotropyDetail(""))]
                + SwitchGraphics.anisotropies.map { Choice(id: $0, title: SwitchGraphics.anisotropyTitle($0), detail: SwitchGraphics.anisotropyDetail($0)) }
        case .switchDocked:
            let fallback = SwitchGraphics.modeTitle(docked: SwitchGraphics.defaultDocked()).localized
            return [Choice(id: "", title: String(format: "Use default (%@)".localized, fallback)),
                    Choice(id: "handheld", title: SwitchGraphics.modeTitle(docked: false), detail: SwitchGraphics.modeDetail(docked: false)),
                    Choice(id: "docked", title: SwitchGraphics.modeTitle(docked: true), detail: SwitchGraphics.modeDetail(docked: true))]
        case .switchGfxTest:
            return [Choice(id: "", title: "None", detail: "Normal play. The tests are for finding the cause of black blocks in Hogwarts Legacy.")]
                + SwitchGraphics.gfxTests.map { Choice(id: $0.id, title: $0.title, detail: $0.detail) }
        case .switchController:
            return [Choice(id: "", title: "Automatic", detail: SwitchController.automaticDetail)]
                + SwitchController.allCases.map { Choice(id: $0.rawValue, title: $0.title, detail: $0.detail) }
        case .gameLanguage:
            var languages = GameLanguage.console(game.system)?.languages ?? []
            // A Switch game lists only the languages it includes, once the engine has read them from the game.
            if game.system == .nintendoSwitch, let id = SwitchPackage.titleID(of: library.fileURL(for: game)),
               let own = GameLanguage.switchGameLanguages(titleID: id & ~0x1FFF) {
                languages = own
            }
            // No choice of its own: Settings' default if there is one, else the iPhone's language. Either way the list
            // names the language the game will actually get on this console.
            let global = GameLanguage.global()
            let resolved = GameLanguage.resolve(nil, for: game.system, global: global)?.title(among: languages) ?? ""
            let first = String(format: (global == nil ? "Automatic (%@)" : "Use default (%@)").localized, resolved)
            return [Choice(id: "", title: first)] + languages.map { Choice(id: $0.rawValue, title: $0.title(among: languages)) }
        case .screenEffect:
            let global = ScreenEffect.global(for: game.system)
            return [Choice(id: "", title: String(format: "Use default (%@)".localized, global.title.localized))]
                + ScreenEffect.choices(for: game.system).map { Choice(id: $0.rawValue, title: $0.title, detail: $0.summary) }
        case .core:
            let automatic = CoreChoice.systemDefault(for: game.system) == nil ? CoreChoice.automaticSummary(for: game.system) : nil
            let first = Choice(id: "", title: String(format: "Use default (%@)".localized, CoreChoice.defaultTitle(for: game.system)),
                               detail: automatic)
            return [first] + CoreChoice.options(for: game.system).map { Choice(id: $0.id, title: $0.name, detail: $0.summary) }
        case .soundLatency:
            let global = SoundLatency.global()
            return [Choice(id: "", title: String(format: "Use default (%@)".localized, global.title.localized))]
                + SoundLatency.allCases.map { Choice(id: String($0.rawValue), title: $0.title, detail: $0.summary) }
        case .runAhead:
            let global = RunAhead.global()
            return [Choice(id: "", title: String(format: "Use default (%@)".localized, global.title.localized))]
                + RunAhead.allCases.map { Choice(id: String($0.rawValue), title: $0.title) }
        case .computerModel:
            let models = Computers.modelChoices(for: game.system)?.models ?? []
            return models.enumerated().map { index, model in
                Choice(id: index == 0 ? "" : model.id, title: index == 0 ? String(format: "%@ (default)".localized, model.title) : model.title)
            }
        case .computerJoystick:
            return Computers.spectrumJoysticks.enumerated().map { index, stick in Choice(id: index == 0 ? "" : stick.id, title: stick.title) }
        case .profile:
            return [Choice(id: "", title: "Console default")] + mappings.profiles(for: game.system).map {
                Choice(id: $0.id.uuidString, title: $0.name)
            }
        default:
            return []
        }
    }

    private func selected(_ row: Row) -> String {
        switch row {
        case .performanceProfile: preferences.performanceProfile?.rawValue ?? ""
        case .aspect: preferences.aspect.rawValue
        case .touchPicture: preferences.touchPicture?.rawValue ?? ""
        case .resolution: preferences.resolution
        case .ps2EEFloat: preferences.ps2EEFloatMode ?? ""
        case .ps2GSQueue: preferences.ps2GSQueueMode ?? ""
        case .ps2Speedups: preferences.ps2Speedups ?? ""
        case .profile: mappings.choice(for: game)?.id.uuidString ?? ""
        case .wiiuScreens: showGamePadScreen ? "both" : (padOnly ? "gamepad" : "tv")
        case .dualLayout: skins.screenLayout(for: game.system).rawValue
        case .dsBook: preferences.dsBook?.rawValue ?? ""
        case .wiiController: preferences.wiiController?.rawValue ?? ""
        case .switchController: preferences.switchController?.rawValue ?? ""
        case .switchResolution: preferences.switchResolutionScale ?? ""
        case .switchAnisotropy: preferences.switchAnisotropy ?? ""
        case .switchDocked: preferences.switchDocked.map { $0 ? "docked" : "handheld" } ?? ""
        case .switchGfxTest: preferences.switchGfxTest ?? ""
        case .gameLanguage: preferences.gameLanguage?.rawValue ?? ""
        case .screenEffect: preferences.screenEffect?.rawValue ?? ""
        case .runAhead: preferences.runAhead.map { String($0.rawValue) } ?? ""
        case .soundLatency: preferences.soundLatency.map { String($0.rawValue) } ?? ""
        case .core: preferences.core ?? (preferences.gameBoySameBoy == true ? LibretroCore.Kind.sameboy.rawValue : "")
        case .computerModel: preferences.computerModel ?? ""
        case .computerJoystick: preferences.computerJoystick ?? ""
        default: ""
        }
    }

    private func open(_ row: Row) {
        focus = row
        if row == .screenEffect && effectGamePicture == nil {
            effectGamePicture = pausedFrame ?? ScreenEffectSamples.gamePicture(for: game.id)
        }
        let options = choices(row)
        optionFocus = options.first(where: { $0.id == selected(row) })?.id ?? options.first?.id ?? ""
        picker = row
    }

    private func choose(_ id: String, for row: Row) {
        switch row {
        case .performanceProfile:
            preferences.performanceProfile = PerformanceProfile(rawValue: id)
        case .aspect:
            if let aspect = GamePreferences.Aspect(rawValue: id) { preferences.aspect = aspect }
        case .touchPicture:
            preferences.touchPicture = TouchPicture(rawValue: id)
        case .holdButtons:
            // Several can be on: each choice turns its button on or off.
            guard let raw = UInt32(id), raw < 32 else { break }
            let mask = (preferences.holdButtons ?? 0) ^ (UInt32(1) << raw)
            preferences.holdButtons = mask == 0 ? nil : mask
        case .resolution:
            preferences.resolution = id
        case .ps2EEFloat:
            preferences.ps2EEFloatMode = id.isEmpty ? nil : id
        case .ps2GSQueue:
            preferences.ps2GSQueueMode = id.isEmpty ? nil : id
        case .ps2Speedups:
            preferences.ps2Speedups = id.isEmpty ? nil : id
        case .dualLayout:
            if let layout = DualScreenLayout(rawValue: id) { skins.setScreenLayout(layout, for: game.system) }
        case .dsBook:
            preferences.dsBook = DSBook(rawValue: id)
        case .wiiuScreens:
            showGamePadScreen = id == "both"
            padOnly = id == "gamepad"
        case .wiiController:
            preferences.wiiController = WiiController(rawValue: id)
        case .switchController:
            preferences.switchController = SwitchController(rawValue: id)
        case .switchResolution:
            preferences.switchResolutionScale = SwitchGraphics.scales.contains(id) ? id : nil
        case .switchAnisotropy:
            preferences.switchAnisotropy = id == "auto" || SwitchGraphics.anisotropies.contains(id) ? id : nil
        case .switchDocked:
            let docked: Bool? = id == "docked" ? true : (id == "handheld" ? false : nil)
            preferences.switchDocked = docked
        case .switchGfxTest:
            preferences.switchGfxTest = SwitchGraphics.gfxTests.contains(where: { $0.id == id }) ? id : nil
        case .gameLanguage:
            preferences.gameLanguage = GameLanguage(rawValue: id)
        case .screenEffect:
            preferences.screenEffect = ScreenEffect(rawValue: id)
            // A new choice gets a new chance to warn about speed.
            preferences.keepsScreenEffectWhenSlow = nil
        case .runAhead:
            preferences.runAhead = Int(id).flatMap(RunAhead.init(rawValue:))
        case .soundLatency:
            preferences.soundLatency = Int(id).flatMap(SoundLatency.init(rawValue:))
        case .core:
            preferences.core = id.isEmpty ? nil : id
            // The older Game Boy switch gives way to the list.
            preferences.gameBoySameBoy = nil
        case .computerModel:
            preferences.computerModel = id.isEmpty ? nil : id
        case .computerJoystick:
            preferences.computerJoystick = id.isEmpty ? nil : id
        case .profile:
            if selected(row) != id {
                mappings.setChoice(mappings.profile(UUID(uuidString: id)), for: game)
            }
        default: break
        }
    }

    private func choiceList(_ row: Row) -> some View {
        ScrollViewReader { scroll in
            List {
                if row == .screenEffect {
                    Section {
                        ScreenEffectPreview(effect: previewEffect, system: game.system, gamePicture: effectGamePicture,
                                            showsGamePicture: $effectShowsGame)
                    }
                }
                Section {
                    ForEach(choices(row)) { option in
                        choiceRow(option, in: row)
                    }
                } footer: {
                    if row == .core {
                        Text(CoreChoice.switchNote(for: game.system).localized)
                    }
                }
            }
            .labelStyle(.tealIcon)
            .onChange(of: optionFocus, initial: true) { _, id in
                if pad.isConnected { scroll.scrollTo(id, anchor: .center) }
            }
        }
        .navigationTitle(row.title.localized)
        .accessibilityIdentifier("preferences.choices")
        .tint(Theme.v)
    }

    private func choiceRow(_ option: Choice, in row: Row) -> some View {
        let chosen = isChosen(option.id, in: row)
        let focused = pad.isConnected && option.id == optionFocus
        return Button {
            choose(option.id, for: row)
            // Hold buttons takes several; the screen effect list stays open so the preview shows the new choice.
            if row == .screenEffect {
                optionFocus = option.id
            } else if row != .holdButtons {
                picker = nil
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title.localized)
                    if let detail = option.detail { Text(detail.localized).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                if chosen { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(option.id)
        .listRowBackground(focused ? Theme.brand.opacity(0.16) : nil)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// The effect the screen effect list's preview draws: the one a controller is on, else the chosen one. "Use default"
    /// previews Settings' default for this console.
    private var previewEffect: ScreenEffect {
        let id = pad.isConnected ? optionFocus : selected(.screenEffect)
        return ScreenEffect(rawValue: id) ?? ScreenEffect.global(for: game.system)
    }

    /// Hold buttons is a list of switches; every other list has one choice.
    private func isChosen(_ id: String, in row: Row) -> Bool {
        if row == .holdButtons {
            guard let raw = UInt32(id), raw < 32 else { return false }
            return (preferences.holdButtons ?? 0) & (UInt32(1) << raw) != 0
        }
        return id == selected(row)
    }

    /// How many of the game's saved cheats are on, for the Cheats row.
    private var cheatSummary: String {
        cheatsOn == 0 ? "Off".localized : String(format: "%d on".localized, cheatsOn)
    }

    private func countCheats() {
        cheatsOn = GameCheat.saved(for: game.id).filter(\.enabled).count
    }

    private func handle(_ command: PadCommand) {
        if showCheats { return }
        if showTouchControls {
            if command == .back { showTouchControls = false }
            return
        }
        if let picker {
            let ids = choices(picker).map(\.id)
            guard let index = ids.firstIndex(of: optionFocus) else { self.picker = nil; return }
            switch command {
            case .up, .left: optionFocus = ids[max(0, index - 1)]
            case .down, .right: optionFocus = ids[min(index + 1, ids.count - 1)]
            case .confirm:
                choose(optionFocus, for: picker)
                if picker != .holdButtons { self.picker = nil }
            case .back: self.picker = nil
            default: break
            }
            return
        }
        let rows = allRows
        guard let index = rows.firstIndex(of: focus) else { return }
        switch command {
        case .up: focus = rows[max(0, index - 1)]
        case .down: focus = rows[min(index + 1, rows.count - 1)]
        case .back: dismiss()
        case .confirm:
            switch focus {
            case .performanceProfile, .aspect, .touchPicture, .holdButtons, .resolution, .wiiuScreens, .dualLayout, .dsBook, .wiiController, .switchController, .ps2EEFloat, .ps2GSQueue, .ps2Speedups, .profile, .gameLanguage, .screenEffect, .runAhead, .soundLatency, .computerModel, .computerJoystick, .switchResolution, .switchAnisotropy, .switchDocked, .switchGfxTest, .core: open(focus)
            case .smooth: preferences.smoothPixels.toggle()
            case .dsSwap: preferences.dsSwapScreens = preferences.dsSwapScreens != true
            case .tv: tvExpanded.toggle()
            case .dsTopScreenOnTV: preferences.dsTopScreenOnTV = preferences.dsTopScreenOnTV == false
            case .touchPlayerOne: preferences.touchPlayerOne = preferences.touchPlayerOne != true
            case .controls: showTouchControls = true
            case .cheats: showCheats = true
            case .widescreen: preferences.widescreen = preferences.widescreen == true ? nil : true
            case .noInterlacing: preferences.noInterlacing = preferences.noInterlacing == true ? nil : true
            case .hdTextures: preferences.hdTextures = preferences.hdTextures == true ? nil : true
            case .metalFX: preferences.metalFX = !usesMetalFX
            case .texturePack: importingPack = true
            case .c64JoystickPort: preferences.c64JoystickPortOne = preferences.c64JoystickPortOne == true ? nil : true
            case .online: onlineSignal += 1
            case .rumble: preferences.rumbleOff = preferences.rumbleOff == true ? nil : true
            }
        case .left, .right:
            let forward = command == .right
            switch focus {
            case .performanceProfile, .aspect, .touchPicture, .resolution, .wiiuScreens, .dualLayout, .dsBook, .wiiController, .switchController, .ps2EEFloat, .ps2GSQueue, .ps2Speedups, .profile, .gameLanguage, .screenEffect, .runAhead, .soundLatency, .computerModel, .computerJoystick, .switchResolution, .switchAnisotropy, .switchDocked, .switchGfxTest, .core:
                let ids = choices(focus).map(\.id)
                if let index = ids.firstIndex(of: selected(focus)) {
                    choose(ids[min(max(index + (forward ? 1 : -1), 0), ids.count - 1)], for: focus)
                }
            case .smooth: preferences.smoothPixels = forward
            case .dsSwap: preferences.dsSwapScreens = forward
            case .tv: tvExpanded = forward
            case .dsTopScreenOnTV: preferences.dsTopScreenOnTV = forward
            case .touchPlayerOne: preferences.touchPlayerOne = forward
            case .controls, .texturePack, .online, .holdButtons, .cheats: break
            case .widescreen: preferences.widescreen = forward ? true : nil
            case .noInterlacing: preferences.noInterlacing = forward ? true : nil
            case .hdTextures: preferences.hdTextures = forward ? true : nil
            case .metalFX: preferences.metalFX = forward
            case .c64JoystickPort: preferences.c64JoystickPortOne = forward ? true : nil
            case .rumble: preferences.rumbleOff = forward ? nil : true
            }
        default: break
        }
    }
}
