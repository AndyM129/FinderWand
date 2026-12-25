import XCTest

final class FinderMenuRoutingTests: XCTestCase {
    func testBothExtensionsAvailable() {
        let both: Set<FinderMenuChannel> = [.distribution, .development]
        assertRoutes(running: both, available: both, distribution: .hidden, development: .build)
        assertRoutes(running: [.development], available: both, distribution: .hidden, development: .build)
        assertRoutes(running: [.distribution], available: both, distribution: .build, development: .hidden)
        assertRoutes(running: [], available: both, distribution: .launch, development: .hidden)
    }

    func testOnlyOneExtensionAvailable() {
        assertRoutes(running: [.development], available: [.distribution], distribution: .launch, development: .hidden)
        assertRoutes(running: [.distribution, .development], available: [.distribution], distribution: .build, development: .hidden)
        assertRoutes(running: [.distribution], available: [.development], distribution: .hidden, development: .launch)
        assertRoutes(running: [.distribution, .development], available: [.development], distribution: .hidden, development: .build)
        assertRoutes(running: [], available: [], distribution: .hidden, development: .hidden)
    }

    private func assertRoutes(running: Set<FinderMenuChannel>, available: Set<FinderMenuChannel>,
                              distribution: FinderMenuRouting, development: FinderMenuRouting,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(FinderMenuRouting.resolve(channel: .distribution, runningHosts: running, availableExtensions: available),
                       distribution, file: file, line: line)
        XCTAssertEqual(FinderMenuRouting.resolve(channel: .development, runningHosts: running, availableExtensions: available),
                       development, file: file, line: line)
    }
}
