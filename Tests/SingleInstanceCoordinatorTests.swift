import XCTest

final class SingleInstanceCoordinatorTests: XCTestCase {

    func testNewestLaunchDateWins() {
        let older = SingleInstanceCoordinator.Candidate(
            processIdentifier: 100,
            launchDate: Date(timeIntervalSince1970: 1)
        )
        let newer = SingleInstanceCoordinator.Candidate(
            processIdentifier: 50,
            launchDate: Date(timeIntervalSince1970: 2)
        )

        XCTAssertEqual(
            SingleInstanceCoordinator.winningProcessIdentifier(in: [older, newer]),
            newer.processIdentifier
        )
    }

    func testProcessIdentifierBreaksEqualLaunchDateTie() {
        let launchDate = Date(timeIntervalSince1970: 1)
        let lowerPID = SingleInstanceCoordinator.Candidate(
            processIdentifier: 100,
            launchDate: launchDate
        )
        let higherPID = SingleInstanceCoordinator.Candidate(
            processIdentifier: 101,
            launchDate: launchDate
        )

        XCTAssertEqual(
            SingleInstanceCoordinator.winningProcessIdentifier(in: [higherPID, lowerPID]),
            higherPID.processIdentifier
        )
    }

    func testMissingLaunchDateWinsDuringEarlyLaunch() {
        let launching = SingleInstanceCoordinator.Candidate(
            processIdentifier: 999,
            launchDate: nil
        )
        let known = SingleInstanceCoordinator.Candidate(
            processIdentifier: 1,
            launchDate: Date(timeIntervalSince1970: 1)
        )

        XCTAssertEqual(
            SingleInstanceCoordinator.winningProcessIdentifier(in: [launching, known]),
            launching.processIdentifier
        )
    }

    func testProcessIdentifierBreaksMissingLaunchDateTie() {
        let lowerPID = SingleInstanceCoordinator.Candidate(
            processIdentifier: 100,
            launchDate: nil
        )
        let higherPID = SingleInstanceCoordinator.Candidate(
            processIdentifier: 101,
            launchDate: nil
        )

        XCTAssertEqual(
            SingleInstanceCoordinator.winningProcessIdentifier(in: [higherPID, lowerPID]),
            higherPID.processIdentifier
        )
    }
}
