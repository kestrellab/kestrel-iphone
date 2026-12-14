import SwiftUI
import UIKit

// Old iPhone apps and games (iPhone OS 2 to 4) on touchHLE as iDared 32bit v1.6.0 ships it (MPL-2.0), built into the app
// as a static library (Cores/TouchHLE.xcframework, Tools/build_touchhle_ios.sh). It isn't a libretro core: it runs the
// game with SDL in a window of its own over the app, on the main thread, and returns when the game ends (patch
// touchhle-0004). Its CPU is an interpreter, so no JIT is needed. The player's own unencrypted .ipa files only.

@_silgen_name("kestrel_touchhle_run")
private func kestrel_touchhle_run(_ argc: Int32, _ argv: UnsafePointer<UnsafePointer<CChar>?>?) -> Int32
@_silgen_name("SDL_SetMainReady")
private func SDL_SetMainReady()
@_silgen_name("SDL_Quit")
private func SDL_Quit()

enum TouchHLE {
    /// The player's touchHLE data: Saves/<bundle id>/ for each game (its Documents and preferences), Options.txt and
    /// Log.txt. Kept with the app's other data, so sync can carry each game's Saves folder.
    static var dataFolder: URL {
        URL.applicationSupportDirectory.appendingPathComponent("TouchHLE", isDirectory: true)
    }

    /// One game's save folder, by the bundle ID inside its .ipa.
    static func saveFolder(bundleID: String) -> URL {
        dataFolder.appendingPathComponent("Saves", isDirectory: true).appendingPathComponent(bundleID, isDirectory: true)
    }

    /// Fonts and default options, shipped in the app (Cores/touchhle_assets).
    static var resources: URL? { Bundle.main.url(forResource: "touchhle_assets", withExtension: nil) }

    private static var running = false

    /// touchHLE's log of the last game, for a problem report.
    static var logFile: URL { dataFolder.appendingPathComponent("Log.txt") }

    /// Runs the game until it ends. Main thread; blocks it while the game runs (SDL turns the run loop itself). Nil when
    /// it ended normally, else what went wrong: touchHLE's own message when the game crashed.
    @MainActor
    static func run(_ file: URL) -> String? {
        guard !running else { return "A game is already running.".localized }
        running = true
        defer { running = false }
        try? FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        let errorFile = dataFolder.appendingPathComponent("LastError.txt")
        try? FileManager.default.removeItem(at: errorFile)
        setenv("KESTREL_TOUCHHLE_DATA", dataFolder.path, 1)
        if let resources { setenv("KESTREL_TOUCHHLE_RESOURCES", resources.path, 1) }
        let keyWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }
        // Games' movies play in AVKit over the game (TouchHLEMoviePlayer.swift).
        kestrelRegisterMoviePlayer()
        SDL_SetMainReady()
        let arguments = ["", file.path]
        let pointers = arguments.map { UnsafePointer(strdup($0)) }
        defer { pointers.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
        let result = pointers.withUnsafeBufferPointer { kestrel_touchhle_run(Int32($0.count), $0.baseAddress) }
        SDL_Quit()
        // SDL's window took over the screen; the app's own comes back.
        keyWindow?.makeKeyAndVisible()
        switch result {
        case 0: return nil
        case 2: return (try? String(contentsOf: errorFile, encoding: .utf8)) ?? "The game stopped.".localized
        default: return "This game didn't start. It needs to be an unencrypted IPA of an iPhone OS 2 to 4 app.".localized
        }
    }
}

/// The full-screen player for old iPhone games: touchHLE draws over it while the game runs, and the page closes when
/// the game ends (Home on the game's screen, or leaving the app).
struct TouchHLEPlayerView: View {
    let game: Game
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?
    @State private var started = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let problem {
                VStack(spacing: 16) {
                    Text(problem).foregroundStyle(.white).multilineTextAlignment(.center)
                    if FileManager.default.fileExists(atPath: TouchHLE.logFile.path) {
                        ShareLink("Share the emulator's log", item: TouchHLE.logFile).foregroundStyle(.white)
                    }
                    Button("Close") { dismiss() }.buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
        .statusBarHidden()
        .task {
            guard !started else { return }
            started = true
            // Let this page's slide-in finish first: UIKit ignores touches until it has.
            try? await Task.sleep(for: .milliseconds(900))
            let file = library.fileURL(for: game)
            // The game runs from a run-loop block, not from this task: a task on the main actor is a main-queue job, and
            // while one runs the main queue is never drained again, so UIKit's own queued work (the end of the
            // presentation, which turns touches back on) never ran and the game got no touches.
            let failed: String? = await withCheckedContinuation { done in
                CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue) {
                    MainActor.assumeIsolated { done.resume(returning: TouchHLE.run(file)) }
                }
                CFRunLoopWakeUp(CFRunLoopGetMain())
            }
            if let failed { problem = failed } else { dismiss() }
        }
    }
}
