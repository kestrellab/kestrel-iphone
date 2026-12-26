import SwiftUI

/// An App Store icon with the system's rounded-square shape and a lettered placeholder while it loads.
struct AppIconView: View {
    let app: StoreApp
    var size: CGFloat = 64

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        AsyncImage(url: app.artworkURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.brand
                    Text(String(app.name.prefix(1)))
                        .font(Theme.display(size * 0.42))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.14)))
    }
}

/// Search the App Store for a game and pin it to the launcher.
struct AddAppSheet: View {
    @Environment(LauncherStore.self) private var launcher
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [StoreApp] = []
    @State private var isSearching = false
    @State private var searched = false

    var body: some View {
        NavigationStack {
            List {
                if results.isEmpty && !isSearching {
                    Section {
                        Text(searched
                            ? "No games matched. Check the spelling or try the developer's name."
                            : "Search for a game you have installed and pin it. Kestrel Lab opens it from the launcher.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                ForEach(results) { app in
                    HStack(spacing: 12) {
                        AppIconView(app: app, size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).font(.headline).lineLimit(1)
                            Text(app.developer).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button(launcher.isPinned(app) ? "Pinned" : "Pin") { launcher.togglePin(app) }
                            .buttonStyle(.bordered)
                            .tint(launcher.isPinned(app) ? .secondary : Theme.v)
                    }
                }
            }
            .labelStyle(.tealIcon)
            .overlay { if isSearching { ProgressView() } }
            .softScrollEdges()
            .navigationTitle("Add an iOS game")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Game name")
            .onSubmit(of: .search) { runSearch() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func runSearch() {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return }
        isSearching = true
        Task {
            results = await launcher.search(term)
            isSearching = false
            searched = true
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PadHaptics.preference) private var controlHaptics = true
    @AppStorage("showClockInGame") private var showClockInGame = false
    @AppStorage(FrameRate.showKey) private var showFrameRate = false
    @AppStorage(PerformanceProfile.preferenceKey) private var performanceProfile = PerformanceProfile.balanced
    /// Empty is Automatic: the iPhone's language.
    @AppStorage(GameLanguage.preferenceKey) private var gameLanguage = ""
    @AppStorage(SwitchPlayerName.key) private var switchPlayerName = ""
    /// Switch graphics defaults (`SwitchGraphics`): empty scale follows the performance profile, empty filtering is Auto.
    @AppStorage(SwitchGraphics.scaleKey) private var switchScale = ""
    @AppStorage(SwitchGraphics.anisotropyKey) private var switchAnisotropy = ""
    @AppStorage(SwitchGraphics.dockedKey) private var switchDocked = false
    @AppStorage(ControllerRumble.enabledKey) private var controllerRumble = true
    @AppStorage(ControllerRumble.strengthKey) private var rumbleStrength = 1.0
    @AppStorage(ScreenEffect.handheldPreferenceKey) private var handheldEffect = ScreenEffect.none
    @AppStorage(ScreenEffect.tvPreferenceKey) private var tvEffect = ScreenEffect.none
    @AppStorage(RunAhead.preferenceKey) private var runAhead = RunAhead.off
    @AppStorage(SoundLatency.preferenceKey) private var soundLatency = SoundLatency.automatic
    @AppStorage(GameAudioSession.silentModeKey) private var soundInSilentMode = false
    @AppStorage(TouchPicture.preferenceKey) private var touchPicture = TouchPicture.fit
    @AppStorage(LibraryDisplay.hideNamesKey) private var hideGameNames = false
    /// The group of settings on show, as in Settings on the PC: chips along the top pick it.
    @AppStorage("settings.category") private var category = SettingsCategory.display
    @State private var showOnboarding = false
    @State private var showWhatsNew = false

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                if category == .display {
                    Section {
                        Picker("Layout with touch", selection: $app.touchLayout) {
                            ForEach(AppModel.LayoutMode.allCases) { Text($0.label.localized).tag($0) }
                        }
                        .accessibilityIdentifier("settings.touchLayout")
                        Picker("Layout with a controller", selection: $app.controllerLayout) {
                            ForEach(AppModel.LayoutMode.allCases) { Text($0.label.localized).tag($0) }
                        }
                        .accessibilityIdentifier("settings.controllerLayout")
                        Toggle("Hide game names in the grid", isOn: $hideGameNames)
                            .accessibilityIdentifier("settings.hideGameNames")
                    } footer: {
                        Text("The home screen switches between these as a controller connects and disconnects. A controller works in both: in the Library it moves through Jump back in, the consoles and the games. Hiding names shows covers only. Rename a game from its page or by pressing and holding it.")
                    }
                    Section {
                        // Theme, game tiles and the sideways top row, tried on a preview before they're used.
                        NavigationLink { HomeDesignView() } label: {
                            LabeledContent {
                                Text(ThemeStore.shared.palette.label.localized)
                            } label: {
                                Label("Home design", systemImage: "paintpalette.fill")
                            }
                        }
                        .accessibilityIdentifier("settings.homeDesign")
                        // Only with icons to choose from: without them the picker is empty and would leave a blank row.
                        if UIApplication.shared.supportsAlternateIcons { ColourThemePicker(showsThemes: false) }
                    } header: {
                        Text("Appearance")
                    } footer: {
                        Text("Home design has the colour theme, the game tiles and the sideways Jump back in, with a preview of your home screen before you apply them. The icon can follow the theme or be chosen on its own.")
                    }
                    Section {
                        // Each opens a list with a live preview of the effects (EffectAndCoreSettings.swift).
                        NavigationLink {
                            ScreenEffectDefaultList(title: "Handhelds", key: ScreenEffect.handheldPreferenceKey, sample: .gba)
                        } label: {
                            LabeledContent("Handhelds") { Text(handheldEffect.title.localized) }
                        }
                        .accessibilityIdentifier("settings.screenEffect.handheld")
                        NavigationLink {
                            ScreenEffectDefaultList(title: "TV consoles", key: ScreenEffect.tvPreferenceKey, sample: .snes)
                        } label: {
                            LabeledContent("TV consoles") { Text(tvEffect.title.localized) }
                        }
                        .accessibilityIdentifier("settings.screenEffect.tv")
                    } header: {
                        Text("Screen effect")
                    } footer: {
                        Text("LCD grid shows the lines between a handheld screen's pixels; CRT adds a tube TV's scanlines, colour mask, glow and curve; Scanlines is a lighter CRT look. Handhelds are Game Boy, Game Boy Color, Game Boy Advance, DS and PSP; TV consoles are NES, Super NES, Genesis, Nintendo 64 and PlayStation. Each game can choose its own in its settings.")
                    }
                    Section {
                        DualScreenPicker(system: .nds)
                        DualScreenPicker(system: .n3ds)
                    }
                    Section {
                        Toggle("Show the time while playing", isOn: $showClockInGame)
                        Toggle("Show the frame rate while playing", isOn: $showFrameRate)
                    } footer: {
                        Text("A faint clock and a frames-per-second counter in the corner of the game screen. Most games run at 60 or 30 fps when at full speed.")
                    }
                    Section {
                        NavigationLink { MenuMusicSettingsView() } label: { Label("Menu music", systemImage: "music.note") }
                            .accessibilityIdentifier("settings.menuMusic")
                    } footer: {
                        Text("Built-in tracks or up to three songs of your own, for the menus.")
                    }
                }
                if category == .playing {
                    Section {
                        Picker("Performance profile", selection: $performanceProfile) {
                            ForEach(PerformanceProfile.allCases) { profile in
                                Text(profile.title.localized).tag(profile)
                            }
                        }
                        .accessibilityIdentifier("settings.performanceProfile")
                    } footer: {
                        Text(verbatim: performanceProfile.summary.localized + " "
                             + "Applies to GameCube, Wii, 3DS, Nintendo 64, PSP and PS2 games the next time you start one. Each game can choose its own in its settings.".localized)
                    }
                    Section {
                        Picker("Run-ahead", selection: $runAhead) {
                            ForEach(RunAhead.allCases) { Text($0.title.localized).tag($0) }
                        }
                        .accessibilityIdentifier("settings.runAhead")
                    } footer: {
                        Text("Makes buttons answer sooner by running the game a frame or two ahead out of sight. It takes more power; if a game slows down, run-ahead steps back on its own. For NES, Super NES, Genesis, Game Boy, PlayStation, DS and the other lighter consoles. Each game can choose its own in its settings.")
                    }
                    Section {
                        Picker("Sound latency", selection: $soundLatency) {
                            ForEach(SoundLatency.allCases) { level in
                                Text(level.title.localized).tag(level)
                            }
                        }
                        .accessibilityIdentifier("settings.soundLatency")
                    } footer: {
                        Text("How much sound is kept ready ahead of the speaker: Low is about 40 ms, Medium 60, High 90, Very high 130. Lower answers sooner; higher rides out slow moments without crackling. Automatic plays the sound as the game sends it, as before. Each game can choose its own in its settings. Not for Nintendo Switch, Wii U or the web PlayStation 2 player, which keep their own sound timing.")
                    }
                    Section {
                        Toggle("Game sound in Silent Mode", isOn: $soundInSilentMode)
                            .accessibilityIdentifier("settings.soundInSilentMode")
                    } footer: {
                        Text("Hear games with the Ring/Silent switch on silent. Menus stay quiet, and music from other apps keeps playing. Applies the next time you start a game.")
                    }
                    Section {
                        Picker("Game language", selection: $gameLanguage) {
                            Text(String(format: "Automatic (%@)".localized, GameLanguage.automatic().title)).tag("")
                            ForEach(GameLanguage.allCases) { Text(verbatim: $0.title).tag($0.rawValue) }
                        }
                        .accessibilityIdentifier("settings.gameLanguage")
                    } footer: {
                        Text("The language consoles tell games to use, where both offer it (DS, 3DS, GameCube, Wii, Wii U, Switch, PSP, Vita, Dreamcast). Automatic follows your iPhone's language. Each game can choose its own in its settings.")
                    }
                    Section {
                        LabeledContent("Player name") {
                            TextField("Player name", text: $switchPlayerName, prompt: Text(verbatim: SwitchPlayerName.fallback))
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                                .onChange(of: switchPlayerName) { _, value in
                                    let limited = SwitchPlayerName.limited(value)
                                    if limited != value { switchPlayerName = limited }
                                }
                                .accessibilityIdentifier("settings.switchPlayerName")
                        }
                    } footer: {
                        Text("The name Nintendo Switch games call you, up to 10 characters. A change applies the next time you start a game, and your saves stay.")
                    }
                    Section {
                        Picker("Resolution scale", selection: $switchScale) {
                            Text(String(format: "Set by profile (%@)".localized, SwitchGraphics.scaleTitle(performanceProfile.switchRenderScale))).tag("")
                            ForEach(SwitchGraphics.scales, id: \.self) { Text(verbatim: SwitchGraphics.scaleTitle($0)).tag($0) }
                        }
                        .accessibilityIdentifier("settings.switchScale")
                        Picker("Anisotropic filtering", selection: $switchAnisotropy) {
                            Text("Auto").tag("")
                            ForEach(SwitchGraphics.anisotropies, id: \.self) { Text(verbatim: SwitchGraphics.anisotropyTitle($0)).tag($0) }
                        }
                        .accessibilityIdentifier("settings.switchAnisotropy")
                        Picker("Console mode", selection: $switchDocked) {
                            Text("Handheld").tag(false)
                            Text("Docked").tag(true)
                        }
                        .accessibilityIdentifier("settings.switchDocked")
                    } header: {
                        Text("Nintendo Switch graphics")
                    } footer: {
                        Text(verbatim: [SwitchGraphics.scaleDetail(switchScale.isEmpty ? performanceProfile.switchRenderScale : switchScale)?.localized,
                                        SwitchGraphics.modeDetail(docked: switchDocked).localized,
                                        "Defaults for every Switch game; each game can choose its own in its settings. Changes apply the next time you start a game.".localized]
                            .compactMap { $0 }.joined(separator: " "))
                    }
                    if !CoreChoice.systems.isEmpty {
                        Section {
                            ForEach(CoreChoice.systems) { system in
                                CoreDefaultRow(system: system)
                            }
                        } header: {
                            Text("Emulator cores")
                        } footer: {
                            Text("Consoles with more than one engine. Games use the console's choice unless they choose their own in Game settings › Core. Save states made on one core don't load on another.")
                        }
                    }
                    PictureInPictureSettingsSection()
                    Section {
                        NavigationLink { RetroAchievementsView() } label: { Label("RetroAchievements", systemImage: "trophy") }
                        NavigationLink { OnlineSettingsView() } label: { Label("Online", systemImage: "globe") }
                            .accessibilityIdentifier("settings.online")
                    }
                    Section {
                        NavigationLink { KestrelLabsView() } label: { Label("Kestrel Labs", systemImage: "flask") }
                    } footer: {
                        Text("Experimental features you can turn on.")
                    }
                }
                if category == .library {
                    Section {
                        if let progress = library.artProgress {
                            HStack(spacing: 12) {
                                if progress.total > 0 {
                                    ProgressView(value: Double(progress.done), total: Double(progress.total))
                                    Text(String(format: "%lld of %lld".localized, progress.done, progress.total))
                                        .monospacedDigit().foregroundStyle(.secondary)
                                } else {
                                    ProgressView()
                                    Spacer()
                                }
                                Button("Stop", role: .destructive) { library.cancelArtBatch() }
                                    .buttonStyle(.borderless)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(progress.total > 0
                                ? String(format: "Looking for artwork, %lld of %lld".localized, progress.done, progress.total)
                                : "Looking for artwork".localized)
                        }
                        Button { library.startArtBatch(.missing) } label: { Text("Find missing artwork") }
                            .disabled(library.artProgress != nil)
                        Button { library.startArtBatch(.all) } label: { Text("Fetch all artwork again") }
                            .disabled(library.artProgress != nil)
                        if let report = library.artReport, library.artProgress == nil {
                            Text(report).font(.footnote).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Artwork")
                    } footer: {
                        Text("Each game keeps wide art for an upright phone, portrait art for landscape grids, and its console's box scan for when one system is selected. Fetching again keeps artwork you picked yourself; a game's Artwork menu can reset it to automatic.")
                    }
                    Section {
                        NavigationLink { ManualSettingsView() } label: { Label("Manuals", systemImage: "book.closed") }
                            .accessibilityIdentifier("settings.manuals")
                    } footer: {
                        Text("Game manuals from Files › Kestrel Lab › Manuals, matched to games by name like artwork, or found online. Open one from a game's page or its game menu.")
                    }
                    Section {
                        NavigationLink { AddingGamesGuide() } label: { Label("Adding games", systemImage: "questionmark.circle") }
                            .accessibilityIdentifier("settings.addingGames")
                    }
                }
                if category == .controls {
                    Section {
                        NavigationLink { SkinPickerView() } label: { Label("Controller skins", systemImage: "paintpalette") }
                        Toggle("Touch control haptics", isOn: $controlHaptics)
                        NavigationLink { MappingListView() } label: { Label("Controller mapping", systemImage: "gamecontroller") }
                        Picker("Picture with touch controls", selection: $touchPicture) {
                            ForEach(TouchPicture.allCases) { Text($0.title.localized).tag($0) }
                        }
                        .accessibilityIdentifier("settings.touchPicture")
                    } footer: {
                        Text(verbatim: touchPicture.summary.localized + " " + "How the game fills the screen while the on-screen controls show. Each game can choose its own in its settings; the DS, 3DS, Switch and Wii U keep their own layouts.".localized)
                    }
                    Section {
                        Toggle("Controller rumble", isOn: $controllerRumble)
                            .accessibilityIdentifier("settings.controllerRumble")
                        if controllerRumble {
                            LabeledContent("Strength") {
                                Slider(value: $rumbleStrength, in: 0.1...1)
                                    .frame(maxWidth: 220)
                                    .accessibilityIdentifier("settings.rumbleStrength")
                            }
                        }
                    } footer: {
                        Text("Shakes DualSense, Xbox and Switch Pro controllers when a game rumbles: Nintendo 64, PlayStation, GameCube, Wii, Dreamcast, Game Boy Advance and Switch games that use it. Without a controller, the iPhone taps gently instead. Each game can turn it off in its settings. Turning it on applies the next time you start a game.")
                    }
                    .onChange(of: controllerRumble) { ControllerRumble.shared.reloadSettings() }
                    .onChange(of: rumbleStrength) { ControllerRumble.shared.reloadSettings() }
                    Section {
                        NavigationLink { PhonePadSetupView() } label: { Label("Phone controllers", systemImage: "iphone.gen3.radiowaves.left.and.right") }
                            .accessibilityIdentifier("settings.phonePad")
                    } footer: {
                        Text("Use this phone as a controller for Kestrel Lab on another device, or let other phones join games here.")
                    }
                    Section("Controller") {
                        LabeledContent("Move", value: "D-pad or left stick")
                        LabeledContent("Open", value: "A")
                        LabeledContent("Game options", value: "Hold A")
                        LabeledContent("Back", value: "B")
                        LabeledContent("Favorite", value: "Y")
                        LabeledContent("Switch tab", value: "L1 / R1")
                        LabeledContent("Quick menu", value: "Menu")
                    }
                }
                if category == .data {
                    Section {
                        NavigationLink { CloudSyncView() } label: { Label("Cloud Sync", systemImage: "icloud") }
                        NavigationLink { SaveBackupView() } label: { Label("Backup", systemImage: "archivebox") }
                        NavigationLink { SaveImportView() } label: { Label("Import saves", systemImage: "square.and.arrow.down.on.square") }
                    } header: {
                        Text("Saves")
                    }
                    Section {
                        NavigationLink { SystemFilesView() } label: { Label("System files", systemImage: "key") }
                            .accessibilityIdentifier("settings.systemFiles")
                        NavigationLink { VitaSystemSettings() } label: { Label("PlayStation Vita", systemImage: "gamecontroller") }
                    } footer: {
                        Text("Keys, BIOS and firmware from your own consoles. Most games don't need them.")
                    }
                }
                if category == .about {
                    Section {
                        Button { showOnboarding = true } label: { Label("Welcome tour", systemImage: "hand.wave") }
                            .accessibilityIdentifier("settings.welcomeTour")
                        Button { showWhatsNew = true } label: { Label("What's New", systemImage: "sparkles") }
                            .accessibilityIdentifier("settings.whatsNew")
                    }
                    ContactDeveloperSection()
                    Section {
                        LabeledContent("Archives", value: "ZIP, 7z, RAR, tar, gzip, xz, bzip2")
                        LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                        NavigationLink { LicensesView() } label: {
                            Label("Open-source licenses", systemImage: "doc.text")
                        }
                        .accessibilityIdentifier("settings.licenses")
                    } header: {
                        Text("About")
                    } footer: {
                        Text("Kestrel Lab plays games you own. Add files from the Files app or open an archive with Kestrel Lab.")
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { SettingsCategoryChips(selection: $category) }
            .animation(.smooth(duration: 0.25), value: category)
            .labelStyle(.tealIcon)
            .fullScreenCover(isPresented: $showOnboarding) { Group {
                OnboardingView { addGames in
                    guard addGames else { return }
                    // Add games opens from the library, so Settings closes first.
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { app.showAddGames = true }
                }
            }.texelEnvironment() }
            .sheet(isPresented: $showWhatsNew) { Group { WhatsNewSheet() }.texelEnvironment() }
            .softScrollEdges()
            .accessibilityIdentifier("settings.form")
            .navigationTitle("Settings")
            .tint(Theme.v)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// Sets up one-tap launching for a pinned iOS game. iOS will not let Texel open another app by itself,
/// but it will run a shortcut by name, and a shortcut can open any app.
struct DirectLaunchSheet: View {
    let app: StoreApp
    @Environment(LauncherStore.self) private var launcher
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var name = ""
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        AppIconView(app: app, size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).font(.headline)
                            Text("Open it from Kestrel Lab in one tap").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Label("In Shortcuts, tap + to make a new shortcut.", systemImage: "1.circle.fill")
                    Label("Add the action Open App and choose \(app.name).", systemImage: "2.circle.fill")
                    Label("Rename the shortcut to the exact name below.", systemImage: "3.circle.fill")
                    Button("Open Shortcuts") {
                        if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
                    }
                } header: {
                    Text("One-time setup")
                }
                Section {
                    TextField("Shortcut name", text: $name)
                        .autocorrectionDisabled()
                    Button(copied ? "Copied" : "Copy name") {
                        UIPasteboard.general.string = name
                        copied = true
                    }
                    Button("Test") {
                        if let url = StoreOpener.shortcutURL(named: name) { openURL(url) }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text("Shortcut name")
                } footer: {
                    Text("Test runs the shortcut. If Shortcuts says it can't find it, the names don't match.")
                }
                if app.shortcutName != nil {
                    Section {
                        Button("Remove direct launch", role: .destructive) {
                            launcher.setShortcut(nil, for: app)
                            dismiss()
                        }
                    }
                }
            }
            .labelStyle(.tealIcon)
            .navigationTitle("Direct launch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        launcher.setShortcut(name, for: app)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { name = app.shortcutName ?? String(format: "Open %@".localized, app.name) }
        }
    }
}

/// The home screen icon: the original kestrel (Classic), the kestrel recoloured for each colour theme, or Daybreak
/// (the kestrel on a light ground).
enum AppIconChoice: String, CaseIterable, Identifiable {
    case classic, neon, dusk, crimson, sakura, emerald, arctic, onyx, daybreak

    static let matchKey = "appearance.iconMatchesTheme"
    var id: String { rawValue }

    var label: String { self == .classic ? "Classic" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    /// The alternate icon's name; nil is the main icon.
    var iconName: String? { self == .classic ? nil : "KestrelLab" + label }
    var preview: String { "IconPreview" + label }

    init(theme: ThemePalette) { self = AppIconChoice(rawValue: theme.rawValue) ?? .classic }

    static var current: AppIconChoice {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.iconName == name } ?? .classic
    }

    @MainActor func apply() {
        guard UIApplication.shared.supportsAlternateIcons, iconName != UIApplication.shared.alternateIconName else { return }
        UIApplication.shared.setAlternateIconName(iconName) { _ in }
    }
}

/// Settings › Colour theme: the app's colours, as a row of swatch tiles. Applies at once. Under it, the app icon:
/// Classic or a theme's kestrel, and whether the icon follows the colour theme.
struct ColourThemePicker: View {
    /// Off where the themes are picked elsewhere (Home design): only the app icon shows.
    var showsThemes = true
    private var store: ThemeStore { ThemeStore.shared }
    @AppStorage(AppIconChoice.matchKey) private var iconMatchesTheme = true
    @State private var icon = AppIconChoice.current

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsThemes {
            Text("Colour theme")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                    ForEach(ThemePalette.allCases) { palette in
                        let selected = store.palette == palette
                        Button {
                            withAnimation(.easeInOut(duration: 0.3)) { store.palette = palette }
                            if iconMatchesTheme { setIcon(AppIconChoice(theme: palette)) }
                        } label: {
                            VStack(spacing: 6) {
                                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                                LinearGradient(colors: palette.swatches, startPoint: .topLeading, endPoint: .bottomTrailing)
                                    .frame(height: 44)
                                    .clipShape(shape)
                                    .overlay { shape.strokeBorder(selected ? Color.white : .white.opacity(0.15), lineWidth: selected ? 2.5 : 1) }
                                    .overlay(alignment: .bottomTrailing) {
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundStyle(.white, .black.opacity(0.5))
                                                .padding(4)
                                        }
                                    }
                                    .shadow(color: palette.swatches[1].opacity(selected ? 0.6 : 0), radius: 8, y: 2)
                                Text(palette.label.localized)
                                    .font(.caption.weight(selected ? .bold : .medium))
                                    .foregroundStyle(selected ? .primary : .secondary)
                            }
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(palette.label.localized)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
            }
            .padding(.vertical, 4)
            .sensoryFeedback(.selection, trigger: store.palette)
            }

            if UIApplication.shared.supportsAlternateIcons {
                if showsThemes { Divider().padding(.vertical, 2) }
                Text("App icon")
                // Four to a row, every icon in view at once.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 14) {
                    ForEach(AppIconChoice.allCases) { iconTile($0) }
                }
                .padding(.vertical, 4)
                Toggle("Icon follows the colour theme", isOn: $iconMatchesTheme)
                    .onChange(of: iconMatchesTheme) { _, on in if on { setIcon(AppIconChoice(theme: store.palette)) } }
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("settings.colourTheme")
    }

    private func setIcon(_ choice: AppIconChoice) {
        withAnimation(.snappy(duration: 0.25)) { icon = choice }
        choice.apply()
    }

    private func iconTile(_ choice: AppIconChoice) -> some View {
        let selected = icon == choice
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return Button {
            // Picking an icon by hand stops it following the theme.
            iconMatchesTheme = false
            setIcon(choice)
        } label: {
            VStack(spacing: 6) {
                Image(choice.preview)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
                    .padding(selected ? 4 : 0)
                    // The chosen icon sits inside a ring in the current theme's gradient, with a check on its corner.
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.brand, lineWidth: 2.5)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white, Theme.u)
                                .offset(x: 5, y: 5)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                Text(choice.label.localized)
                    .font(.caption2.weight(selected ? .bold : .medium))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(String(format: "%@ icon".localized, choice.label.localized))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}


/// Settings' groups, the same six as Settings on the PC.
enum SettingsCategory: String, CaseIterable, Identifiable {
    case display, playing, library, controls, data, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .display: "Display"
        case .playing: "Playing"
        case .library: "Library"
        case .controls: "Controls"
        case .data: "Data"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .display: "paintbrush"
        case .playing: "play.circle"
        case .library: "books.vertical"
        case .controls: "gamecontroller"
        case .data: "externaldrive"
        case .about: "info.circle"
        }
    }
}

/// The row of category chips pinned above Settings, styled like the console row on Home.
private struct SettingsCategoryChips: View {
    @Binding var selection: SettingsCategory

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(SettingsCategory.allCases) { item in
                        chip(item).id(item)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
            }
            .scrollIndicators(.hidden)
            .fadesBeforeSideCamera()
            .padding(.vertical, -10)
            .onChange(of: selection) { _, item in withAnimation(.smooth) { proxy.scrollTo(item, anchor: .center) } }
        }
        .background(Color(.systemGroupedBackground))
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(_ item: SettingsCategory) -> some View {
        let on = item == selection
        let shape = Capsule()
        return Button { selection = item } label: {
            HStack(spacing: 6) {
                Image(systemName: item.symbol).font(.system(size: 13, weight: .semibold))
                Text(item.title.localized).font(.system(size: 14, weight: .bold, design: .rounded))
            }
            .foregroundStyle(on ? .white : .primary)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background {
                if on {
                    shape.fill(Theme.brand)
                        .overlay { shape.fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center)) }
                } else {
                    shape.fill(.primary.opacity(0.07))
                }
            }
            .overlay { shape.strokeBorder(.white.opacity(on ? 0.4 : 0.12), lineWidth: 1) }
            .shadow(color: Theme.u.opacity(on ? 0.5 : 0), radius: 8, y: 2)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(item.title.localized)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("settings.category." + item.rawValue)
    }
}
