import AppKit
import XCTest

final class PluginReorderTests: XCTestCase {

    func testInsertionTargetFollowsMeasuredRowCenters() {
        let centers: [CGFloat] = [135, 206, 280]
        XCTAssertEqual(PluginReorderSession.insertionTarget(centerY: 0, rowCenters: centers), 0)
        XCTAssertEqual(PluginReorderSession.insertionTarget(centerY: 205, rowCenters: centers), 1)
        XCTAssertEqual(PluginReorderSession.insertionTarget(centerY: 206, rowCenters: centers), 2)
        XCTAssertEqual(PluginReorderSession.insertionTarget(centerY: 300, rowCenters: centers), 3)
    }

    @MainActor
    func testHandleReceivesDragWhileGripIsHiddenOrShown() throws {
        let parent = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 70))
        let handle = PluginReorderHandle(symbol: NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold), tint: .labelColor)
        handle.frame = NSRect(x: 0, y: 20, width: 18, height: 32)
        parent.addSubview(handle)
        parent.layoutSubtreeIfNeeded()
        let start = NSPoint(x: 9, y: 36)
        let end = NSPoint(x: 9, y: 107)
        func event(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        for showsGrip in [false, true] {
            handle.showsGrip = showsGrip
            XCTAssertTrue(parent.hitTest(start) === handle)
            XCTAssertFalse(parent.hitTest(NSPoint(x: 18, y: 36)) === handle)
            var locations: [NSPoint] = []
            handle.onDragStarted = { locations.append($0) }
            handle.onDragChanged = { locations.append($0) }
            handle.onDragEnded = { locations.append($0) }
            handle.mouseDown(with: try event(.leftMouseDown, at: start))
            handle.mouseDragged(with: try event(.leftMouseDragged, at: end))
            handle.mouseUp(with: try event(.leftMouseUp, at: end))
            XCTAssertEqual(locations, [start, end, end])
        }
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
