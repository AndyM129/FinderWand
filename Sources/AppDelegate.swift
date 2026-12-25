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

    /// 菜单栏应用也需要注册主菜单，AppKit 才能将标准快捷键交给当前窗口及其响应链。
    func installMainMenu(on application: NSApplication) {
        let menu = NSMenu()

        func addMenu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let submenu = NSMenu(title: title)
            menu.addItem(item)
            item.submenu = submenu
            return submenu
        }

        let appMenu = addMenu("FinderWand")
        appMenu.addItem(withTitle: "退出 FinderWand…", action: #selector(confirmQuit), keyEquivalent: "q").target = self

        let fileMenu = addMenu("文件")
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let editMenu = addMenu("编辑")
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
        application.mainMenu = menu
    }

    @objc private func confirmQuit() {
        guard NSApp.modalWindow == nil, NSApp.keyWindow?.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = "退出 FinderWand？"
        let quit = alert.addButton(withTitle: "退出")
        let cancel = alert.addButton(withTitle: "取消")
        quit.keyEquivalent = ""
        cancel.keyEquivalent = "\r"
        if alert.runModal() == .alertFirstButtonReturn {
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        settingsWindowController.canLeaveCurrentPage() ? .terminateNow : .terminateCancel
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // 独立测试包只运行更新器，避免修改日常开发版的插件、权限和登录项状态。
        if Bundle.main.bundleIdentifier == "io.github.andym129.sparkle-test.finder-wand",
           SparkleUpdater.isConfigured {
            SparkleUpdater.shared.start { true }
            SparkleUpdater.shared.checkForUpdates()
            return
        }
        #endif
        ToolbarButtonManager.shared.start()
        menuBarController = MenuBarController(openSettings: { [weak self] in
            self?.settingsWindowController.showSettings()
        }, openInstalledPlugin: { [weak self] id in
            self?.settingsWindowController.showInstalledPlugin(id: id)
        }, canInstallUpdateAutomatically: { [weak self] in
            self?.settingsWindowController.hasUnsavedChanges == false
        }, canInstallUpdate: { [weak self] in
            self?.settingsWindowController.canLeaveCurrentPage() == true
        })
        // 监听 Finder Sync 扩展的菜单构建与动作请求
        PluginService.shared.start()
        // 监听 Finder 工具栏按钮的点击
        ToolbarActionHandler.shared.start()
        // 配置系统通知（设置代理 + 申请权限），确保前台也能弹出横幅
        UserNotifier.shared.configure()
        ToolbarOptionInterceptor.shared.start()
        // 刚由一键更新换上的新版本：提示已更新
        UpdateInstaller.shared.announceIfUpdated()
        // 首次运行默认开启开机自启
        LoginItemManager.shared.enableOnFirstRunIfNeeded()
        // 自动静默检查更新，发现新版本时通知
        if SparkleUpdater.isConfigured {
            SparkleUpdater.shared.start { [weak self] in
                self?.settingsWindowController.canLeaveCurrentPage() == true
            }
        } else {
            UpdateChecker.shared.restartAutomaticChecks()
        }

        #if DEBUG
        if UserDefaults.standard.bool(forKey: "FWDebugShowSettingsOnLaunch") {
            settingsWindowController.showSettings()
        }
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
