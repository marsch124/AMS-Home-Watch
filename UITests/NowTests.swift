import XCTest

final class NowTests: XCTestCase {
    /// The main path with invented values: the answer, the eight rows, the diary, the limits sheet with Cancel and Save.
    func testNow() {
        let app = XCUIApplication()
        app.launchArguments = ["-sample:soon"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["verdict"].waitForExistence(timeout: 10))
        for part in ["mac", "internet", "backup", "disk", "sam", "photos", "update", "heat"] {
            XCTAssertTrue(app.descendants(matching: .any)["row-" + part].exists, part)
        }
        app.tabBars.buttons["Diary"].tap()
        XCTAssertTrue(app.staticTexts["Sam: fine again."].waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        app.descendants(matching: .any)["change-limits"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pick-silence"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["cancel"].exists)
        app.buttons["done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["open-How it works"].waitForExistence(timeout: 5))
    }

    /// `amshomewatch://` leads to Now; an open page in Settings stays.
    @MainActor
    func testItsOwnAddress() {
        let app = XCUIApplication()
        app.launchArguments = ["-sample:soon", "-tab:settings"]
        app.launch()
        let limits = app.descendants(matching: .any)["change-limits"]
        XCTAssertTrue(limits.waitForExistence(timeout: 10))
        limits.tap()
        XCTAssertTrue(app.buttons["cancel"].waitForExistence(timeout: 5))
        openAddress("amshomewatch://")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.buttons["cancel"].waitForExistence(timeout: 5))
        app.buttons["cancel"].tap()
        openAddress("amshomewatch://")
        XCTAssertTrue(app.descendants(matching: .any)["verdict"].waitForExistence(timeout: 10))
    }

    /// Opened from outside; iOS may first ask whether to open the app.
    @MainActor
    private func openAddress(_ s: String) {
        XCUIDevice.shared.system.open(URL(string: s)!)
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if ask.waitForExistence(timeout: 4) { ask.tap() }
        sleep(2)   // the address has been answered before anything is looked at
    }
}
