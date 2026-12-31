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
}
