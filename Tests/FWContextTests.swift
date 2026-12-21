import XCTest

/// 契约 v2 结构化上下文的解析、派生与无损编码断言
final class FWContextTests: XCTestCase {

    private func request(_ extra: [String: Any] = [:]) -> [String: Any] {
        var base: [String: Any] = [
            FWIPC.RequestKey.id: "req-1",
            FWIPC.RequestKey.menuKind: FWIPC.MenuKind.container,
            FWIPC.RequestKey.selected: [String](),
            FWIPC.RequestKey.phase: FWIPC.Phase.build,
            FWIPC.RequestKey.entry: FWIPC.Entry.contextMenu,
            FWIPC.RequestKey.appearance: "dark"
        ]
        base.merge(extra) { _, new in new }
        return base
    }

    func testParsesV2RequestFields() {
        let context = FWContext(request: request([
            FWIPC.RequestKey.target: NSNull(),
            FWIPC.RequestKey.selected: ["/Users/a/F"]
        ]))

        XCTAssertEqual(context?.schema, 2)
        XCTAssertEqual(context?.requestId, "req-1")
        XCTAssertEqual(context?.menuKind, "container")
        XCTAssertEqual(context?.phase, "build")
        XCTAssertEqual(context?.entry, "contextMenu")
        XCTAssertEqual(context?.appearance, "dark")
        XCTAssertFalse(context?.optionKey ?? true)
        XCTAssertNil(context?.target)
        XCTAssertEqual(context?.selected, ["/Users/a/F"])
        XCTAssertEqual(context?.selectedCount, 1)
        XCTAssertEqual(context?.firstPath, "/Users/a/F")
    }

    func testNSNullTargetMeansNoClickedItem() {
        let context = FWContext(request: request([FWIPC.RequestKey.target: NSNull()]))
        XCTAssertNil(context?.target)
        XCTAssertNil(context?.targetDir)
        XCTAssertNil(context?.targetIsDirectory)
    }

    func testSelectedPathsSurviveJSONRoundTripLosslessly() {
        let tricky = [
            "/Users/a/line\nbreak.txt",
            "/Users/a/quote\"and'space.txt",
            "/Users/a/中文 目录/file.txt",
            "/Users/a/normal.txt"
        ]
        guard let context = FWContext(request: request([FWIPC.RequestKey.selected: tricky])) else {
            return XCTFail("上下文构造失败")
        }

        let decoded = try? FWContext.decode(try! context.jsonData())
        XCTAssertEqual(decoded?.selected, tricky, "路径含换行/引号/中文/空格时不得有损")
        XCTAssertEqual(decoded?.selectedCount, 4)
        XCTAssertEqual(decoded?.firstPath, tricky.first)
    }

    func testOptionKeySurvivesRequestAndJSONRoundTrip() throws {
        let context = try XCTUnwrap(FWContext(request: request([FWIPC.RequestKey.optionKey: true])))

        XCTAssertTrue(context.optionKey)
        XCTAssertTrue(try FWContext.decode(context.jsonData()).optionKey)
    }

    func testDecodeContextWithoutOptionKeyRemainsBackwardCompatible() throws {
        let context = try XCTUnwrap(FWContext(request: request()))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: context.jsonData()) as? [String: Any])
        object.removeValue(forKey: "optionKey")

        XCTAssertFalse(try FWContext.decode(JSONSerialization.data(withJSONObject: object)).optionKey)
    }

    /// selected 保留原始路径；items 为每个选中项提供可选的同步文件属性
    func testSelectedItemsAreEnrichedAndRoundTripLosslessly() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fw-items-\(UUID().uuidString)", isDirectory: true)
        let directory = root.appendingPathComponent("Folder", isDirectory: true)
        let file = root.appendingPathComponent(" line\nbreak.txt")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: root) }

        let selected = [file.path, directory.path]
        let context = try XCTUnwrap(FWContext(request: request([FWIPC.RequestKey.selected: selected])))
        let decoded = try FWContext.decode(context.jsonData())

        XCTAssertEqual(decoded.selected, selected)
        XCTAssertEqual(decoded.items.map(\.path), selected)
        XCTAssertEqual(decoded.items[0].isDirectory, false)
        XCTAssertEqual(decoded.items[0].fileExtension, "txt")
        XCTAssertEqual(decoded.items[0].size, 3)
        XCTAssertFalse(decoded.items[0].uti?.isEmpty ?? true)
        XCTAssertEqual(decoded.items[1].isDirectory, true)
        XCTAssertNil(decoded.items[1].fileExtension)
    }

    /// 早期 v2 上下文还没有 items；升级后仍应可读，并按 selected 恢复富化项
    func testDecodeContextWithoutItemsRemainsBackwardCompatible() throws {
        let selected = ["/tmp/legacy.txt"]
        let context = try XCTUnwrap(FWContext(request: request([FWIPC.RequestKey.selected: selected])))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: context.jsonData()) as? [String: Any])
        object.removeValue(forKey: "items")

        let decoded = try FWContext.decode(JSONSerialization.data(withJSONObject: object))

        XCTAssertEqual(decoded.selected, selected)
        XCTAssertEqual(decoded.items.map(\.path), selected)
    }

    func testCwdNeverEmptyAndFallsBackByPriority() {
        let home = FWIPC.realHomeDirectory
        let onlyHome = FWContext(request: request([FWIPC.RequestKey.target: NSNull()]))
        XCTAssertEqual(onlyHome?.cwd, home)
        XCTAssertEqual(onlyHome?.cwdSource, "home")
        XCTAssertFalse(onlyHome?.cwd.isEmpty ?? true)

        let withWindow = FWContext(request: request([
            FWIPC.RequestKey.target: NSNull(),
            FWIPC.RequestKey.windowDir: "/Users/a/Window"
        ]))
        XCTAssertEqual(withWindow?.cwd, "/Users/a/Window")
        XCTAssertEqual(withWindow?.cwdSource, "windowDir")

        // targetDir 优先于 windowDir
        let withTarget = FWContext(request: request([
            FWIPC.RequestKey.target: "/Users/a/Target/file.txt",
            FWIPC.RequestKey.windowDir: "/Users/a/Window"
        ]))
        XCTAssertEqual(withTarget?.cwd, "/Users/a/Target")
        XCTAssertEqual(withTarget?.cwdSource, "targetDir")
        XCTAssertNil(withTarget?.targetIsDirectory, "路径不存在时不得断言为非目录")
    }

    func testTargetDirForRealDirectoryAndFile() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fw-context-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let file = root.appendingPathComponent("f.txt")
        try Data("x".utf8).write(to: file)

        let onDirectory = FWContext(request: request([FWIPC.RequestKey.target: root.path]))
        XCTAssertEqual(onDirectory?.targetIsDirectory, true)
        XCTAssertEqual(onDirectory?.targetDir, root.path)
        XCTAssertEqual(onDirectory?.cwdSource, "targetDir")

        let onFile = FWContext(request: request([FWIPC.RequestKey.target: file.path]))
        XCTAssertEqual(onFile?.targetIsDirectory, false)
        XCTAssertEqual(onFile?.targetDir, root.path)
    }

    func testMissingIdRejectsRequest() {
        XCTAssertNil(FWContext(request: [FWIPC.RequestKey.menuKind: "items"]))
    }

    func testDefaultValuesForLegacyShapedRequest() {
        let context = FWContext(request: [FWIPC.RequestKey.id: "legacy"])
        XCTAssertEqual(context?.phase, "build")
        XCTAssertEqual(context?.entry, "contextMenu")
        XCTAssertEqual(context?.menuKind, "unknown")
        XCTAssertEqual(context?.appearance, "light")
        XCTAssertEqual(context?.selected, [])
        XCTAssertEqual(context?.cwd, FWIPC.realHomeDirectory)
    }
}
