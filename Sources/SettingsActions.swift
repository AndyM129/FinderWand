import Foundation

/// 设置页需要复用菜单栏已有的安装、更新和插件管理流程，避免出现两套行为。
struct SettingsActions {
    let checkForUpdates: () -> Void
    let newPlugin: () -> Void
    let installFromGitHub: () -> Void
    let installFromDirectory: () -> Void
    let showPluginDetail: (PluginService.InstalledPlugin) -> Void
    let exportPlugin: (URL) -> Void
    let uninstallPlugin: (URL) -> Void
    let generateToolbarButton: (PluginService.InstalledPlugin) -> Void
    let removeToolbarButton: (PluginService.InstalledPlugin) -> Void
}
