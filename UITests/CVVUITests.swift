import XCTest

/// End-to-end checks on the simulator with a throw-away library (`-uitest`).
final class CVVUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func launch(_ lang: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-lang", lang]
        app.launch()
        return app
    }

    func testEnglishAddManualMovieThenFindItInLibrary() {
        let app = launch("en")
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 10))
        for tab in ["My Library", "Discover", "Journal", "Statistics", "Intelligence"] { XCTAssertTrue(app.buttons[tab].exists, "tab \(tab) missing") }

        app.buttons["Quick Add"].tap()
        app.buttons["Add manually (offline)"].tap()
        let title = app.textFields["Title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap(); title.typeText("UITest Movie")
        app.navigationBars.buttons["Add"].tap()
        app.buttons["Done"].firstMatch.tap()

        app.buttons["My Library"].tap()
        XCTAssertTrue(app.staticTexts["UITest Movie"].waitForExistence(timeout: 5))
        app.staticTexts["UITest Movie"].tap()
        XCTAssertTrue(app.buttons["Watched today"].waitForExistence(timeout: 5))
        app.buttons["Watched today"].tap()

        app.buttons["Journal"].tap()
        XCTAssertTrue(app.staticTexts["UITest Movie"].waitForExistence(timeout: 5), "the viewing appears in the journal")
    }

    func testArabicIsRightToLeft() {
        let app = launch("ar")
        let home = app.buttons["الرئيسية"]
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        let library = app.buttons["مكتبتي"]
        XCTAssertTrue(library.exists)
        // In RTL the first tab (Home) sits to the right of the second.
        XCTAssertGreaterThan(home.frame.minX, library.frame.minX)
    }

    func testSearchShowsUnderstoodFilters() {
        let app = launch("en")
        XCTAssertTrue(app.buttons["Search"].waitForExistence(timeout: 10))
        app.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("dark psychological movies before 2015")
        XCTAssertTrue(app.staticTexts["Understood as (tap to remove)"].waitForExistence(timeout: 5))
    }
}
