import XCTest

final class Taps: XCTestCase {
    func testTaps() {
        let app = XCUIApplication()
        app.launch()
        func key(_ name: String) -> XCUICoordinate {
            let key = app.buttons[name].firstMatch
            XCTAssertTrue(key.waitForExistence(timeout: 20), name)
            return key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        }
        let (g, j, space) = (key("G"), key("J"), key("Space"))
        sleep(2)
        for _ in 0..<3 { g.tap(); usleep(500_000) }
        j.press(forDuration: 0.8)
        usleep(500_000)
        space.tap()
        let word = ["H", "E", "L", "L", "O"].map(key)
        for letter in word { letter.tap() }
        sleep(1)
    }
}
