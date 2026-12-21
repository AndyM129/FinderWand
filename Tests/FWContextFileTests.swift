import XCTest

/// 契约 v2：上下文文件落盘与 `FW_*` 便利视图的断言
final class FWContextFileTests: XCTestCase {

    /// 构造一份已补齐元信息的上下文（避免测试触发 AppSettings.shared 读写用户配置）
    private func context(_ extra: [String: Any] = [:]) -> FWContext {
        var base: [String: Any] = [
            FWIPC.RequestKey.id: "req-T2-1",
            FWIPC.RequestKey.menuKind: FWIPC.MenuKind.items,
            FWIPC.RequestKey.target: "/Users/a/A/B.txt",
            FWIPC.RequestKey.selected: ["/Users/a/A/B.txt"],
            FWIPC.RequestKey.windowDir: "/Users/a/A",
            FWIPC.RequestKey.phase: FWIPC.Phase.build,
            FWIPC.RequestKey.entry: FWIPC.Entry.contextMenu,
            FWIPC.RequestKey.appearance: "dark"
        ]
        base.merge(extra) { _, new in new }

        var value = FWContext(request: base)!
        value.plugin = FWContext.PluginInfo(id: "OpenIn", version: "1.2.0", dir: "/Users/a/Plugins/OpenIn")
        value.app = FWContext.HostInfo(version: "2.0.0",
                                      channel: "dev",
                                      configDir: "/Users/a/.config/FinderWand",
                                      pluginsDir: "/Users/a/.config/FinderWandPlugins",
                                      logPath: "/Users/a/.config/FinderWand/logs")
        return value
    }

    func testEnvironmentExposesAllConvenienceKeys() {
        let file = URL(fileURLWithPath: "/tmp/ctx-req-T2-1.json")
        let env = FWContextFile.environment(for: context(), file: file)

        XCTAssertEqual(env.count, FWContextFile.EnvKey.all.count)
        for key in FWContextFile.EnvKey.all {
            XCTAssertNotNil(env[key], "\(key) 不得缺键")
        }
        XCTAssertEqual(env[FWContextFile.EnvKey.contextFile], file.path)
        XCTAssertEqual(env[FWContextFile.EnvKey.phase], "build")
        XCTAssertEqual(env[FWContextFile.EnvKey.entry], "contextMenu")
        XCTAssertEqual(env[FWContextFile.EnvKey.menuKind], "items")
        XCTAssertEqual(env[FWContextFile.EnvKey.targetPath], "/Users/a/A/B.txt")
        XCTAssertEqual(env[FWContextFile.EnvKey.targetDir], "/Users/a/A")
        XCTAssertEqual(env[FWContextFile.EnvKey.selectedCount], "1")
        XCTAssertEqual(env[FWContextFile.EnvKey.firstPath], "/Users/a/A/B.txt")
        XCTAssertEqual(env[FWContextFile.EnvKey.requestId], "req-T2-1")
        XCTAssertEqual(env[FWContextFile.EnvKey.pluginID], "OpenIn")
        XCTAssertEqual(env[FWContextFile.EnvKey.pluginVersion], "1.2.0")
        XCTAssertEqual(env[FWContextFile.EnvKey.pluginDir], "/Users/a/Plugins/OpenIn")
        XCTAssertEqual(env[FWContextFile.EnvKey.appVersion], "2.0.0")
        XCTAssertEqual(env[FWContextFile.EnvKey.appChannel], "dev")
        XCTAssertEqual(env[FWContextFile.EnvKey.pluginsDir], "/Users/a/.config/FinderWandPlugins")
        XCTAssertEqual(env[FWContextFile.EnvKey.configDir], "/Users/a/.config/FinderWand")
        XCTAssertEqual(env[FWContextFile.EnvKey.logPath], "/Users/a/.config/FinderWand/logs")
        XCTAssertEqual(env[FWContextFile.EnvKey.appearance], "dark")
        XCTAssertEqual(env[FWContextFile.EnvKey.optionKey], "false")
        XCTAssertEqual(env[FWContextFile.EnvKey.windowDir], "/Users/a/A")
    }

    /// 可空字段一律空串；多选不从环境变量传递，避免换行拼接歧义
    func testEnvironmentUsesEmptyStringForNullableAndNeverJoinsPaths() {
        var value = context([FWIPC.RequestKey.selected: ["/Users/a/line\nbreak", "/Users/a/中文.txt"]])
        value.target = nil
        value.targetDir = nil
        value.windowDir = nil
        value.plugin = nil
        value.app = nil

        let env = FWContextFile.environment(for: value, file: URL(fileURLWithPath: "/tmp/ctx.json"))
        for key in [FWContextFile.EnvKey.targetPath,
                    FWContextFile.EnvKey.targetDir,
                    FWContextFile.EnvKey.pluginID,
                    FWContextFile.EnvKey.pluginVersion,
                    FWContextFile.EnvKey.pluginDir,
                    FWContextFile.EnvKey.appVersion,
                    FWContextFile.EnvKey.windowDir] {
            XCTAssertEqual(env[key], "", "\(key) 缺失时应为空串")
        }
        XCTAssertEqual(env[FWContextFile.EnvKey.selectedCount], "2")
        // FW_FIRST_PATH 是单个路径标量（不是数组拼接），路径自身含换行时值可含换行且无歧义；
        // 多选遍历一律读 FW_CONTEXT_FILE 的 selected 数组。
        XCTAssertEqual(env[FWContextFile.EnvKey.firstPath], "/Users/a/line\nbreak")
        let scalarKeys = FWContextFile.EnvKey.all.filter { $0 != FWContextFile.EnvKey.firstPath }
        XCTAssertFalse(scalarKeys.compactMap { env[$0] }.contains { $0.contains("\n") },
                       "便利视图不得用换行拼接路径数组")
    }

    func testEnvironmentExposesOptionKey() {
        let env = FWContextFile.environment(for: context([FWIPC.RequestKey.optionKey: true]),
                                            file: URL(fileURLWithPath: "/tmp/ctx.json"))

        XCTAssertEqual(env[FWContextFile.EnvKey.optionKey], "true")
    }

    /// 上下文文件：0600、文件名带 requestId、JSON 可解码且多路径无损
    func testContextFileIsPrivateAndLossless() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fw-ctx-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let tricky = ["/Users/a/line\nbreak.txt", "/Users/a/quote\"and'space.txt", "/Users/a/中文.txt"]
        let value = context([FWIPC.RequestKey.selected: tricky])
        let scriptContext = try FWContextFile.make(value, directory: directory)

        XCTAssertTrue(scriptContext.fileURL.lastPathComponent.contains("reqT21"))
        XCTAssertEqual(scriptContext.context.app?.version, "2.0.0", "app 元信息未被覆盖")
        let attributes = try FileManager.default.attributesOfItem(atPath: scriptContext.fileURL.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)

        let decoded = try FWContext.decode(try Data(contentsOf: scriptContext.fileURL))
        XCTAssertEqual(decoded.selected, tricky)
        XCTAssertEqual(decoded, scriptContext.context)
        XCTAssertEqual(scriptContext.environment[FWContextFile.EnvKey.contextFile], scriptContext.fileURL.path)
        XCTAssertEqual(scriptContext.cwd, value.cwd)
    }

    /// 已存在目录即使权限漂移，生成上下文时也必须恢复为 0700
    func testMakeRepairsExistingContextDirectoryPermissions() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fw-ctx-mode-\(UUID().uuidString)", isDirectory: true)
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: directory) }
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)

        let scriptContext = try FWContextFile.make(context(), directory: directory)
        defer { FWContextFile.remove(scriptContext.fileURL) }

        let attributes = try manager.attributesOfItem(atPath: directory.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)
    }

    /// 长任务持有的上下文即使超过 staleInterval，也不能被并发清理误删
    func testCleanupStaleKeepsActiveContextUntilRemoved() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fw-ctx-active-\(UUID().uuidString)", isDirectory: true)
        let manager = FileManager.default
        defer { try? manager.removeItem(at: directory) }

        let scriptContext = try FWContextFile.make(context(), directory: directory)
        try manager.setAttributes([.creationDate: Date().addingTimeInterval(-3600)],
                                  ofItemAtPath: scriptContext.fileURL.path)

        XCTAssertEqual(FWContextFile.cleanupStale(in: directory), 0)
        XCTAssertTrue(manager.fileExists(atPath: scriptContext.fileURL.path))

        FWContextFile.remove(scriptContext.fileURL)
        XCTAssertFalse(manager.fileExists(atPath: scriptContext.fileURL.path))
    }

    /// 终端脚本与后台执行注入的是同一份便利视图，且交互 shell 启动前全部 unset
    func testTerminalScriptUsesTheSameEnvironmentAsBackgroundRun() {
        let file = URL(fileURLWithPath: "/tmp/ctx-req-T2-1.json")
        let env = FWContextFile.environment(for: context(), file: file)
        let script = TerminalLaunchScript.contents(path: "/bin/ls", args: [],
                                                   environment: env,
                                                   currentDir: "/Users/a/A",
                                                   contextFile: file.path)
        for key in FWContextFile.EnvKey.all {
            XCTAssertTrue(script.contains("export \(key)="), "\(key) 未注入终端动作")
        }
        XCTAssertTrue(script.contains("unset \(FWContextFile.EnvKey.all.joined(separator: " "))"))
        XCTAssertTrue(script.contains("rm -f -- '/tmp/ctx-req-T2-1.json'"))
        XCTAssertFalse(script.contains("FW_SELECTED_PATHS"))
        XCTAssertFalse(script.contains("FW_CURRENT_DIR"))
        // FW_PLUGIN_DIR 来自构建期插件目录，与 bash= 命令路径无关
        XCTAssertTrue(script.contains("export FW_PLUGIN_DIR='/Users/a/Plugins/OpenIn'"))
        XCTAssertFalse(script.contains("FW_PLUGIN_DIR='/bin'"))
    }

    /// 真实 shell 语法校验：便利视图含单引号路径时，export / unset / rm 行仍可解析
    func testGeneratedScriptPassesShellSyntaxCheck() throws {
        let file = URL(fileURLWithPath: "/Users/a/it's/ctx.json")
        let env = FWContextFile.environment(for: context(), file: file)
        let script = TerminalLaunchScript.contents(path: "/bin/echo", args: ["a'b"],
                                                   environment: env,
                                                   currentDir: "/Users/a/it's",
                                                   contextFile: file.path)
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fw-script-\(UUID().uuidString).command")
        try script.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-n", url.path]
        let pipe = Pipe()
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        let diagnostic = String(decoding: try pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, diagnostic)
    }

    /// stale 清理只删过期文件，且不会误删其它扩展名
    func testCleanupStaleRemovesOnlyExpiredJSON() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fw-ctx-stale-\(UUID().uuidString)", isDirectory: true)
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: directory) }

        let old = directory.appendingPathComponent("ctx-old.json")
        let fresh = directory.appendingPathComponent("ctx-fresh.json")
        try Data("{}".utf8).write(to: old)
        try Data("{}".utf8).write(to: fresh)
        try manager.setAttributes([.creationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: old.path)

        XCTAssertEqual(FWContextFile.cleanupStale(in: directory), 1)
        XCTAssertFalse(manager.fileExists(atPath: old.path))
        XCTAssertTrue(manager.fileExists(atPath: fresh.path))
    }
}
