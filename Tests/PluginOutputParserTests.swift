import XCTest

/// 插件输出协议（xbar 精简子集）解析测试
final class PluginOutputParserTests: XCTestCase {

    func testEmptyOutputProducesNoItems() {
        XCTAssertTrue(PluginOutputParser.parse("").isEmpty)
        XCTAssertTrue(PluginOutputParser.parse("\n  \n").isEmpty)
    }

    func testNestedLevels() {
        let nodes = PluginOutputParser.parse("""
        一级
        --二级 A
        ----三级
        --二级 B
        另一个一级
        """)

        XCTAssertEqual(nodes.map(\.title), ["一级", "另一个一级"])
        XCTAssertEqual(nodes[0].children.map(\.title), ["二级 A", "二级 B"])
        XCTAssertEqual(nodes[0].children[0].children.map(\.title), ["三级"])
    }

    func testSeparatorsByDepth() {
        let nodes = PluginOutputParser.parse("""
        A
        --A1
        -----
        --A2
        ---
        B
        """)

        XCTAssertEqual(nodes.count, 3)
        XCTAssertTrue(nodes[1].isSeparator)
        XCTAssertEqual(nodes[0].children.count, 3)
        XCTAssertTrue(nodes[0].children[1].isSeparator)
    }

    func testBashActionWithParamsAndTerminal() {
        let nodes = PluginOutputParser.parse(#"运行 | bash="/tmp/my script.sh" param0=--flag param1="a b" terminal=true"#)

        guard case let .bash(command)? = nodes.first?.action else {
            return XCTFail("应解析为 bash 动作")
        }

        XCTAssertEqual(nodes.first?.title, "运行")
        XCTAssertEqual(command.path, "/tmp/my script.sh")
        XCTAssertEqual(command.args, ["--flag", "a b"])
        XCTAssertEqual(command.terminal, .followSetting)
        XCTAssertTrue(command.notifyOnFailure)
        XCTAssertFalse(command.finderRename)
    }

    func testShellAliasAndPositionalParamsStopAtGap() {
        let nodes = PluginOutputParser.parse("X | shell=/bin/echo param0=a param2=c")

        guard case let .bash(command)? = nodes.first?.action else {
            return XCTFail("应解析为 bash 动作")
        }

        XCTAssertEqual(command.path, "/bin/echo")
        XCTAssertEqual(command.args, ["a"])
        XCTAssertNil(command.terminal)
    }

    func testTerminalChoiceAndNotify() {
        let nodes = PluginOutputParser.parse("""
        A | bash=/bin/echo terminal=iterm
        B | bash=/bin/echo terminal=Terminal
        C | bash=/bin/echo terminal=false notify=false
        """)

        let commands: [BashCommand] = nodes.compactMap {
            if case let .bash(command)? = $0.action { return command }
            return nil
        }

        XCTAssertEqual(commands.map(\.terminal), [.specific("iterm"), .specific("terminal"), nil])
        XCTAssertEqual(commands.map(\.notifyOnFailure), [true, true, false])
    }

    func testSplitDirection() {
        let nodes = PluginOutputParser.parse("""
        A | bash=/usr/bin/true terminal=true split=true
        B | bash=/usr/bin/true terminal=true split=Vertical
        C | bash=/usr/bin/true terminal=iterm split=horizontal
        D | bash=/usr/bin/true terminal=true split=center
        E | bash=/usr/bin/true terminal=true split=false
        F | bash=/usr/bin/true terminal=true
        """)

        let commands: [BashCommand] = nodes.compactMap {
            if case let .bash(command)? = $0.action { return command }
            return nil
        }

        XCTAssertEqual(commands.map(\.split), [.vertical, .vertical, .horizontal, .center, nil, nil])
    }

    func testTerminalWithoutBashOnlyChangesDirectory() {
        let nodes = PluginOutputParser.parse("""
        在终端打开 | terminal=iterm split=horizontal
        无动作 | split=true
        """)

        guard case let .bash(command)? = nodes[0].action else {
            return XCTFail("只有 terminal= 时应解析为打开终端")
        }

        XCTAssertEqual(command.path, "")
        XCTAssertEqual(command.terminal, .specific("iterm"))
        XCTAssertEqual(command.split, .horizontal)
        XCTAssertNil(nodes[1].action)
    }

    func testHrefDisabledAndIcons() {
        let nodes = PluginOutputParser.parse("""
        链接 | href=https://example.com sfimage=link
        置灰 | disabled=true image=icon.png
        """)

        guard case let .href(url)? = nodes[0].action else {
            return XCTFail("应解析为 href 动作")
        }

        XCTAssertEqual(url, "https://example.com")
        XCTAssertEqual(nodes[0].sfimage, "link")
        XCTAssertTrue(nodes[0].enabled)
        XCTAssertFalse(nodes[1].enabled)
        XCTAssertEqual(nodes[1].image, "icon.png")
    }

    func testPrimaryFlag() {
        let nodes = PluginOutputParser.parse("默认动作 | bash=/usr/bin/true primary=true")

        XCTAssertTrue(nodes[0].isPrimary)
    }

    func testFinderRenameCapability() {
        let nodes = PluginOutputParser.parse("新建 | bash=/bin/true finderRename=true")

        guard case let .bash(command)? = nodes.first?.action else {
            return XCTFail("应解析为 bash 动作")
        }

        XCTAssertTrue(command.finderRename)
    }

    func testTitleWithoutParams() {
        let nodes = PluginOutputParser.parse("  只有标题  ")

        XCTAssertEqual(nodes.first?.title, "只有标题")
        XCTAssertNil(nodes.first?.action)
    }
}
