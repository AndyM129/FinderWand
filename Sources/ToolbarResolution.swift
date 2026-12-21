import Foundation

/// 工具栏按钮点击后的处理方式，由插件输出的菜单决定：
/// - 普通点击时，唯一有效的 `primary=true` 一级动作优先直接执行；
/// - 未声明 primary 时，只有一个一级菜单项（分隔线不计）且可执行：直接执行；
/// - 只有一个一级菜单项且带子菜单：直接弹出它的子菜单，省去多点一层；
/// - ⌥ 点击时始终弹出整份菜单。
enum ToolbarResolution {
    /// 没有可用项
    case none
    /// 直接执行该项
    case execute(MenuNode)
    /// 弹出这些菜单项
    case menu([MenuNode])

    init(_ nodes: [MenuNode], preferPrimary: Bool = false, forceMenu: Bool = false) {
        let items = nodes.filter { !$0.isSeparator }
        guard let only = items.first else {
            self = .none
            return
        }

        if forceMenu {
            self = .menu(nodes)
            return
        }

        if preferPrimary {
            let primaryItems = items.filter { $0.isPrimary && $0.enabled && $0.action != nil && $0.children.isEmpty }
            if primaryItems.count == 1, let primary = primaryItems.first {
                self = .execute(primary)
                return
            }
        }

        guard items.count == 1 else {
            self = .menu(nodes)
            return
        }

        if !only.children.isEmpty {
            self = .menu(only.children)
        } else if only.enabled, only.action != nil {
            self = .execute(only)
        } else {
            self = .menu(nodes)
        }
    }
}
