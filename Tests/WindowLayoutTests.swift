import XCTest

final class WindowLayoutTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1200, height: 1000)

    func testDimensionsSupportPointsPercentAndFraction() throws {
        let layout = try XCTUnwrap(WindowLayout(parameters: [
            "split": "bottom", "splitSize": "1/3"
        ]))
        let placement = try XCTUnwrap(layout.resolve(in: screen))
        XCTAssertEqual(placement.opened?.minY, 666)
        XCTAssertEqual(placement.opened?.height, 334)
        XCTAssertEqual(placement.finder?.height, 666)

        let pixels = try XCTUnwrap(WindowLayout(parameters: [
            "split": "right", "splitSize": "480"
        ]))
        let pixelPlacement = try XCTUnwrap(pixels.resolve(in: screen))
        XCTAssertEqual(pixelPlacement.opened?.width, 480)
        XCTAssertEqual(pixelPlacement.opened?.minX, 720)

        let percent = try XCTUnwrap(WindowLayout(parameters: [
            "finderFrame": "0,0,60%,100%", "openWindowFrame": "60%,0,40%,100%"
        ]))
        let percentPlacement = try XCTUnwrap(percent.resolve(in: screen))
        XCTAssertEqual(percentPlacement.finder?.width, 720)
        XCTAssertEqual(percentPlacement.opened?.minX, 720)
    }

    func testSplitEdgesAndLegacyAliases() throws {
        let cases: [(String, String, CGFloat, CGFloat)] = [
            ("left", "300", 0, 0),
            ("right", "300", 900, 0),
            ("top", "200", 0, 200),
            ("bottom", "200", 800, 200),
            ("true", "50%", 0, 500),
            ("vertical", "50%", 0, 500),
            ("horizontal", "50%", 600, 0)
        ]
        for (split, size, x, y) in cases {
            let layout = try XCTUnwrap(WindowLayout(parameters: ["split": split, "splitSize": size]))
            let placement = try XCTUnwrap(layout.resolve(in: screen))
            XCTAssertEqual(placement.opened?.minX, x, "split=\(split)")
            XCTAssertEqual(placement.opened?.minY, y, "split=\(split)")
        }
    }

    func testFramesAndCenter() throws {
        let frames = try XCTUnwrap(WindowLayout(parameters: [
            "finderFrame": "0,0,50%,100%", "openWindowFrame": "50%,0,50%,100%"
        ]))
        let placed = try XCTUnwrap(frames.resolve(in: screen))
        XCTAssertEqual(placed.finder, CGRect(x: 0, y: 0, width: 600, height: 1000))
        XCTAssertEqual(placed.opened, CGRect(x: 600, y: 0, width: 600, height: 1000))

        let center = WindowLayout.center
        let centered = try XCTUnwrap(center.resolve(in: screen))
        XCTAssertNil(centered.finder)
        XCTAssertEqual(centered.opened?.width, 1200)
        XCTAssertEqual(centered.opened?.height, 800)
        XCTAssertEqual(centered.opened?.minX, 0)
        XCTAssertEqual(centered.opened?.minY, 100)
    }

    func testRejectsInvalidLayouts() throws {
        let invalid = try XCTUnwrap(WindowLayout(parameters: [
            "split": "left", "splitSize": "120%"
        ]))
        XCTAssertNil(invalid.resolve(in: screen))
        let conflict = try XCTUnwrap(WindowLayout(parameters: [
            "split": "left", "splitSize": "50%", "openWindowFrame": "0,0,50%,100%"
        ]))
        if case .invalid = conflict {} else { XCTFail("冲突参数应标记为无效") }
    }
}
