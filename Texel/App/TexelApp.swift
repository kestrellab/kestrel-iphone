import SwiftUI
import UIKit

@main
struct TexelApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var cloudSync = CloudSync()
    @State private var app = AppModel()
    @State private var library = LibraryStore()
    @State private var launcher = LauncherStore()
    @State private var pad = ControllerManager()
    @State private var controls = SystemControls()
    @State private var status = DeviceStatus()
    @State private var audio = MenuAudio()
    @State private var music = MusicLink()
    @State private var skins = SkinStore()
    @State private var mappings = MappingStore()
    @State private var touchLayouts = TouchLayoutStore()
    #if TEXEL_TEST_PRESET
    @UIApplicationDelegateAdaptor(TestPresetDelegate.self) private var testPresetDelegate
    #endif

    init() {
        // Sheets and pushed screens sometimes lose SwiftUI's .tint and fall back to the window's colour (system blue),
        // so the window itself carries the app's teal: set by the appearance proxy for new windows, and kept on every
        // window and presented screen by WindowTint through trait changes, screenshots and returns from the background.
        UIWindow.appearance().tintColor = UIColor(Theme.v)
        WindowTint.start()
        #if TEXEL_TEST_PRESET
        TestPreset.apply()
        #endif
        TexelTips.configure()
        RetroAchievements.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // The chosen colour theme, so a change in Settings recolours tints everywhere at once.
                .tint(Theme.v)
                .environment(cloudSync)
                .environment(app)
                .environment(library)
                .environment(launcher)
                .environment(pad)
                .environment(controls)
                .environment(status)
                .environment(audio)
                .environment(music)
                .environment(skins)
                .environment(mappings)
                .environment(touchLayouts)
                .task {
                    WatchTransfer.shared.library = library
                    if !ScreenshotMode.isOn { cloudSync.attach(library) }
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    cloudSync.foreground(phase == .active)
                    music.spotify.setForeground(phase == .active)
                    if phase == .active && !ScreenshotMode.isOn {
                        ImportFolder.prepare()
                        BIOSFolder.changed()
                        ManualLibrary.shared.refresh()
                        DispatchQueue.global(qos: .utility).async { TexturePacks.linkFolders() }
                        refreshGamesFolder()
                        if !cloudSync.isPlaying && !app.showAddGames { app.importGames(ImportFolder.takeWaiting()) }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .texelLibraryContentsChanged)) { _ in
                    cloudSync.libraryChanged()
                    refreshGamesFolder()
                }
                .preferredColorScheme(.dark)
                .keepsAppTint()
        }
    }

    /// Rebuilds Files › Kestrel Lab › Games; games copied into it open in Add games.
    @MainActor
    private func refreshGamesFolder() {
        guard !ScreenshotMode.isOn else { return }
        GamesFolder.changed(library) { _ in
            if !cloudSync.isPlaying && !app.showAddGames { app.importGames(ImportFolder.takeWaiting()) }
        }
    }
}
