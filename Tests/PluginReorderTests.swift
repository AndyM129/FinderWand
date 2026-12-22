import XCTest

final class PluginReorderTests: XCTestCase {

    func testInsertionTargetUsesUpperAndLowerHalfOfRow() {
        XCTAssertEqual(PluginReorderSession.insertionTarget(locationIn: 14, firstMinY: 0,
                                                            lastMaxY: 90, rowHeight: 30, count: 3), 0)
        XCTAssertEqual(PluginReorderSession.insertionTarget(locationIn: 31, firstMinY: 0,
                                                            lastMaxY: 90, rowHeight: 30, count: 3), 1)
        XCTAssertEqual(PluginReorderSession.insertionTarget(locationIn: 44, firstMinY: 0,
                                                            lastMaxY: 90, rowHeight: 30, count: 3), 1)
        XCTAssertEqual(PluginReorderSession.insertionTarget(locationIn: 61, firstMinY: 0,
                                                            lastMaxY: 90, rowHeight: 30, count: 3), 2)
        XCTAssertEqual(PluginReorderSession.insertionTarget(locationIn: 91, firstMinY: 0,
                                                            lastMaxY: 90, rowHeight: 30, count: 3), 3)
    }

    func testInsertionTargetClampsOutsideListAndRespectsOffset() {
        XCTAssertEqual(PluginReorderSession.insertionTarget(locationIn: -10, firstMinY: 100,
                                                            lastMaxY: 190, rowHeight: 30, count: 3), 0)
        XCTAssertEqual(PluginReorderSession.insertionTarget(locationIn: 115, firstMinY: 100,
                                                            lastMaxY: 190, rowHeight: 30, count: 3), 1)
        XCTAssertEqual(PluginReorderSession.insertionTarget(locationIn: 200, firstMinY: 100,
                                                            lastMaxY: 190, rowHeight: 30, count: 3), 3)
    }

    func testReorderedMovesForwardAndBackwardWithoutChangingOtherOrder() {
        let ids = ["A", "B", "C", "D"]
        XCTAssertEqual(PluginReorderSession.reordered(pluginIDs: ids, sourceIndex: 1, targetIndex: 3),
                       ["A", "C", "B", "D"])
        XCTAssertEqual(PluginReorderSession.reordered(pluginIDs: ids, sourceIndex: 3, targetIndex: 1),
                       ["A", "D", "B", "C"])
    }

    func testReorderedKeepsOrderWhenDroppingInPlace() {
        let ids = ["A", "B", "C"]
        XCTAssertEqual(PluginReorderSession.reordered(pluginIDs: ids, sourceIndex: 1, targetIndex: 1), ids)
        XCTAssertEqual(PluginReorderSession.reordered(pluginIDs: ids, sourceIndex: 1, targetIndex: 2), ids)
    }

    func testOrderedPluginIDsUsesPreferredOrderAndAppendsNewIDsSorted() {
        XCTAssertEqual(PluginReorderSession.orderedPluginIDs(["A", "B", "C", "New"],
                                                             preferredIDs: ["C", "missing", "A", "C"]),
                       ["C", "A", "B", "New"])
    }

    func testOrderedPluginIDsKeepsAlphabeticalOrderWithoutConfiguration() {
        XCTAssertEqual(PluginReorderSession.orderedPluginIDs(["B", "A", "C"], preferredIDs: []),
                       ["A", "B", "C"])
    }

}
