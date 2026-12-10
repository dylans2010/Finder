import XCTest

/// Launch smoke test. Requires an interactive session with Accessibility access,
/// so it is not part of the CI unit-test run.
final class WinFinderUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchShowsBrowserWindow() throws {
        let app = XCUIApplication()
        app.launch()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertTrue(window.tables["Files"].exists)
        XCTAssertTrue(window.toolbars.buttons["Back"].exists)
        XCTAssertTrue(window.toolbars.buttons["New Folder"].exists)
    }
}
