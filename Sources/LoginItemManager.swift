import Foundation
import ServiceManagement

/// 开机自启管理（基于 SMAppService，macOS 13+）
/// 将主 App 注册为登录项，使其常驻运行（Finder Sync 扩展依赖主 App 处理菜单构建与脚本执行）。
final class LoginItemManager {

    static let shared = LoginItemManager()

    private let service = SMAppService.mainApp
    private let firstRunKey = "FWDidInitLoginItem"

    /// 当前是否已启用开机自启
    var isEnabled: Bool {
        service.status == .enabled
    }

    /// 启用开机自启；失败时返回原因
    @discardableResult
    func enable() -> String? {
        do {
            try service.register()
            return nil
        } catch {
            NSLog("开机自启注册失败: \(error.localizedDescription)")
            return error.localizedDescription
        }
    }

    /// 关闭开机自启；失败时返回原因
    @discardableResult
    func disable() -> String? {
        do {
            try service.unregister()
            return nil
        } catch {
            NSLog("开机自启注销失败: \(error.localizedDescription)")
            return error.localizedDescription
        }
    }

    /// 切换开机自启状态
    @discardableResult
    func toggle() -> String? {
        isEnabled ? disable() : enable()
    }

    /// 首次运行时默认开启（仅执行一次）
    func enableOnFirstRunIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: firstRunKey) else { return }

        enable()
        defaults.set(true, forKey: firstRunKey)
    }
}
