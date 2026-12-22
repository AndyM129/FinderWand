import Foundation

/// 设置页中的一级路由。
enum SettingsPage: String, CaseIterable {
    case general
    case plugins
    case permissions
    case advanced
    case help
    case about

    var title: String {
        switch self {
        case .general: return "通用"
        case .plugins: return "插件"
        case .permissions: return "权限与扩展"
        case .advanced: return "高级"
        case .help: return "帮助与反馈"
        case .about: return "关于与更新"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .plugins: return "puzzlepiece.extension"
        case .permissions: return "lock.shield"
        case .advanced: return "wrench.and.screwdriver"
        case .help: return "questionmark.circle"
        case .about: return "info.circle"
        }
    }
}

/// 设置页中的具体位置。插件详情属于插件页的子页面。
enum SettingsRoute: Equatable {
    case page(SettingsPage)
    case pluginDetail(String)
    case diagnosticReports

    var rootPage: SettingsPage {
        switch self {
        case .page(let page): return page
        case .pluginDetail: return .plugins
        case .diagnosticReports: return .help
        }
    }
}

/// 独立于 AppKit 的设置页历史，便于验证前进与后退边界。
struct SettingsNavigationHistory {
    private(set) var entries: [SettingsRoute] = [.page(.general)]
    private(set) var index = 0

    var current: SettingsRoute { entries[index] }
    var canGoBack: Bool { index > 0 }
    var canGoForward: Bool { index < entries.count - 1 }

    mutating func navigate(to route: SettingsRoute) {
        guard route != current else { return }
        entries = Array(entries.prefix(index + 1))
        entries.append(route)
        index = entries.count - 1
    }

    @discardableResult
    mutating func goBack() -> SettingsRoute? {
        guard canGoBack else { return nil }
        index -= 1
        return current
    }

    @discardableResult
    mutating func goForward() -> SettingsRoute? {
        guard canGoForward else { return nil }
        index += 1
        return current
    }
}
