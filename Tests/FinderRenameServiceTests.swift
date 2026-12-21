import XCTest

final class FinderRenameServiceTests: XCTestCase {

    func testDecodesNullTerminatedAbsolutePath() throws {
        let url = try FinderRenameService.targetURL(from: "/tmp/含\n换行.md\0")

        XCTAssertEqual(url.path, "/tmp/含\n换行.md")
    }

    func testRejectsOutputWithoutNullTerminator() {
        XCTAssertThrowsError(try FinderRenameService.targetURL(from: "/tmp/file"))
    }

    func testRejectsMixedOrRelativeOutput() {
        XCTAssertThrowsError(try FinderRenameService.targetURL(from: "relative\0"))
        XCTAssertThrowsError(try FinderRenameService.targetURL(from: "/tmp/file\0extra"))
        XCTAssertThrowsError(try FinderRenameService.targetURL(from: "/tmp/file\0\0"))
    }
}
