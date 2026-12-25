import AppKit
import UniformTypeIdentifiers

/// 菜单栏控制器
/// 负责创建并管理菜单栏状态项（NSStatusItem）及其下拉菜单与菜单动作。
final class MenuBarController: NSObject {

    /// 菜单栏状态项，需强引用持有，否则会被释放导致图标消失
    private let statusItem: NSStatusItem

    /// 插件详情窗口控制器（打开时强引用持有，关闭后释放）
    private var detailWindowController: PluginDetailWindowController?

    /// 软件更新窗口控制器（打开时强引用持有，关闭后释放）
    private var updateWindowController: UpdateWindowController?

    /// 打开设置窗口由 AppDelegate 持有并管理，避免菜单栏控制器承担窗口生命周期。
    private let openSettings: () -> Void
    private let openInstalledPlugin: (String) -> Void
    private let canInstallUpdateAutomatically: () -> Bool
    private let canInstallUpdate: () -> Bool
    static let pluginsDidChangeNotification = Notification.Name("FinderWandPluginsDidChange")

    init(openSettings: @escaping () -> Void, openInstalledPlugin: @escaping (String) -> Void,
         canInstallUpdateAutomatically: @escaping () -> Bool, canInstallUpdate: @escaping () -> Bool) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.openSettings = openSettings
        self.openInstalledPlugin = openInstalledPlugin
        self.canInstallUpdateAutomatically = canInstallUpdateAutomatically
        self.canInstallUpdate = canInstallUpdate
        super.init()
        configureButton()

        // 菜单设为持久实例并设代理，每次打开前重新填充，保证插件启用态等动态信息实时
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        populateMenu(menu)

        // 点击「有新版本」通知：重新检查并弹出更新窗口
        UserNotifier.shared.register(action: UpdateChecker.showUpdateAction) { [weak self] in
            self?.checkForUpdates()
        }
        UpdateChecker.shared.onAutomaticCheck = { [weak self] in
            self?.runUpdateCheck(automatic: true)
        }
    }

    /// 配置菜单栏按钮图标
    private func configureButton() {
        guard let button = statusItem.button else { return }

        // 优先使用资源目录中的品牌模板图标（随深浅色自适应），找不到再回退系统符号
        if let icon = NSImage(named: "MenuBarIconTemplate") {
            icon.isTemplate = true
            button.image = icon
        } else {
            button.image = NSImage(systemSymbolName: "wand.and.stars",
                                   accessibilityDescription: "FinderWand")
        }
    }

    /// 填充下拉菜单（清空后重建），每次菜单打开前调用以保证动态信息实时
    private func populateMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        // 按设计稿第 10 节的顺序；插件、工具栏等管理入口已迁入设置窗口
        menu.addItem(actionItem(title: "打开插件目录",
                                action: #selector(openPluginDirectory)))
        menu.addItem(actionItem(title: "打开应用设置…",
                                action: #selector(showSettings),
                                keyEquivalent: ","))

        menu.addItem(.separator())

        let version = NSMenuItem(title: AppInfo.displayVersion, action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        menu.addItem(actionItem(title: "立即检查更新",
                                action: #selector(checkForUpdates)))

        // 与设置页「自动检查更新」共用同一开关
        let autoUpdate = actionItem(title: "自动更新",
                                    action: #selector(toggleAutomaticUpdates))
        autoUpdate.state = AppSettings.shared.automaticUpdateChecks ? .on : .off
        menu.addItem(autoUpdate)

        let launchItem = actionItem(title: "开机启动",
                                    action: #selector(toggleLaunchAtLogin))
        launchItem.state = LoginItemManager.shared.isEnabled ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(.separator())

        menu.addItem(actionItem(title: "退出 FinderWand",
                                action: #selector(quit),
                                keyEquivalent: "q"))
    }

    @objc private func toggleAutomaticUpdates() {
        AppSettings.shared.setAutomaticUpdateChecks(!AppSettings.shared.automaticUpdateChecks)
        UpdateChecker.shared.restartAutomaticChecks()
        if let menu = statusItem.menu { populateMenu(menu) }
    }

    /// 构建一个以 self 为 target 的菜单项
    private func actionItem(title: String,
                            action: Selector,
                            keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    // MARK: - 已安装插件

    /// 「已安装插件」子菜单：展示每个插件的标题、id、版本、作者、标签、启用态与简介，并可在 Finder 中显示
    private func installedPluginsMenuItem() -> NSMenuItem {
        let plugins = PluginService.shared.installedPlugins()

        let parent = NSMenuItem(title: "已安装插件（\(plugins.count)）", action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        guard !plugins.isEmpty else {
            let empty = NSMenuItem(title: "暂无插件", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
            parent.submenu = submenu
            return parent
        }

        for plugin in plugins {
            submenu.addItem(pluginItem(for: plugin))
        }

        parent.submenu = submenu
        return parent
    }

    /// 单个插件项：标题带启用勾选态，子菜单展示详情与「在 Finder 中显示」
    private func pluginItem(for plugin: PluginService.InstalledPlugin) -> NSMenuItem {
        let metadata = plugin.metadata
        let title = metadata.title ?? plugin.id

        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        // 勾选态反映是否启用
        item.state = metadata.enabled ? .on : .off
        // 插件图标（iconUrl，网络图缓存 / 文件夹内相对图）
        item.image = PluginIconLoader.menuIcon(for: plugin)

        let detail = NSMenu()
        addInfoItem(to: detail, "ID", plugin.id)
        if let version = metadata.version { addInfoItem(to: detail, "版本", version) }
        if let author = metadata.author { addInfoItem(to: detail, "作者", author) }
        if !metadata.tags.isEmpty { addInfoItem(to: detail, "标签", metadata.tags.joined(separator: ", ")) }
        let rejection = metadata.schemaRejection(pluginID: plugin.id)
        addInfoItem(to: detail, "状态", rejection != nil ? "需升级到 v2 契约" : (metadata.enabled ? "已启用" : "已停用"))
        if let rejection {
            addInfoItem(to: detail, "升级提示", rejection)
        }
        if let description = metadata.pluginDescription { addInfoItem(to: detail, "简介", description) }

        detail.addItem(.separator())

        // 查看详情：图标、简介、预览图、作者等
        let detailItem = NSMenuItem(title: "查看详情",
                                    action: #selector(showPluginDetail(_:)),
                                    keyEquivalent: "")
        detailItem.target = self
        detailItem.representedObject = plugin
        detail.addItem(detailItem)

        // 查看说明：插件目录存在 README.md 时才提供
        let readmeURL = plugin.entryURL.deletingLastPathComponent().appendingPathComponent("README.md")
        if FileManager.default.fileExists(atPath: readmeURL.path) {
            let readmeItem = NSMenuItem(title: "查看说明",
                                        action: #selector(openPluginReadme(_:)),
                                        keyEquivalent: "")
            readmeItem.target = self
            readmeItem.representedObject = readmeURL
            detail.addItem(readmeItem)
        }

        let openItem = NSMenuItem(title: "在 Finder 中显示",
                                  action: #selector(openPluginFolder(_:)),
                                  keyEquivalent: "")
        openItem.target = self
        openItem.representedObject = plugin.entryURL.deletingLastPathComponent()
        detail.addItem(openItem)

        detail.addItem(.separator())

        // 快速切换启用/停用
        let toggleItem = NSMenuItem(title: metadata.enabled ? "停用该插件" : "启用该插件",
                                    action: #selector(togglePluginEnabled(_:)),
                                    keyEquivalent: "")
        toggleItem.target = self
        toggleItem.representedObject = plugin.entryURL
        detail.addItem(toggleItem)
        
        // 导出为 zip（分享）
        let exportItem = NSMenuItem(title: "导出为 zip…",
                                    action: #selector(exportPlugin(_:)),
                                    keyEquivalent: "")
        exportItem.target = self
        exportItem.representedObject = plugin.entryURL.deletingLastPathComponent()
        detail.addItem(exportItem)

        detail.addItem(.separator())

        // 卸载（移到废纸篓）
        let uninstallItem = NSMenuItem(title: "卸载插件…",
                                       action: #selector(uninstallPlugin(_:)),
                                       keyEquivalent: "")
        uninstallItem.target = self
        uninstallItem.representedObject = plugin.entryURL.deletingLastPathComponent()
        detail.addItem(uninstallItem)

        item.submenu = detail
        return item
    }

    /// 向菜单追加一条不可点击的「键: 值」信息项
    private func addInfoItem(to menu: NSMenu, _ key: String, _ value: String) {
        let item = NSMenuItem(title: "\(key): \(value)", action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    // MARK: - 菜单动作

    @objc private func showSettings() {
        openSettings()
    }

    /// 打开插件目录（不存在则自动创建）
    @objc private func openPluginDirectory() {
        let directory = AppInfo.pluginDirectory
        do {
            try FileManager.default.createDirectory(at: directory,
                                                    withIntermediateDirectories: true)
        } catch {
            NSLog("创建插件目录失败: \(error.localizedDescription)")
        }
        NSWorkspace.shared.open(directory)
    }

    /// 新建插件：始终使用随当前 App 发布的内置模板，保证示例与宿主契约一致。
    @objc func newPluginFromTemplate() {
        newPluginFromBundledTemplate()
    }

    /// 使用 App 内置模板新建插件（市场拉取失败时的回退）
    private func newPluginFromBundledTemplate() {
        guard let template = Bundle.main.url(forResource: "TemplatePlugin", withExtension: nil) else {
            UserNotifier.notify(title: "FinderWand", body: "⚠️ 未找到内置插件模板")
            return
        }

        placeNewPlugin(source: template, isTemp: false)
    }

    /// 把模板文件夹放入插件目录（同名则加时间戳后缀），通知并打开
    /// isTemp 为真时来源是临时暂存目录，用移动并清理；否则用拷贝
    private func placeNewPlugin(source: URL, isTemp: Bool) {
        let directory = AppInfo.pluginDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let baseName = source.lastPathComponent
        var destination = directory.appendingPathComponent(baseName, isDirectory: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent("\(baseName)-\(timestampSuffix())", isDirectory: true)
        }

        do {
            if isTemp {
                try FileManager.default.moveItem(at: source, to: destination)
            } else {
                try FileManager.default.copyItem(at: source, to: destination)
            }
        } catch {
            UserNotifier.notify(title: "FinderWand", body: "⚠️ 新建插件失败：\(error.localizedDescription)")
            if isTemp { PluginInstaller.cleanup(source.deletingLastPathComponent()) }
            return
        }

        if isTemp { PluginInstaller.cleanup(source.deletingLastPathComponent()) }

        UserNotifier.notify(title: "FinderWand", body: "✨ 已新建插件「\(destination.lastPathComponent)」")
        NSWorkspace.shared.open(destination)
        NotificationCenter.default.post(name: Self.pluginsDidChangeNotification, object: nil)
        openInstalledPlugin(destination.lastPathComponent)

        if let menu = statusItem.menu { populateMenu(menu) }
    }

    /// 生成用于文件夹去重的时间戳后缀（形如 20260719131005）
    private func timestampSuffix() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMddHHmmss"
        return formatter.string(from: Date())
    }

    // MARK: - 安装插件

    /// 从插件市场安装：输入 id，从市场仓库拉取
    @objc private func installFromMarket() {
        guard let id = promptInstallInput(title: "从插件市场安装",
                                          subtitle: "请输入插件市场中要安装插件的 ID",
                                          placeholder: "插件 ID") else { return }

        UserNotifier.notify(title: "FinderWand", body: "正在从插件市场获取「\(id)」…")
        runFetch { PluginInstaller.fetchFromMarket(id: id) }
    }

    /// 从指定插件仓库安装：拉取整仓，落地文件夹名为仓库名
    @objc func installFromRepo() {
        guard let input = promptInstallInput(title: "从指定插件仓库安装",
                                            subtitle: "请输入插件仓库地址（owner/repo 或完整 GitHub 地址）",
                                            placeholder: "owner/repo") else { return }

        UserNotifier.notify(title: "FinderWand", body: "正在拉取仓库「\(input)」…")
        runFetch { PluginInstaller.fetchFromRepo(input: input) }
    }

    /// 从指定目录导入并安装：选择本地目录拷贝到插件目录
    @objc func importPluginFromDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "导入"
        panel.message = "选择要导入的插件目录"

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let source = panel.url else { return }

        UserNotifier.notify(title: "FinderWand", body: "正在导入「\(source.lastPathComponent)」…")
        runFetch { PluginInstaller.importFromDirectory(source) }
    }

    /// 弹出带输入框的对话框，返回去空白后的非空输入，取消或空返回 nil
    private func promptInstallInput(title: String, subtitle: String, placeholder: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = subtitle

        let input = EditableTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        input.placeholderString = placeholder
        alert.accessoryView = input
        alert.addButton(withTitle: "安装")
        alert.addButton(withTitle: "取消")

        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = input

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }

        let value = input.stringValue.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    /// 后台执行拉取校验，回主线程处理结果
    private func runFetch(_ fetch: @escaping () -> PluginInstaller.FetchResult) {
        DispatchQueue.global().async {
            let result = fetch()
            DispatchQueue.main.async { self.handleFetchResult(result) }
        }
    }

    /// 处理拉取与校验结果
    private func handleFetchResult(_ result: PluginInstaller.FetchResult) {
        switch result {
        case .failure(let message):
            UserNotifier.notify(title: "FinderWand", body: "⚠️ \(message)")

        case let .success(stagedURL, id, alreadyInstalled, source):
            let permissions = PluginMetadataStore.parse(entryURL: stagedURL.appendingPathComponent("main.sh")).permissions
            guard confirmPluginTrust(id: id, source: source, permissions: permissions) else {
                PluginInstaller.cleanup(stagedURL.deletingLastPathComponent())
                return
            }

            if alreadyInstalled {
                promptConflict(stagedURL: stagedURL, id: id)
            } else {
                applyInstall(id: id) {
                    PluginInstaller.installFresh(stagedURL: stagedURL, id: id)
                        ? .success
                        : .failure("无法把插件写入插件目录")
                }
            }
        }
    }

    /// 插件脚本由宿主直接执行，安装前明确展示来源与能力边界。
    private func confirmPluginTrust(id: String, source: PluginInstaller.Source, permissions: [String]) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "安装插件「\(id)」？"
        let declared = permissions.isEmpty
            ? "插件未声明所需权限。"
            : "插件声明需要：\(permissions.map(PluginPermission.displayName).joined(separator: "、"))。"
        alert.informativeText = """
        来源：\(source.displayName)

        \(declared)声明只是插件自述，声明之外的访问仍需你在系统中授权。

        FinderWand 插件可以执行本机命令并访问当前用户有权访问的文件。契约校验只说明格式兼容，不代表插件安全。请仅安装你信任的来源。\(source.installsDisabled ? "\n\n该 GitHub 插件将以停用状态安装，请查看内容后再到「已安装插件」中启用。" : "")
        """
        alert.addButton(withTitle: "安装")
        alert.addButton(withTitle: "取消")

        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// 插件已存在时的三选一处理
    private func promptConflict(stagedURL: URL, id: String) {
        let alert = NSAlert()
        alert.messageText = "插件「\(id)」已安装"
        alert.informativeText = "请选择处理方式：备份后安装会先把现有插件压缩备份再整体替换；覆盖安装仅覆盖同名文件、保留其它文件。"
        alert.addButton(withTitle: "备份后安装")
        alert.addButton(withTitle: "覆盖安装")
        alert.addButton(withTitle: "取消")

        NSApp.activate(ignoringOtherApps: true)

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            applyInstall(id: id) { PluginInstaller.backupThenReplace(stagedURL: stagedURL, id: id) }

        case .alertSecondButtonReturn:
            applyInstall(id: id) {
                PluginInstaller.overlayInstall(stagedURL: stagedURL, id: id)
                    ? .success
                    : .failure("覆盖写入插件文件失败")
            }

        default:
            PluginInstaller.cleanup(stagedURL.deletingLastPathComponent())
        }
    }

    /// 在后台执行写盘操作，回主线程通知并刷新菜单
    private func applyInstall(id: String, _ operation: @escaping () -> PluginInstaller.InstallResult) {
        DispatchQueue.global().async {
            let result = operation()
            DispatchQueue.main.async {
                switch result {
                case .success:
                    UserNotifier.notify(title: "FinderWand", body: "✅ 已安装插件「\(id)」")
                    if let menu = self.statusItem.menu { self.populateMenu(menu) }
                    NotificationCenter.default.post(name: Self.pluginsDidChangeNotification, object: nil)
                    // 更新安装可能改了标题、图标或 entries，同步已生成的工具栏按钮
                    ToolbarButtonManager.shared.syncInBackground()
                    self.openInstalledPlugin(id)
                case .failure(let message):
                    UserNotifier.notify(title: "FinderWand", body: "⚠️ 安装插件「\(id)」失败：\(message)")
                }
            }
        }
    }

    @objc private func openPluginFolder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }

        NSWorkspace.shared.open(url)
    }

    /// 打开某插件的 README.md 使用说明
    @objc private func openPluginReadme(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }

        NSWorkspace.shared.open(url)
    }

    /// 打开插件详情窗口
    @objc private func showPluginDetail(_ sender: NSMenuItem) {
        guard let plugin = sender.representedObject as? PluginService.InstalledPlugin else { return }
        showPluginDetail(plugin: plugin)
    }

    func showPluginDetail(plugin: PluginService.InstalledPlugin) {
        let controller = PluginDetailWindowController(plugin: plugin)
        detailWindowController = controller
        controller.show { [weak self] in self?.detailWindowController = nil }
    }

    /// 导出插件为 zip 到用户选择的位置（分享）
    @objc private func exportPlugin(_ sender: NSMenuItem) {
        guard let folder = sender.representedObject as? URL else { return }
        exportPlugin(folder: folder)
    }

    func exportPlugin(folder: URL) {
        let id = folder.lastPathComponent
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(id).zip"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.zip]
        panel.message = "导出插件「\(id)」为 zip"

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        DispatchQueue.global().async {
            let succeeded = PluginInstaller.exportZip(folder: folder, to: destination)
            DispatchQueue.main.async {
                if succeeded {
                    UserNotifier.notify(title: "FinderWand", body: "✅ 已导出插件「\(id)」")
                    NSWorkspace.shared.activateFileViewerSelecting([destination])
                } else {
                    UserNotifier.notify(title: "FinderWand", body: "⚠️ 导出插件「\(id)」失败")
                }
            }
        }
    }

    /// 卸载插件：确认后把插件文件夹移到废纸篓
    @objc private func uninstallPlugin(_ sender: NSMenuItem) {
        guard let folder = sender.representedObject as? URL else { return }
        uninstallPlugin(folder: folder)
    }

    func uninstallPlugin(folder: URL) {
        let id = folder.lastPathComponent
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "卸载插件「\(id)」？"
        alert.informativeText = "将把该插件文件夹移到废纸篓，可从废纸篓恢复。"
        alert.addButton(withTitle: "卸载")
        alert.addButton(withTitle: "取消")

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        DispatchQueue.global().async {
            var succeeded = false
            do {
                try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
                succeeded = true
            } catch {
                NSLog("卸载插件失败: \(error.localizedDescription)")
            }

            DispatchQueue.main.async {
                if succeeded {
                    UserNotifier.notify(title: "FinderWand", body: "🗑️ 已卸载插件「\(id)」")
                    if let menu = self.statusItem.menu { self.populateMenu(menu) }
                    NotificationCenter.default.post(name: Self.pluginsDidChangeNotification, object: nil)
                    // 仅在明确卸载成功后清理该插件的工具栏启动器。
                    ToolbarButtonManager.shared.removeUninstalledButtons(pluginID: id)
                } else {
                    UserNotifier.notify(title: "FinderWand", body: "⚠️ 卸载插件「\(id)」失败")
                }
            }
        }
    }

    /// 快速切换某插件的启用/停用（改写其 main.sh 头部的 enabled 字段）
    @objc private func togglePluginEnabled(_ sender: NSMenuItem) {
        guard let entryURL = sender.representedObject as? URL else { return }

        let metadata = PluginMetadataStore.metadata(forEntry: entryURL)
        let name = metadata.title ?? entryURL.deletingLastPathComponent().lastPathComponent
        let target = !metadata.enabled

        let succeeded = PluginMetadataStore.setEnabled(target, forEntry: entryURL)
        if succeeded {
            UserNotifier.notify(title: "FinderWand",
                                body: "\(target ? "🟢 已启用" : "🔴 已停用")插件「\(name)」")
        } else {
            UserNotifier.notify(title: "FinderWand",
                                body: "⚠️ 切换插件「\(name)」失败，请检查文件权限")
        }

        if let menu = statusItem.menu { populateMenu(menu) }
    }

    /// 关于：在浏览器打开项目 GitHub 主页
    @objc private func openAbout() {
        NSWorkspace.shared.open(AppInfo.repositoryURL)
    }

    /// 从菜单栏和设置页进入当前构建的更新流程。
    @objc func checkForUpdates() {
        MainActor.assumeIsolated {
            if SparkleUpdater.isConfigured {
                SparkleUpdater.shared.checkForUpdates()
            } else {
                runUpdateCheck(automatic: false)
            }
        }
    }

    /// 检查更新。手动检查先显示「检查中」窗口；自动检查只在发现可用版本时打扰用户。
    /// 开启「以后自动下载并安装」时，发现新版本直接进入下载阶段。
    func runUpdateCheck(automatic: Bool) {
        if let window = updateWindowController {
            window.bringToFront()
            return
        }
        let controller = UpdateWindowController()
        controller.canInstallAutomatically = canInstallUpdateAutomatically
        controller.canInstall = canInstallUpdate
        var cancelled = false
        controller.onCancelCheck = { cancelled = true }
        if !automatic {
            updateWindowController = controller
            controller.show(stage: .checking) { [weak self] in self?.updateWindowController = nil }
        }

        UpdateChecker.shared.check { [weak self] result in
            guard let self, !cancelled else { return }
            switch result {
            case .updateAvailable(let update):
                if automatic, AppSettings.shared.skippedUpdateVersion == update.version { return }
                if automatic {
                    self.updateWindowController = controller
                    controller.show(stage: .found(update)) { [weak self] in self?.updateWindowController = nil }
                } else {
                    controller.apply(.found(update))
                }
                if !AppInfo.isDevelopmentBuild, AppSettings.shared.autoInstallUpdates, update.downloadURL != nil,
                   UpdateInstaller.shared.preflightProblem() == nil {
                    controller.beginDownload(update, installAutomatically: true)
                }
            case .upToDate:
                guard !automatic else { return }
                controller.apply(.upToDate)
            case .failed(let message):
                guard !automatic else { return }
                controller.apply(.failed(message, nil))
            }
        }
    }

    /// 切换开机自动运行
    @objc private func toggleLaunchAtLogin() {
        LoginItemManager.shared.toggle()
        if let menu = statusItem.menu { populateMenu(menu) }
    }

    /// 「终端应用」子菜单：插件写 `terminal=true` 时用哪个终端运行，未安装的终端置灰
    private func terminalAppMenuItem() -> NSMenuItem {
        let parent = NSMenuItem(title: "终端应用：\(TerminalDriverRegistry.preferred.displayName)",
                                action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        for driver in TerminalDriverRegistry.all {
            let installed = driver.isInstalled
            let item = NSMenuItem(title: installed ? driver.displayName : "\(driver.displayName)（未安装）",
                                  action: installed ? #selector(selectTerminalApp(_:)) : nil,
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = driver.id
            item.state = driver.id == TerminalDriverRegistry.preferred.id ? .on : .off
            item.isEnabled = installed
            submenu.addItem(item)
        }

        parent.submenu = submenu
        return parent
    }

    /// 选择插件 `terminal=true` 时使用的终端
    @objc private func selectTerminalApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }

        TerminalDriverRegistry.setPreferred(id: id)
        if let menu = statusItem.menu { populateMenu(menu) }
    }

    /// 退出应用
    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Finder 工具栏

    /// 「Finder 工具栏」子菜单：列出声明了 `entries: [toolbar]` 的插件，可生成、重新生成、移除按钮
    private func toolbarButtonsMenuItem() -> NSMenuItem {
        let plugins = PluginService.shared.installedPlugins().filter { $0.metadata.entries.contains(.toolbar) }
        let buttons = ToolbarButtonManager.shared.buttons()

        let parent = NSMenuItem(title: "Finder 工具栏", action: nil, keyEquivalent: "")
        let submenu = NSMenu()

        if plugins.isEmpty {
            let empty = NSMenuItem(title: "暂无工具栏插件（元信息 entries 含 toolbar）", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        }

        for plugin in plugins {
            let title = plugin.metadata.title ?? plugin.id
            let button = buttons.first { $0.pluginID == plugin.id }

            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            // 勾选态表示已生成按钮
            item.state = button != nil ? .on : .off
            item.image = PluginIconLoader.menuIcon(for: plugin)

            let detail = NSMenu()
            if !plugin.metadata.enabled {
                addInfoItem(to: detail, "状态", "已停用，点击按钮不会执行")
            }
            if let rejection = plugin.metadata.schemaRejection(pluginID: plugin.id) {
                // 旧契约插件不生成/重生成按钮，但已有按钮仍可移除
                addInfoItem(to: detail, "升级提示", rejection)
                if button != nil {
                    let remove = NSMenuItem(title: "移除按钮", action: #selector(removeToolbarButton(_:)), keyEquivalent: "")
                    remove.target = self
                    remove.representedObject = plugin
                    detail.addItem(remove)
                }
            } else if let button = button {
                let reveal = NSMenuItem(title: "在 Finder 中显示按钮", action: #selector(revealToolbarButton(_:)), keyEquivalent: "")
                reveal.target = self
                reveal.representedObject = button.url
                detail.addItem(reveal)

                let regenerate = NSMenuItem(title: "重新生成按钮", action: #selector(generateToolbarButton(_:)), keyEquivalent: "")
                regenerate.target = self
                regenerate.representedObject = plugin
                detail.addItem(regenerate)

                let remove = NSMenuItem(title: "移除按钮", action: #selector(removeToolbarButton(_:)), keyEquivalent: "")
                remove.target = self
                remove.representedObject = plugin
                detail.addItem(remove)
            } else {
                let generate = NSMenuItem(title: "生成按钮…", action: #selector(generateToolbarButton(_:)), keyEquivalent: "")
                generate.target = self
                generate.representedObject = plugin
                detail.addItem(generate)
            }

            item.submenu = detail
            submenu.addItem(item)
        }

        submenu.addItem(.separator())
        submenu.addItem(actionItem(title: "打开按钮所在目录", action: #selector(openToolbarButtonDirectory)))

        parent.submenu = submenu
        return parent
    }

    /// 生成（或重新生成）按钮；首次生成时在 Finder 中选中它并提示拖入工具栏
    @objc private func generateToolbarButton(_ sender: NSMenuItem) {
        guard let plugin = sender.representedObject as? PluginService.InstalledPlugin else { return }
        generateToolbarButton(plugin: plugin)
    }

    func generateToolbarButton(plugin: PluginService.InstalledPlugin) {
        let title = plugin.metadata.title ?? plugin.id

        ToolbarButtonManager.shared.generateInBackground(plugin: plugin) { [weak self] result in
            switch result {
            case .failure(let message):
                NSLog("生成工具栏按钮失败 plugin=\(plugin.id): \(message)")
                UserNotifier.notify(title: "FinderWand", body: "⚠️ 生成工具栏按钮「\(title)」失败：\(message)")

            case .success(let url, let created):
                if created {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    self?.showToolbarGuide(title: title)
                } else {
                    UserNotifier.notify(title: "FinderWand", body: "✅ 已重新生成工具栏按钮「\(title)」")
                }
                NotificationCenter.default.post(name: Self.pluginsDidChangeNotification, object: nil)
            }
        }
    }

    /// 首次生成后的拖入指引
    private func showToolbarGuide(title: String) {
        let alert = NSAlert()
        alert.messageText = "已生成工具栏按钮「\(title)」"
        alert.informativeText = """
        已在 Finder 中选中该按钮，按住 ⌘（Command）把它拖到任意 Finder 窗口的工具栏上即可。

        • 插件只有一个菜单项时，点击按钮直接执行；有多个时弹出菜单。
        • 第一次点击时，系统会询问是否允许 FinderWand 控制「访达」，请选择「允许」，用于读取当前窗口的路径与选中项。
        • 移除：按住 ⌘ 把按钮拖出工具栏。
        """
        alert.addButton(withTitle: "好")

        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func revealToolbarButton(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }

        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// 移除按钮（移到废纸篓）；已拖到工具栏上的图标需手动拖掉
    @objc private func removeToolbarButton(_ sender: NSMenuItem) {
        guard let plugin = sender.representedObject as? PluginService.InstalledPlugin else { return }
        removeToolbarButton(plugin: plugin)
    }

    func removeToolbarButton(plugin: PluginService.InstalledPlugin) {
        let title = plugin.metadata.title ?? plugin.id
        ToolbarButtonManager.shared.remove(pluginID: plugin.id) { removed in
            if removed {
                UserNotifier.notify(title: "FinderWand",
                                    body: "🗑️ 已移除工具栏按钮「\(title)」，工具栏上的图标请按住 ⌘ 拖出")
            } else {
                UserNotifier.notify(title: "FinderWand", body: "⚠️ 移除工具栏按钮「\(title)」失败")
            }
            NotificationCenter.default.post(name: Self.pluginsDidChangeNotification, object: nil)
        }
    }

    @objc private func openToolbarButtonDirectory() {
        let directory = ToolbarButtonManager.shared.directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }
}

// MARK: - NSMenuDelegate

extension MenuBarController: NSMenuDelegate {

    /// 菜单每次打开前重新填充，保证插件启用态、版本、开机自启勾选等动态信息实时
    func menuNeedsUpdate(_ menu: NSMenu) {
        populateMenu(menu)
    }
}

/// 支持标准编辑快捷键（剪切/复制/粘贴/全选）的输入框
/// 菜单栏 App（LSUIElement）没有主菜单，`NSAlert` 里的普通 `NSTextField` 收不到 Cmd+V 等快捷键，
/// 这里通过 `performKeyEquivalent` 手动派发编辑动作以支持粘贴。
final class EditableTextField: NSTextField {

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let isCommand = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
        if event.type == .keyDown, isCommand {
            switch event.charactersIgnoringModifiers {
            case "x": if NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self) { return true }
            case "c": if NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self) { return true }
            case "v": if NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self) { return true }
            case "a": if NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: nil, from: self) { return true }
            default: break
            }
        }

        return super.performKeyEquivalent(with: event)
    }
}
