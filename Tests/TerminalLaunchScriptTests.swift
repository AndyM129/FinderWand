import XCTest

/// 终端一次性脚本、驱动注册表与路径解析的生成断言（不实际启动终端）
final class TerminalLaunchScriptTests: XCTestCase {

    func testScriptContainsCommandButNeverEchoesIt() {
        let script = TerminalLaunchScript.contents(path: "/bin/ls",
                                                   args: ["-la"],
                                                   currentDir: "/Users/a/b",
                                                   selected: ["/Users/a/b/f"],
                                                   entry: "toolbar")

        XCTAssertTrue(script.hasPrefix("#!/bin/zsh\n"))
        XCTAssertTrue(script.contains("cd '/Users/a/b' || true"))
        XCTAssertTrue(script.contains("FW_CURRENT_DIR='/Users/a/b'"))
        XCTAssertTrue(script.contains("FW_SELECTED_PATHS='/Users/a/b/f'"))
        XCTAssertTrue(script.contains("FW_PLUGIN_DIR='/bin'"))
        XCTAssertTrue(script.contains("FW_ENTRY='toolbar'"))
        XCTAssertTrue(script.contains("'/bin/ls' '-la'"))
        XCTAssertTrue(script.contains("rm -f -- \"$0\""))
        XCTAssertTrue(script.contains("exec \"${SHELL:-/bin/zsh}\" -l"))
        // 清屏与「模拟键入」用的续行格式都不再出现
        XCTAssertFalse(script.contains("clear"))
        XCTAssertFalse(script.contains("\\\n"))
    }

    func testTerminalOnlyScriptJustChangesDirectory() {
        let script = TerminalLaunchScript.contents(path: "", args: [],
                                                   currentDir: "/Users/a/b",
                                                   selected: [], entry: "toolbar")

        XCTAssertTrue(script.contains("cd '/Users/a/b' || true"))
        XCTAssertFalse(script.contains("FW_CURRENT_DIR"))
        XCTAssertFalse(script.contains("'/bin/"))
        XCTAssertTrue(script.contains("exec \"${SHELL:-/bin/zsh}\" -l"))
    }

    func testShellQuoteEscapesSingleQuotes() {
        XCTAssertEqual(TerminalLaunchScript.shellQuote("/Users/a/it's"), "'/Users/a/it'\\''s'")

        let script = TerminalLaunchScript.contents(path: "/bin/echo", args: ["a'b"],
                                                   currentDir: "/Users/a/it's",
                                                   selected: [], entry: "contextMenu")
        XCTAssertTrue(script.contains("cd '/Users/a/it'\\''s' || true"))
        XCTAssertTrue(script.contains("'/bin/echo' 'a'\\''b'"))
    }

    func testScriptFileIsExecutableAndSelfDeleting() throws {
        let url = try TerminalLaunchScript.make(path: "/bin/echo", args: ["ok"],
                                                currentDir: "", selected: [], entry: "toolbar")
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
}
