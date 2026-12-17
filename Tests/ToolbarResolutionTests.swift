import XCTest

/// 工具栏按钮点击后「直接执行 / 弹菜单」的判定测试
final class ToolbarResolutionTests: XCTestCase {

    func testSingleActionExecutesDirectly() {
        let nodes = PluginOutputParser.parse("""
        ---
        在终端打开 | terminal=true split=true
        """)

        guard case let .execute(node) = ToolbarResolution(nodes) else {
            return XCTFail("只有一个可执行的一级项时应直接执行")
        }
        XCTAssertEqual(node.title, "在终端打开")
    }

    func testMultipleItemsShowMenu() {
        let nodes = PluginOutputParser.parse("""
        A | bash=/usr/bin/true
        B | bash=/usr/bin/true
        """)

        guard case let .menu(items) = ToolbarResolution(nodes) else {
            return XCTFail("多个一级项时应弹出菜单")
        }
        XCTAssertEqual(items.map(\.title), ["A", "B"])
    }

    func testPrimaryActionExecutesDirectlyAmongMultipleItems() {
        let nodes = PluginOutputParser.parse("""
        默认动作 | bash=/usr/bin/true primary=true
        更多操作 | bash=/usr/bin/false
        """)

        guard case let .execute(node) = ToolbarResolution(nodes, preferPrimary: true) else {
            return XCTFail("多个一级项中唯一有效 primary 应直接执行")
        }
        XCTAssertEqual(node.title, "默认动作")
    }

    func testOptionClickAlwaysShowsFullMenu() {
        let nodes = PluginOutputParser.parse("默认动作 | bash=/usr/bin/true primary=true")

        guard case let .menu(items) = ToolbarResolution(nodes, preferPrimary: false, forceMenu: true) else {
            return XCTFail("⌥ 点击应显示完整菜单")
        }
        XCTAssertEqual(items.map(\.title), ["默认动作"])
    }

    func testSingleItemWithChildrenShowsItsSubmenu() {
        let nodes = PluginOutputParser.parse("""
        分组
        --子项 1 | bash=/usr/bin/true
        --子项 2
        ----孙项 | bash=/usr/bin/true
        """)

        guard case let .menu(items) = ToolbarResolution(nodes) else {
            return XCTFail("唯一一级项带子菜单时应弹出其子菜单")
        }
        XCTAssertEqual(items.map(\.title), ["子项 1", "子项 2"])
        XCTAssertEqual(items[1].children.map(\.title), ["孙项"])
    }

    func testEmptyOrDisabledOnlyItem() {
        guard case .none = ToolbarResolution(PluginOutputParser.parse("---\n")) else {
            return XCTFail("没有菜单项时应为 none")
        }

        guard case .menu = ToolbarResolution(PluginOutputParser.parse("置灰 | bash=/usr/bin/true disabled=true")) else {
            return XCTFail("唯一一级项不可执行时应弹出菜单展示它")
        }
    }
}
