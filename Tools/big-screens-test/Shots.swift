import XCTest

/// Opens the app's screens and some games (made-up ones, ScreenshotMode) held upright and sideways, and saves pictures.
final class Shots: XCTestCase {
    let environment = ProcessInfo.processInfo.environment
    var out: URL { URL(fileURLWithPath: environment["SHOTS_OUT"]!) }
    let app = XCUIApplication(bundleIdentifier: "com.samgoldsteinm.kestrellab")

    func shoot(_ name: String) {
        for (way, orientation) in [("upright", UIDeviceOrientation.portrait), ("sideways", .landscapeLeft)] {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 2.5)
            let window = app.windows.firstMatch.frame
            let running = app.state == .runningForeground
            print("SHOT \(name) \(way) window \(Int(window.width))x\(Int(window.height)) running=\(running)")
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(name)-\(way).png"))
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
        }
        start(["-forceTouchPad", "-openGame", "Test snes", "-autoPlay", "-openPauseMenu"])
        Thread.sleep(forTimeInterval: 4)
        shoot("2-pause-menu")
        XCUIDevice.shared.orientation = .portrait
    }
}
