import AppKit

/// 应用委托
/// 负责在启动时创建菜单栏控制器。
final class AppDelegate: NSObject, NSApplicationDelegate {

    /// 菜单栏控制器，需强引用持有
    private var menuBarController: MenuBarController?

    /// 设置窗口控制器，关闭窗口后仍保留以维持导航位置。
    private lazy var settingsWindowController = SettingsWindowController(actions: SettingsActions(
        checkForUpdates: { [weak self] in self?.menuBarController?.checkForUpdates() },
        newPlugin: { [weak self] in self?.menuBarController?.newPluginFromTemplate() },
        installFromGitHub: { [weak self] in self?.menuBarController?.installFromRepo() },
        installFromDirectory: { [weak self] in self?.menuBarController?.importPluginFromDirectory() },
        showPluginDetail: { [weak self] plugin in self?.menuBarController?.showPluginDetail(plugin: plugin) },
        exportPlugin: { [weak self] folder in self?.menuBarController?.exportPlugin(folder: folder) },
        uninstallPlugin: { [weak self] folder in self?.menuBarController?.uninstallPlugin(folder: folder) },
        generateToolbarButton: { [weak self] plugin in self?.menuBarController?.generateToolbarButton(plugin: plugin) },
        removeToolbarButton: { [weak self] plugin in self?.menuBarController?.removeToolbarButton(plugin: plugin) }
    ))

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarController = MenuBarController { [weak self] in
            self?.settingsWindowController.showSettings()
        }
        // 监听 Finder Sync 扩展的菜单构建与动作请求
        PluginService.shared.start()
        // 监听 Finder 工具栏按钮的点击，并同步已生成的按钮（清理失效按钮、按明暗模式重绘图标）
        ToolbarActionHandler.shared.start()
        ToolbarButtonManager.shared.start()
        // 配置系统通知（设置代理 + 申请权限），确保前台也能弹出横幅
        UserNotifier.shared.configure()
        ToolbarOptionInterceptor.shared.start()
        // 刚由一键更新换上的新版本：提示已更新
        UpdateInstaller.shared.announceIfUpdated()
        // 首次运行默认开启开机自启
        LoginItemManager.shared.enableOnFirstRunIfNeeded()
        // 自动静默检查更新，发现新版本时通知
        UpdateChecker.shared.startAutomaticChecks()

        #if DEBUG
        // 调试：启动参数 `-FWDebugCheckUpdateOnLaunch YES` 时启动后直接检查更新，便于验证「软件更新」窗口
        if UserDefaults.standard.bool(forKey: "FWDebugCheckUpdateOnLaunch") {
            menuBarController?.checkForUpdates()
        }
        // 调试：`-FWDebugInspectPluginDetail <main.sh 路径>` 打开该插件详情页，把布局结果写入 /tmp 后退出
        if let path = UserDefaults.standard.string(forKey: "FWDebugInspectPluginDetail") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                let report = self?.settingsWindowController.debugInspectPluginDetail(path: path) ?? "no-controller"
                try? report.write(toFile: "/tmp/finderwand-detail-inspect.txt", atomically: true, encoding: .utf8)
                NSApp.terminate(nil)
            }
        }
        #endif
    }
}
