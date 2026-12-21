import XCTest

final class SettingsNavigationTests: XCTestCase {

    func testNavigationDropsForwardHistoryAfterNewDestination() {
        var history = SettingsNavigationHistory()
        history.navigate(to: .plugins)
        history.navigate(to: .advanced)
        XCTAssertEqual(history.goBack(), .plugins)

        history.navigate(to: .help)

        XCTAssertEqual(history.current, .help)
        XCTAssertTrue(history.canGoBack)
        XCTAssertFalse(history.canGoForward)
    }

    func testNavigationDoesNotDuplicateCurrentPage() {
        var history = SettingsNavigationHistory()
        history.navigate(to: .general)

        XCTAssertEqual(history.entries, [.general])
        XCTAssertFalse(history.canGoBack)
    }
}
