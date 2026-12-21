import XCTest

/// 契约 v2：动作期上下文重采样、新鲜度与快照兜底的断言（DESIGN.md 6.4）
final class FWActionContextTests: XCTestCase {

    /// 构造构建期上下文（不触发 AppSettings.shared 读写用户配置）
    private func buildContext(_ extra: [String: Any] = [:]) -> FWContext {
        var base: [String: Any] = [
            FWIPC.RequestKey.id: "build-1",
            FWIPC.RequestKey.menuKind: FWIPC.MenuKind.items,
            FWIPC.RequestKey.target: "/Users/a/Old/old.txt",
            FWIPC.RequestKey.selected: ["/Users/a/Old/old.txt"],
            FWIPC.RequestKey.windowDir: "/Users/a/Window",
            FWIPC.RequestKey.phase: FWIPC.Phase.build,
            FWIPC.RequestKey.entry: FWIPC.Entry.contextMenu,
            FWIPC.RequestKey.appearance: "dark"
        ]
        base.merge(extra) { _, new in new }

        var value = FWContext(request: base)!
        value.plugin = FWContext.PluginInfo(id: "OpenIn", version: "1.2.0", dir: "/Users/a/Plugins/OpenIn")
        return value
    }

    private func actionRequest(_ extra: [String: Any] = [:]) -> [String: Any] {
        var base: [String: Any] = [
            FWIPC.RequestKey.id: "action-9",
            FWIPC.RequestKey.actionId: 7,
            FWIPC.RequestKey.phase: FWIPC.Phase.action,
            FWIPC.RequestKey.entry: FWIPC.Entry.contextMenu,
            FWIPC.RequestKey.resampled: true,
            FWIPC.RequestKey.selected: ["/Users/a/New/new.txt"],
            FWIPC.RequestKey.target: "/Users/a/New/new.txt",
            FWIPC.RequestKey.appearance: "light"
        ]
        base.merge(extra) { _, new in new }
        return base
    }

    /// 重采样值优先于构建期快照；语义项沿用同一次菜单的构建期值
    func testResampledActionContextPrefersFreshSample() throws {
        let now = Date()
        let origin = FWActionContext.Origin(buildRequestId: "build-1",
                                            context: buildContext(),
                                            builtAt: now.addingTimeInterval(-1.234))
        let tricky = ["/Users/a/New/line\nbreak.txt", "/Users/a/New/quote\"and'space.txt", "/Users/a/New/中文.txt"]
        let request = actionRequest([
            FWIPC.RequestKey.selected: tricky,
            FWIPC.RequestKey.target: "/Users/a/New/line\nbreak.txt"
        ])

        guard let context = FWActionContext.resolve(actionRequest: request, origin: origin, now: now) else {
            return XCTFail("动作期上下文构造失败")
        }

        XCTAssertEqual(context.phase, FWIPC.Phase.action)
        XCTAssertEqual(context.requestId, "action-9")
        XCTAssertEqual(context.menuKind, FWIPC.MenuKind.items)
        XCTAssertEqual(context.entry, FWIPC.Entry.contextMenu)
        XCTAssertEqual(context.windowDir, "/Users/a/Window")
        XCTAssertEqual(context.appearance, "light", "外观以 action 中的采样为准")
        XCTAssertEqual(context.selected, tricky, "多选路径不得有损或沿用构建期快照")
        XCTAssertEqual(context.selectedCount, 3)
        XCTAssertEqual(context.firstPath, tricky.first)
        XCTAssertEqual(context.target, "/Users/a/New/line\nbreak.txt")
        XCTAssertEqual(context.targetDir, "/Users/a/New")
        XCTAssertEqual(context.cwd, "/Users/a/New")
        XCTAssertEqual(context.cwdSource, "targetDir")
        XCTAssertEqual(context.contextAgeMs, 1234)
        XCTAssertNil(context.contextFallback)
        XCTAssertEqual(context.plugin?.id, "OpenIn", "插件元信息沿用构建期来源")

        let decoded = try FWContext.decode(try context.jsonData())
        XCTAssertEqual(decoded.selected, tricky)
        XCTAssertEqual(decoded.contextAgeMs, 1234)
    }

    /// 扩展 action 中读不到采集值时，才退回构建期上下文并记账
    func testMissingSampleFallsBackToBuildSnapshot() {
        let origin = FWActionContext.Origin(buildRequestId: "build-1",
                                            context: buildContext(),
                                            builtAt: Date().addingTimeInterval(-0.5))
        let request = actionRequest([
            FWIPC.RequestKey.resampled: false,
            FWIPC.RequestKey.target: NSNull(),
            FWIPC.RequestKey.selected: [String]()
        ])

        let context = FWActionContext.resolve(actionRequest: request, origin: origin)
        XCTAssertEqual(context?.phase, FWIPC.Phase.action)
        XCTAssertEqual(context?.requestId, "action-9", "动作标识仍是 action 请求 id")
        XCTAssertEqual(context?.selected, ["/Users/a/Old/old.txt"], "兜底使用构建期快照")
        XCTAssertEqual(context?.target, "/Users/a/Old/old.txt")
        XCTAssertEqual(context?.cwd, "/Users/a/Old")
        XCTAssertNil(context?.contextAgeMs)
        XCTAssertEqual(context?.contextFallback, FWActionContext.Fallback.snapshot)
    }

    /// 缺少 resampled 标记的旧形状 action 请求也按读不到处理，不误用空采样
    func testMissingResampledFlagTreatedAsUnavailable() {
        var request = actionRequest([FWIPC.RequestKey.resampled: false])
        request.removeValue(forKey: FWIPC.RequestKey.resampled)
        let origin = FWActionContext.Origin(buildRequestId: "build-1",
                                            context: buildContext(),
                                            builtAt: Date())
        XCTAssertEqual(FWActionContext.resolve(actionRequest: request, origin: origin)?.contextFallback,
                       FWActionContext.Fallback.snapshot)
        XCTAssertNil(FWActionContext.resolve(actionRequest: request, origin: nil))
    }

    /// 非法请求或「无重采样且无快照」都必须拒绝，不伪造上下文
    func testRejectsInvalidActionRequestsAndMissingSnapshot() {
        let origin = FWActionContext.Origin(buildRequestId: "build-1",
                                            context: buildContext(),
                                            builtAt: Date())
        XCTAssertNil(FWActionContext.resolve(actionRequest: actionRequest([FWIPC.RequestKey.resampled: false]),
                                             origin: nil))

        var noID = actionRequest()
        noID.removeValue(forKey: FWIPC.RequestKey.id)
        XCTAssertNil(FWActionContext.resolve(actionRequest: noID, origin: origin))

        XCTAssertNil(FWActionContext.resolve(actionRequest: actionRequest([FWIPC.RequestKey.phase: FWIPC.Phase.build]),
                                             origin: origin))
    }

    /// 无构建期来源但成功重采样时仍可构造动作期上下文，只是没有 age
    func testResamplingWithoutOriginStillBuildsActionContext() {
        let context = FWActionContext.resolve(actionRequest: actionRequest(), origin: nil)
        XCTAssertEqual(context?.phase, FWIPC.Phase.action)
        XCTAssertEqual(context?.selected, ["/Users/a/New/new.txt"])
        XCTAssertEqual(context?.menuKind, FWIPC.MenuKind.unknown)
        XCTAssertNil(context?.contextAgeMs)
        XCTAssertNil(context?.contextFallback)
    }

    /// 空白右键的 NSNull target 是正常取值，cwd 按 windowDir 兜底且不空
    func testNSNullTargetWithResamplingFallsBackToWindowDir() {
        let now = Date()
        let origin = FWActionContext.Origin(buildRequestId: "build-1",
                                            context: buildContext(),
                                            builtAt: now.addingTimeInterval(-0.25))
        let context = FWActionContext.resolve(actionRequest: actionRequest([
            FWIPC.RequestKey.target: NSNull(),
            FWIPC.RequestKey.selected: [String]()
        ]), origin: origin, now: now)

        XCTAssertNil(context?.target)
        XCTAssertNil(context?.targetDir)
        XCTAssertEqual(context?.selectedCount, 0)
        XCTAssertEqual(context?.cwd, "/Users/a/Window")
        XCTAssertEqual(context?.cwdSource, "windowDir")
        XCTAssertEqual(context?.contextAgeMs, 250)
        XCTAssertNil(context?.contextFallback)
    }

    /// 工具栏入口：点击时已由 AppleScript 采样，直接标 action 并记 age
    func testToolbarContextCarriesActionPhaseAndAge() {
        let context = buildContext([
            FWIPC.RequestKey.menuKind: FWIPC.MenuKind.toolbar,
            FWIPC.RequestKey.entry: FWIPC.Entry.toolbar,
            FWIPC.RequestKey.target: NSNull()
        ])
        let now = Date()
        let value = FWActionContext.toolbar(context: context,
                                            builtAt: now.addingTimeInterval(-0.75),
                                            now: now)

        XCTAssertEqual(value.phase, FWIPC.Phase.action)
        XCTAssertNotEqual(value.requestId, context.requestId)
        XCTAssertEqual(value.menuKind, FWIPC.MenuKind.toolbar)
        XCTAssertEqual(value.entry, FWIPC.Entry.toolbar)
        XCTAssertEqual(value.selected, context.selected)
        XCTAssertEqual(value.plugin?.id, "OpenIn")
        XCTAssertEqual(value.contextAgeMs, 750)
        XCTAssertNil(value.contextFallback)
    }

    /// 新鲜度字段只在上下文 JSON 中，不新增 FW_* 便利视图（6.3 键集合保持 19 个）
    func testFreshnessFieldsAreJSONOnly() throws {
        var context = buildContext()
        context.contextAgeMs = 1234
        context.contextFallback = FWActionContext.Fallback.snapshot

        let object = try JSONSerialization.jsonObject(with: try context.jsonData()) as? [String: Any]
        XCTAssertEqual(object?["contextAgeMs"] as? Int, 1234)
        XCTAssertEqual(object?["contextFallback"] as? String, "snapshot")

        // 构建期上下文不写这两个字段，避免把「无新鲜度」误写成 null 语义
        let plain = try JSONSerialization.jsonObject(with: try buildContext().jsonData()) as? [String: Any]
        XCTAssertNil(plain?["contextAgeMs"])
        XCTAssertNil(plain?["contextFallback"])

        let env = FWContextFile.environment(for: context, file: URL(fileURLWithPath: "/tmp/ctx.json"))
        XCTAssertEqual(env.count, FWContextFile.EnvKey.all.count)
        XCTAssertFalse(FWContextFile.EnvKey.all.contains { $0.contains("AGE") || $0.contains("FALLBACK") })
    }
}
