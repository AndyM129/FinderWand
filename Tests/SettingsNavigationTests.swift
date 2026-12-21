import XCTest

final class SettingsNavigationTests: XCTestCase {

    func testNavigationDropsForwardHistoryAfterNewDestination() {
        var history = SettingsNavigationHistory()
        history.navigate(to: .page(.plugins))
        history.navigate(to: .page(.advanced))
        XCTAssertEqual(history.goBack(), .page(.plugins))

        history.navigate(to: .page(.help))

        XCTAssertEqual(history.current, .page(.help))
        XCTAssertTrue(history.canGoBack)
        XCTAssertFalse(history.canGoForward)
    }

    func testNavigationDoesNotDuplicateCurrentPage() {
        var history = SettingsNavigationHistory()
        history.navigate(to: .page(.general))

        XCTAssertEqual(history.entries, [.page(.general)])
        XCTAssertFalse(history.canGoBack)
    }

    func testPluginDetailBelongsToPluginsPage() {
        XCTAssertEqual(SettingsRoute.pluginDetail("NewFile").rootPage, .plugins)
    }
}
