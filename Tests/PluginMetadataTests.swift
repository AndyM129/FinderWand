import XCTest

/// 插件元信息解析与 enabled 写回测试
final class PluginMetadataTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderWandTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeEntry(_ content: String) throws -> URL {
        let url = directory.appendingPathComponent("main.sh")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testParsesAllFields() throws {
        let entry = try writeEntry("""
        #!/bin/bash
        # ---
        # schema: 1
        # id: git-helper
        # title: Git 助手
        # description: 常用 Git 快捷操作
        # iconUrl: icon.png
        # previewUrl: https://example.com/preview.png
        # tags: [git, vcs]
        # version: 1.0.0
        # author: AndyM129
        # authorUrl: https://github.com/AndyM129
        # minAppVersion: 0.1.9
        # enabled: false
        # timeout: 1.8
        # unknownKey: ignored
        # ---
        echo hi
        """)

        let metadata = PluginMetadataStore.parse(entryURL: entry)

        XCTAssertEqual(metadata.schema, 1)
        XCTAssertEqual(metadata.id, "git-helper")
        XCTAssertEqual(metadata.title, "Git 助手")
        XCTAssertEqual(metadata.pluginDescription, "常用 Git 快捷操作")
        XCTAssertEqual(metadata.iconUrl, "icon.png")
        XCTAssertEqual(metadata.previewUrl, "https://example.com/preview.png")
        XCTAssertEqual(metadata.tags, ["git", "vcs"])
        XCTAssertEqual(metadata.version, "1.0.0")
        XCTAssertEqual(metadata.author, "AndyM129")
        XCTAssertEqual(metadata.authorUrl, "https://github.com/AndyM129")
        XCTAssertEqual(metadata.minAppVersion, "0.1.9")
        XCTAssertFalse(metadata.enabled)
        XCTAssertEqual(metadata.timeout, 1.8)
    }

    /// 契约 v2：只有 schema: 2 被接受，其余一律给可操作提示（DESIGN.md 6.7）
    func testSchemaV2IsTheOnlySupportedContract() throws {
        let supported = PluginMetadataStore.parse(entryURL: try writeEntry(
            "#!/bin/bash\n# ---\n# schema: 2\n# minAppVersion: 2.0.0\n# ---\n"))
        XCTAssertEqual(supported.schema, PluginMetadata.currentSchema)
        XCTAssertTrue(supported.isSchemaSupported)
        XCTAssertNil(supported.schemaRejection(pluginID: "Demo"))
        XCTAssertEqual(supported.minAppVersion, "2.0.0")
    }

    func testSchemaV1OrMissingIsRejectedWithUpgradeHint() throws {
        let declaredV1 = PluginMetadataStore.parse(entryURL: try writeEntry(
            "#!/bin/bash\n# ---\n# schema: 1\n# title: 旧助手\n# ---\n"))
        let missing = PluginMetadataStore.parse(entryURL: try writeEntry(
            "#!/bin/bash\n# ---\n# title: 无版本\n# ---\n"))

        for metadata in [declaredV1, missing] {
            XCTAssertFalse(metadata.isSchemaSupported)
            let hint = try XCTUnwrap(metadata.schemaRejection(pluginID: "Demo"))
            XCTAssertTrue(hint.contains("schema: 2"))
            XCTAssertTrue(hint.contains("FW_CONTEXT_FILE"), "提示须给出具体改造方式")
            XCTAssertTrue(hint.contains("v1"))
        }
        XCTAssertTrue(try XCTUnwrap(declaredV1.schemaRejection(pluginID: "Demo")).contains("旧助手"))
        XCTAssertTrue(try XCTUnwrap(missing.schemaRejection(pluginID: "Demo")).contains("无版本"))
    }

    func testFutureSchemaAsksForHostUpgrade() throws {
        let future = PluginMetadataStore.parse(entryURL: try writeEntry("# ---\n# schema: 3\n# ---\n"))
        XCTAssertFalse(future.isSchemaSupported)
        let hint = try XCTUnwrap(future.schemaRejection(pluginID: "Demo"))
        XCTAssertTrue(hint.contains("schema: 3"))
        XCTAssertTrue(hint.contains("升级 FinderWand"))
    }

    func testDefaultsWithoutBlock() throws {
        let metadata = PluginMetadataStore.parse(entryURL: try writeEntry("#!/bin/bash\necho hi\n"))

        XCTAssertNil(metadata.title)
        XCTAssertTrue(metadata.enabled)
        XCTAssertNil(metadata.timeout)
        XCTAssertNil(metadata.schema)
        XCTAssertFalse(metadata.isSchemaSupported, "无元信息块的插件按 v1 契约明确拒绝")
    }

    func testBlockStopsAtClosingMarker() throws {
        let metadata = PluginMetadataStore.parse(entryURL: try writeEntry("""
        #!/bin/bash
        # ---
        # title: 前
        # ---
        # version: 9.9.9
        """))

        XCTAssertEqual(metadata.title, "前")
        XCTAssertNil(metadata.version)
    }

    func testTimeoutIsClampedAndInvalidIgnored() throws {
        let tooLarge = PluginMetadataStore.parse(entryURL: try writeEntry("# ---\n# timeout: 10\n# ---\n"))
        XCTAssertEqual(tooLarge.timeout, PluginMetadata.allowedTimeout.upperBound)

        let tooSmall = PluginMetadataStore.parse(entryURL: try writeEntry("# ---\n# timeout: 0.01\n# ---\n"))
        XCTAssertEqual(tooSmall.timeout, PluginMetadata.allowedTimeout.lowerBound)

        let invalid = PluginMetadataStore.parse(entryURL: try writeEntry("# ---\n# timeout: abc\n# ---\n"))
        XCTAssertNil(invalid.timeout)
    }

    func testEntriesDefaultAndParsing() throws {
        let defaults = PluginMetadataStore.parse(entryURL: try writeEntry("# ---\n# title: T\n# ---\n"))
        XCTAssertEqual(defaults.entries, [.contextMenu])
        XCTAssertNil(defaults.toolbarIcon)

        let both = PluginMetadataStore.parse(entryURL: try writeEntry(
            "# ---\n# entries: [contextMenu, Toolbar]\n# toolbarIcon: sf:terminal\n# ---\n"))
        XCTAssertEqual(both.entries, [.contextMenu, .toolbar])
        XCTAssertEqual(both.toolbarIcon, "sf:terminal")

        let toolbarOnly = PluginMetadataStore.parse(entryURL: try writeEntry("# ---\n# entries: [toolbar, typo]\n# ---\n"))
        XCTAssertEqual(toolbarOnly.entries, [.toolbar])

        // 全部不认识时保持缺省，插件不会从右键菜单消失
        let unknown = PluginMetadataStore.parse(entryURL: try writeEntry("# ---\n# entries: [foo]\n# ---\n"))
        XCTAssertEqual(unknown.entries, [.contextMenu])
    }

    func testSetEnabledUpdatesExistingLine() throws {
        let entry = try writeEntry("#!/bin/bash\n# ---\n# title: T\n# enabled: true\n# ---\necho hi\n")

        XCTAssertTrue(PluginMetadataStore.setEnabled(false, forEntry: entry))

        let content = try String(contentsOf: entry, encoding: .utf8)
        XCTAssertEqual(content, "#!/bin/bash\n# ---\n# title: T\n# enabled: false\n# ---\necho hi\n")
    }

    func testSetEnabledInsertsIntoBlockOrCreatesBlock() throws {
        let withBlock = try writeEntry("#!/bin/bash\n# ---\n# title: T\n# ---\necho hi\n")
        XCTAssertTrue(PluginMetadataStore.setEnabled(false, forEntry: withBlock))
        XCTAssertEqual(try String(contentsOf: withBlock, encoding: .utf8),
                       "#!/bin/bash\n# ---\n# title: T\n# enabled: false\n# ---\necho hi\n")

        let withoutBlock = try writeEntry("#!/bin/bash\necho hi\n")
        XCTAssertTrue(PluginMetadataStore.setEnabled(false, forEntry: withoutBlock))
        XCTAssertEqual(try String(contentsOf: withoutBlock, encoding: .utf8),
                       "#!/bin/bash\n# ---\n# enabled: false\n# ---\necho hi\n")
    }

    func testSetEnabledRefusesUnclosedBlock() throws {
        let entry = try writeEntry("#!/bin/bash\n# ---\n# title: T\n")

        XCTAssertFalse(PluginMetadataStore.setEnabled(false, forEntry: entry))
    }

    func testRawEntriesKeepOrderAndUnknownKeys() throws {
        let entry = try writeEntry("#!/bin/bash\n# ---\n# title: T\n# customKey: hello: world\n# tags: [a, b]\n# ---\n# notMeta: x\necho hi\n")

        let entries = PluginMetadataStore.rawEntries(forEntry: entry)

        XCTAssertEqual(entries.map(\.key), ["title", "customKey", "tags"])
        XCTAssertEqual(entries[1].value, "hello: world")
        XCTAssertEqual(PluginMetadataStore.arrayItems(entries[2].value), ["a", "b"])
        XCTAssertNil(PluginMetadataStore.arrayItems("plain"))
    }

    func testParsesDeclaredPermissions() throws {
        let entry = try writeEntry("#!/bin/bash\n# ---\n# schema: 2\n# permissions: [accessibility, automation:finder, custom]\n# ---\n")

        let metadata = PluginMetadataStore.parse(entryURL: entry)

        XCTAssertEqual(metadata.permissions, ["accessibility", "automation:finder", "custom"])
        XCTAssertEqual(PluginPermission.displayName("accessibility"), "辅助功能")
        XCTAssertEqual(PluginPermission.displayName("automation:finder"), "自动化（访达）")
        XCTAssertEqual(PluginPermission.displayName("custom"), "custom")
    }
}
