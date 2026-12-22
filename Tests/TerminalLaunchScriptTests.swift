import XCTest

/// 终端一次性脚本、驱动注册表与路径解析的生成断言（不实际启动终端）
final class TerminalLaunchScriptTests: XCTestCase {

    private let sampleEnvironment: [String: String] = [
        "FW_CONTEXT_FILE": "/tmp/fw-context.json",
        "FW_PHASE": "action",
        "FW_ENTRY": "toolbar",
        "FW_MENU_KIND": "toolbar",
        "FW_PLUGIN_ID": "Demo",
        "FW_PLUGIN_DIR": "/Users/a/Plugins/Demo"
    ]

    func testScriptContainsCommandButNeverEchoesIt() {
        let script = TerminalLaunchScript.contents(path: "/bin/ls",
                                                   args: ["-la"],
                                                   environment: sampleEnvironment,
                                                   currentDir: "/Users/a/b",
                                                   contextFile: "/tmp/fw-context.json")

        XCTAssertTrue(script.hasPrefix("#!/bin/zsh\n"))
        XCTAssertTrue(script.contains("cd '/Users/a/b' || true"))
        XCTAssertTrue(script.contains("export FW_CONTEXT_FILE='/tmp/fw-context.json'"))
        XCTAssertTrue(script.contains("export FW_PHASE='action'"))
        XCTAssertTrue(script.contains("export FW_ENTRY='toolbar'"))
        XCTAssertTrue(script.contains("export FW_PLUGIN_DIR='/Users/a/Plugins/Demo'"))
        XCTAssertTrue(script.contains("'/bin/ls' '-la'"))
        XCTAssertTrue(script.contains("rm -f -- \"$0\""))
        XCTAssertTrue(script.contains("rm -f -- '/tmp/fw-context.json'"))
        XCTAssertTrue(script.contains("unset FW_CONTEXT_FILE"))
        XCTAssertTrue(script.contains("exec \"${SHELL:-/bin/zsh}\" -l"))
        // v1 的扁平视图已取消；FW_PLUGIN_DIR 不再由 bash= 路径推导
        XCTAssertFalse(script.contains("FW_CURRENT_DIR"))
        XCTAssertFalse(script.contains("FW_SELECTED_PATHS"))
        XCTAssertFalse(script.contains("FW_PLUGIN_DIR='/bin'"))
        // 清屏与「模拟键入」用的续行格式都不再出现
        XCTAssertFalse(script.contains("clear"))
        XCTAssertFalse(script.contains("\\\n"))
    }

    func testTerminalOnlyScriptJustChangesDirectory() {
        let script = TerminalLaunchScript.contents(path: "", args: [],
                                                   environment: ["FW_PHASE": "action"],
                                                   currentDir: "/Users/a/b",
                                                   contextFile: nil)

        XCTAssertTrue(script.contains("cd '/Users/a/b' || true"))
        XCTAssertFalse(script.contains("'/bin/"))
        XCTAssertFalse(script.contains("rm -f -- '/tmp"))
        XCTAssertTrue(script.contains("unset FW_CONTEXT_FILE"))
        XCTAssertTrue(script.contains("exec \"${SHELL:-/bin/zsh}\" -l"))
    }

    func testShellQuoteEscapesSingleQuotes() {
        XCTAssertEqual(TerminalLaunchScript.shellQuote("/Users/a/it's"), "'/Users/a/it'\\''s'")

        let script = TerminalLaunchScript.contents(path: "/bin/echo", args: ["a'b"],
                                                   environment: ["FW_TARGET_PATH": "/Users/a/it's"],
                                                   currentDir: "/Users/a/it's",
                                                   contextFile: "/Users/a/it's/ctx.json")
        XCTAssertTrue(script.contains("cd '/Users/a/it'\\''s' || true"))
        XCTAssertTrue(script.contains("export FW_TARGET_PATH='/Users/a/it'\\''s'"))
        XCTAssertTrue(script.contains("'/bin/echo' 'a'\\''b'"))
        XCTAssertTrue(script.contains("rm -f -- '/Users/a/it'\\''s/ctx.json'"))
    }

    func testScriptFileIsExecutableAndSelfDeleting() throws {
        let url = try TerminalLaunchScript.make(path: "/bin/echo", args: ["ok"],
                                                environment: sampleEnvironment,
                                                currentDir: "", contextFile: nil)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertEqual(url.pathExtension, "command")
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("rm -f -- \"$0\""))
    }

    func testDriversNeverTypeCommandText() {
        for driver in TerminalDriverRegistry.all {
            XCTAssertTrue(driver.supportsSilentLaunch, "\(driver.id) 应支持零回显投递")
            for fragment in [driver.launchScript(), driver.splitScript()] {
                XCTAssertFalse(fragment.contains("write text"), "\(driver.id) 不应再模拟键入")
                XCTAssertFalse(fragment.contains("do script"), "\(driver.id) 不应再模拟键入")
                XCTAssertFalse(fragment.contains("clear"))
            }
        }

        let terminal = TerminalDriverRegistry.driver(id: "terminal")
        XCTAssertTrue(terminal?.launchScript().contains("open scriptFile") ?? false)
        let iterm = TerminalDriverRegistry.driver(id: "iterm")
        XCTAssertTrue(iterm?.launchScript().contains("create tab with default profile command launchCommand") ?? false)
        XCTAssertTrue(iterm?.splitScript().contains("create window with default profile command launchCommand") ?? false)
    }

    func testRegistryResolvesIDsAndRejectsUnknown() {
        XCTAssertEqual(TerminalDriverRegistry.driver(id: "terminal")?.displayName, "终端")
        XCTAssertEqual(TerminalDriverRegistry.driver(id: "iterm")?.id, "iterm")
        XCTAssertNil(TerminalDriverRegistry.driver(id: "warp"))
        // 未注册的 id 交给调用方按后台执行处理
        XCTAssertNil(TerminalDriverRegistry.resolve(.specific("warp")))
        XCTAssertEqual(TerminalDriverRegistry.resolve(.specific("terminal"))?.id, "terminal")
    }

    func testSplitAppleScriptUsesDriverFragment() {
        guard let driver = TerminalDriverRegistry.driver(id: "iterm") else { return XCTFail("缺少 iTerm 驱动") }
        let script = TerminalSplit.appleScript(for: driver)

        XCTAssertTrue(script.contains("set scriptPath to item 4 of argv"))
        XCTAssertTrue(script.contains("direction is \"center\""))
        XCTAssertTrue(script.contains("(H * 4) div 5"))
        XCTAssertTrue(script.contains("direction is not \"center\""))
        XCTAssertFalse(script.contains("set index of finderWindow"),
                       "分屏不得改变 Finder 窗口的前置层级或标签状态")
        XCTAssertTrue(script.contains("finderId is missing value and direction is \"center\""))
        XCTAssertFalse(script.contains("make new Finder window to (POSIX file targetDir as alias))\n            else if"),
                       "居中终端找不到目标窗口时不得新开 Finder 窗口")
        XCTAssertTrue(script.contains("create window with default profile command launchCommand"))
        XCTAssertFalse(script.contains("write text"))
        XCTAssertTrue(script.hasSuffix("end run\n"))
    }

    func testTerminalChoiceAcceptsAnyDriverID() {
        XCTAssertEqual(TerminalChoice(parameter: "true"), .followSetting)
        XCTAssertEqual(TerminalChoice(parameter: "ItErM"), .specific("iterm"))
        XCTAssertEqual(TerminalChoice(parameter: "warp"), .specific("warp"))
        XCTAssertNil(TerminalChoice(parameter: "false"))
        XCTAssertNil(TerminalChoice(parameter: nil))
    }

    func testResolveDirectoryAcceptsTildeAndAbsoluteOnly() {
        let home = FWIPC.realHomeDirectory
        XCTAssertEqual(AppSettings.resolveDirectory("~/.config/FinderWandPlugins")?.path,
                       home + "/.config/FinderWandPlugins")
        XCTAssertEqual(AppSettings.resolveDirectory("/tmp/fw-plugins")?.path, "/tmp/fw-plugins")
        XCTAssertNil(AppSettings.resolveDirectory("relative/path"))
        XCTAssertNil(AppSettings.resolveDirectory(""))
    }

    func testToolbarDirectoryFollowsPluginDirectoryUnlessOverridden() {
        let plugins = AppSettings.defaultPluginsDirectory
        let fallback = FWIPC.realHomeDirectory + "/.config/FinderWandPlugins/.ToolbarApps"
        XCTAssertEqual(AppSettings.toolbarDirectory(in: [:], pluginsDirectory: plugins).path, fallback)
        XCTAssertEqual(AppSettings.toolbarDirectory(in: ["toolbarAppsDirectory": "/tmp/fw-custom"], pluginsDirectory: plugins).path,
                       "/tmp/fw-custom")
        XCTAssertEqual(AppSettings.toolbarDirectory(in: ["toolbarAppsDirectory": "relative/path"], pluginsDirectory: plugins).path,
                       fallback)
        let customPlugins = URL(fileURLWithPath: "/tmp/fw-plugins", isDirectory: true)
        XCTAssertEqual(AppSettings.toolbarDirectory(in: [:], pluginsDirectory: customPlugins).path,
                       "/tmp/fw-plugins/.ToolbarApps")
    }
}
