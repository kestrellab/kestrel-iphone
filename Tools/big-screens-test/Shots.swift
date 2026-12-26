import XCTest

/// Opens the app's screens and some games (made-up ones, ScreenshotMode) held upright and sideways, and saves pictures.
final class Shots: XCTestCase {
    let environment = ProcessInfo.processInfo.environment
    var out: URL { URL(fileURLWithPath: environment["SHOTS_OUT"]!) }
    let app = XCUIApplication(bundleIdentifier: "com.samgoldsteinm.kestrellab")

    func shoot(_ name: String) {
        // The Duo is posed and turned in Device Hub before the test: SHOTS_WAY names how it is held.
        let ways: [(String, UIDeviceOrientation?)] = environment["SHOTS_WAY"].map { [($0, nil)] }
            ?? [("upright", .portrait), ("sideways", .landscapeLeft)]
        for (way, orientation) in ways {
            if let orientation { XCUIDevice.shared.orientation = orientation }
            Thread.sleep(forTimeInterval: 2.5)
            let window = app.windows.firstMatch.frame
            let running = app.state == .runningForeground
            print("SHOT \(name) \(way) window \(Int(window.width))x\(Int(window.height)) running=\(running)")
            let picture = out.appendingPathComponent("\(name)-\(way).png")
            if environment["SHOTS_INNER"] != nil {
                // XCTest only sees the Duo's outer screen, black while it is open: the script takes the inner one's picture.
                let wanted = picture.appendingPathExtension("wanted")
                try? Data().write(to: wanted)
                for _ in 0..<60 where FileManager.default.fileExists(atPath: wanted.path) { Thread.sleep(forTimeInterval: 0.5) }
                if FileManager.default.fileExists(atPath: wanted.path) { XCTFail("no picture of \(name)"); try? FileManager.default.removeItem(at: wanted) }
            } else {
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: picture)
            }
            if !running { XCTFail("\(name) isn't running") }
        }
    }

    func start(_ arguments: [String]) {
        app.terminate()
        app.launchArguments = ["-screenshotMode", "-screenshotArt", environment["SHOTS_ART"]!, "-hideTips", "-skipOnboarding", "-skipWhatsNew"] + arguments
        app.launch()
        Thread.sleep(forTimeInterval: 4)
    }

    func testShots() throws {
        continueAfterFailure = true
        for (name, arguments) in [("library", []), ("library-grid", ["-forceGrid"]), ("settings", ["-showSettings"]), ("add-games", ["-showAddGames"])] {
            start(arguments); shoot("0-" + name)
        }
        start(["-openGame", "Test snes"]); shoot("0-game-page")
        for system in environment["SHOTS_SYSTEMS"]!.split(separator: " ") {
            start(["-forceTouchPad", "-openGame", "Test \(system)", "-autoPlay"])
            Thread.sleep(forTimeInterval: 3)
            shoot("1-\(system)")
            let keyboard = app.descendants(matching: .any)["computer.keyboard.toggle"].firstMatch
            if system == "appleII", keyboard.exists { keyboard.tap(); shoot("1-\(system)-keyboard") }
        }
        start(["-forceTouchPad", "-openGame", "Test snes", "-autoPlay", "-openPauseMenu"])
        Thread.sleep(forTimeInterval: 4)
        shoot("2-pause-menu")
        if environment["SHOTS_WAY"] == nil { XCUIDevice.shared.orientation = .portrait }
    }
}
