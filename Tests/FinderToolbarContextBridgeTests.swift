import XCTest

final class FinderToolbarContextBridgeTests: XCTestCase {

    func testDecodePreservesNewlinesQuotesUnicodeAndEdgeSpaces() throws {
        let json = #"{"currentDir":"/Users/a/ 目录 ","selected":["/Users/a/ line\nbreak.txt","/Users/a/尾部空格 ","/Users/a/quote\".txt"]}"#

        let sample = try XCTUnwrap(FinderToolbarContextBridge.decode(json + "\n"))

        XCTAssertEqual(sample.currentDir, "/Users/a/ 目录 " )
        XCTAssertEqual(sample.selected, [
            "/Users/a/ line\nbreak.txt",
            "/Users/a/尾部空格 ",
            "/Users/a/quote\".txt"
        ])
    }

    func testDecodeRejectsMalformedOrIncompletePayload() {
        XCTAssertNil(FinderToolbarContextBridge.decode("not-json"))
        XCTAssertNil(FinderToolbarContextBridge.decode(#"{"selected":[]}"#))
        XCTAssertNil(FinderToolbarContextBridge.decode(#"{"currentDir":"","selected":[]}"#))
    }
}
