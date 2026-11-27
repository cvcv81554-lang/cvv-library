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

    func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement { app.tabBars.buttons[name] }

    func addManual(_ app: XCUIApplication, _ title: String) {
        app.navigationBars.buttons["Add"].firstMatch.tap()
        app.buttons["Add manually (offline)"].tap()
        let field = app.textFields["Title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText(title)
        app.navigationBars["Manual item"].buttons["Add"].tap()
        app.buttons["Done"].firstMatch.tap()
    }

    func testNavigationAddRateLogAndSeeActivity() {
        let app = launch("en")
        for t in ["Home", "Library", "Search", "Activity", "Profile"] { XCTAssertTrue(tab(app, t).waitForExistence(timeout: 10), "tab \(t) missing") }
        XCTAssertFalse(app.tabBars.buttons["Discover"].exists, "Discover was removed")

        addManual(app, "UITest Movie")
        tab(app, "Library").tap()
        XCTAssertTrue(app.staticTexts["UITest Movie"].firstMatch.waitForExistence(timeout: 5))
        app.staticTexts["UITest Movie"].firstMatch.tap()

        // Rate with one tap on the stars (adjustable element), then check the label.
        let stars = app.otherElements["Your rating"]
        XCTAssertTrue(stars.waitForExistence(timeout: 5))
        stars.swipeRight()
        stars.tap()
        XCTAssertNotEqual(stars.value as? String, "Not rated")

        // Favorite is separate from the rating.
        app.buttons["Add to favorites"].tap()
        XCTAssertTrue(app.buttons["Remove favorite"].waitForExistence(timeout: 3))

        app.buttons["Log a viewing"].tap()
        app.navigationBars.buttons["Save"].tap()

        tab(app, "Activity").tap()
        XCTAssertTrue(app.staticTexts["UITest Movie"].firstMatch.waitForExistence(timeout: 5), "the viewing appears in the diary")

        tab(app, "Profile").tap()
        XCTAssertTrue(app.staticTexts["Favorite films"].waitForExistence(timeout: 5))
    }

    func testArabicIsRightToLeft() {
        let app = launch("ar")
        let home = tab(app, "الرئيسية")
        XCTAssertTrue(home.waitForExistence(timeout: 10))
        let library = tab(app, "المكتبة")
        XCTAssertTrue(library.exists)
        XCTAssertGreaterThan(home.frame.minX, library.frame.minX, "first tab sits on the right in RTL")
    }

    func testSearchShowsUnderstoodFilters() {
        let app = launch("en")
        XCTAssertTrue(tab(app, "Search").waitForExistence(timeout: 10))
        tab(app, "Search").tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("dark psychological movies before 2015")
        XCTAssertTrue(app.staticTexts["Understood as (tap to remove)"].waitForExistence(timeout: 5))
    }
}
