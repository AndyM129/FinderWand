import AppKit
import ApplicationServices
import FinderSync
import UserNotifications

/// 设置页通用卡片布局。各页面只描述内容和动作，避免重复实现视觉规范。
class SettingsPageViewController: NSViewController {
    private let content = NSStackView()
    private var currentGroup: NSStackView?
    private var didSetInitialScrollPosition = false

    override func loadView() {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.contentView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: SettingsLayout.headerFadeHeight, left: 0,
                                                bottom: SettingsLayout.contentBottomInset, right: 0)
        scrollView.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

        let document = FlippedView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 0
        content.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: document.topAnchor),
            content.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: SettingsLayout.contentHorizontalInset),
            content.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -SettingsLayout.contentHorizontalInset),
            content.bottomAnchor.constraint(lessThanOrEqualTo: document.bottomAnchor)
        ])
        scrollView.documentView = document
        view = scrollView
        buildContent()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard let scrollView = view as? NSScrollView, let document = scrollView.documentView else { return }
        let width = scrollView.contentSize.width
        document.frame.size.width = width
        document.frame.size.height = max(scrollView.contentSize.height, content.fittingSize.height)
        if !didSetInitialScrollPosition {
            didSetInitialScrollPosition = true
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: -scrollView.contentInsets.top))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    func buildContent() {}

    func addSection(_ title: String) {
        let label = SettingsLabel(title)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = SettingsTheme.secondaryText
        if !content.arrangedSubviews.isEmpty {
            content.setCustomSpacing(24, after: content.arrangedSubviews.last!)
        }
        content.addArrangedSubview(label)
        content.setCustomSpacing(10, after: label)

        let group = NSStackView()
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = 0
        group.wantsLayer = true
        group.layer?.backgroundColor = SettingsTheme.cardBackground.cgColor
        group.layer?.cornerRadius = 16
        group.layer?.masksToBounds = true
        group.translatesAutoresizingMaskIntoConstraints = false
        content.addArrangedSubview(group)
        group.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        currentGroup = group
    }

    @discardableResult
    func addCard(title: String, subtitle: String, control: NSView? = nil,
                 subtitleLines: Int = 1, onClick: (() -> Void)? = nil) -> NSView {
        if currentGroup == nil { addSection("") }
        guard let group = currentGroup else { return NSView() }
        if !group.arrangedSubviews.isEmpty { addSeparator(to: group) }

        let card = SettingsCardView()
        card.onClick = onClick
        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(equalToConstant: subtitleLines > 1 ? 86 : 74).isActive = true

        let titleLabel = SettingsLabel(title)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = SettingsTheme.primaryText
        let subtitleLabel = SettingsLabel(subtitle)
        subtitleLabel.font = .systemFont(ofSize: 12)
        subtitleLabel.textColor = SettingsTheme.secondaryText
        subtitleLabel.usesSingleLineMode = subtitleLines == 1
        subtitleLabel.maximumNumberOfLines = subtitleLines
        subtitleLabel.lineBreakMode = subtitleLines == 1 ? .byTruncatingMiddle : .byTruncatingTail
        subtitleLabel.cell?.truncatesLastVisibleLine = true
        if subtitleLines > 1 {
            subtitleLabel.cell?.wraps = true
            subtitleLabel.cell?.isScrollable = false
        }

        let copy = NSStackView(views: [titleLabel, subtitleLabel])
        copy.orientation = .vertical
        copy.alignment = .leading
        copy.spacing = 3
        copy.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(copy)

        var constraints = [
            copy.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 22),
            copy.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            subtitleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 430)
        ]
        if let control {
            control.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(control)
            constraints += [
                copy.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -24),
                control.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22),
                control.centerYAnchor.constraint(equalTo: card.centerYAnchor)
            ]
        } else {
            constraints.append(copy.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -22))
        }
        NSLayoutConstraint.activate(constraints)
        group.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
        return card
    }

    private func addSeparator(to group: NSStackView) {
        let container = NSView()
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = SettingsTheme.divider.cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)
        group.addArrangedSubview(container)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalTo: group.widthAnchor),
            container.heightAnchor.constraint(equalToConstant: 1),
            line.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            line.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            line.topAnchor.constraint(equalTo: container.topAnchor),
            line.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    func button(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .regular
        return button
    }

    func buttons(_ items: [(String, Selector)]) -> NSStackView {
        let stack = NSStackView(views: items.map { button($0.0, action: $0.1) })
        stack.orientation = .horizontal
        stack.spacing = 8
        return stack
    }

    func rebuild() {
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        currentGroup = nil
        buildContent()
        view.needsLayout = true
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class SettingsCardView: NSView {
    var onClick: (() -> Void)?

    override func mouseUp(with event: NSEvent) {
        guard onClick != nil else { return super.mouseUp(with: event) }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onClick?()
    }

    override func resetCursorRects() {
        if onClick != nil { addCursorRect(bounds, cursor: .pointingHand) }
    }
}

/// 设置页中的普通说明文字只用于展示，不进入文本选择或编辑状态。
final class SettingsLabel: NSTextField {
    init(_ text: String) {
        super.init(frame: .zero)
        stringValue = text
        isEditable = false
        isSelectable = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        maximumNumberOfLines = 1
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class PluginsSettingsViewController: SettingsPageViewController {
    private let actions: SettingsActions
    private let onSelectPlugin: (PluginService.InstalledPlugin) -> Void

    init(actions: SettingsActions, onSelectPlugin: @escaping (PluginService.InstalledPlugin) -> Void) {
        self.actions = actions
        self.onSelectPlugin = onSelectPlugin
        super.init(nibName: nil, bundle: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: MenuBarController.pluginsDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func buildContent() {
        addSection("插件管理")
        addCard(title: "插件目录",
                subtitle: AppInfo.pluginDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                control: buttons([("在 Finder 中显示", #selector(openPluginDirectory)), ("刷新", #selector(refresh))]))
        addCard(title: "新增插件", subtitle: "GitHub 来源默认以停用状态安装，请检查后再启用。",
                control: buttons([("新建", #selector(newPlugin)), ("GitHub", #selector(installGitHub)), ("本地目录", #selector(installDirectory))]))

        let plugins = PluginService.shared.installedPlugins()
        addSection("已安装插件（\(plugins.count)）")
        if plugins.isEmpty {
            addCard(title: "暂无插件", subtitle: "通过上方“新建”、“GitHub”或“本地目录”添加插件。")
        }
        for plugin in plugins {
            let metadata = plugin.metadata
            let version = metadata.version.map { "v\($0)" } ?? "未标注版本"
            let status = metadata.schemaRejection(pluginID: plugin.id) == nil ? version : "需升级到 v2 契约"
            let description = metadata.pluginDescription.map { " · \($0)" } ?? ""
            addCard(title: metadata.title ?? plugin.id,
                    subtitle: "\(status) · \(plugin.id)\(description)",
                    control: pluginControls(plugin),
                    subtitleLines: 2) { [weak self] in self?.onSelectPlugin(plugin) }
        }
    }

    private func pluginControls(_ plugin: PluginService.InstalledPlugin) -> NSView {
        let toggle = NSSwitch()
        toggle.state = plugin.metadata.enabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(togglePlugin(_:))
        toggle.identifier = NSUserInterfaceItemIdentifier(plugin.entryURL.path)
        return toggle
    }

    @objc private func newPlugin() { actions.newPlugin() }
    @objc private func installGitHub() { actions.installFromGitHub() }
    @objc private func installDirectory() { actions.installFromDirectory() }

    @objc private func openPluginDirectory() {
        try? FileManager.default.createDirectory(at: AppInfo.pluginDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppInfo.pluginDirectory)
    }

    @objc private func refresh() { DispatchQueue.main.async { self.rebuild() } }

    @objc private func togglePlugin(_ sender: NSSwitch) {
        guard let path = sender.identifier?.rawValue else { return }
        let succeeded = PluginMetadataStore.setEnabled(sender.state == .on, forEntry: URL(fileURLWithPath: path))
        if !succeeded {
            sender.state = sender.state == .on ? .off : .on
            NSSound.beep()
        } else {
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: nil)
        }
    }
}

final class PluginDetailSettingsViewController: SettingsPageViewController {
    private let plugin: PluginService.InstalledPlugin
    private let actions: SettingsActions

    init(plugin: PluginService.InstalledPlugin, actions: SettingsActions) {
        self.plugin = plugin
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func buildContent() {
        let metadata = plugin.metadata
        addSection("插件信息")
        addCard(title: "版本", subtitle: metadata.version.map { "v\($0)" } ?? "未标注")
        addCard(title: "ID", subtitle: plugin.id)
        addCard(title: "契约状态", subtitle: metadata.schemaRejection(pluginID: plugin.id) ?? "兼容 schema: 2", subtitleLines: 2)
        if let author = metadata.author { addCard(title: "作者", subtitle: author) }
        if !metadata.tags.isEmpty { addCard(title: "标签", subtitle: metadata.tags.joined(separator: ", ")) }
        if let description = metadata.pluginDescription { addCard(title: "简介", subtitle: description, subtitleLines: 2) }

        addSection("操作")
        let toggle = NSSwitch()
        toggle.state = metadata.enabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggleEnabled(_:))
        addCard(title: "启用插件", subtitle: "停用后不会出现在 Finder 右键菜单或工具栏执行中。", control: toggle)
        addCard(title: "插件文件", subtitle: plugin.entryURL.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                control: buttons([("在 Finder 中显示", #selector(reveal)), ("导出 ZIP", #selector(exportZip))]))
        if plugin.metadata.entries.contains(.toolbar) {
            let hasButton = ToolbarButtonManager.shared.button(for: plugin.id) != nil
            let items: [(String, Selector)] = hasButton
                ? [("重新生成", #selector(generateToolbar)), ("移除", #selector(removeToolbar))]
                : [("生成", #selector(generateToolbar))]
            addCard(title: "Finder 工具栏", subtitle: hasButton ? "已生成按钮。按住 ⌘ 可拖入或拖出 Finder 工具栏。" : "尚未生成按钮。",
                    control: buttons(items), subtitleLines: 2)
        }
        addCard(title: "卸载插件", subtitle: "插件文件夹会移到废纸篓，并同步移除失效的工具栏按钮。",
                control: button("卸载…", action: #selector(uninstall)), subtitleLines: 2)
    }

    @objc private func toggleEnabled(_ sender: NSSwitch) {
        let succeeded = PluginMetadataStore.setEnabled(sender.state == .on, forEntry: plugin.entryURL)
        if succeeded {
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: nil)
        } else {
            sender.state = sender.state == .on ? .off : .on
            NSSound.beep()
        }
    }

    @objc private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([plugin.entryURL.deletingLastPathComponent()]) }
    @objc private func exportZip() { actions.exportPlugin(plugin.entryURL.deletingLastPathComponent()) }
    @objc private func generateToolbar() { actions.generateToolbarButton(plugin) }
    @objc private func removeToolbar() { actions.removeToolbarButton(plugin) }
    @objc private func uninstall() { actions.uninstallPlugin(plugin.entryURL.deletingLastPathComponent()) }
}

final class PermissionsSettingsViewController: SettingsPageViewController {
    private var notificationStatus = "检查中…"

    override func viewWillAppear() {
        super.viewWillAppear()
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.notificationStatus = Self.notificationText(settings.authorizationStatus)
                self?.rebuild()
            }
        }
    }

    override func buildContent() {
        addSection("系统权限")
        addCard(title: "Finder 扩展", subtitle: FIFinderSyncController.isExtensionEnabled ? "已启用" : "未启用，右键菜单不会出现",
                control: button("打开设置", action: #selector(openExtensions)))
        addCard(title: "辅助功能", subtitle: AXIsProcessTrusted() ? "已允许" : "未允许，Finder 原生重命名和 Option 工具栏点击不可用",
                control: button("打开设置", action: #selector(openAccessibility)))
        addCard(title: "输入监控", subtitle: CGPreflightListenEventAccess() ? "已允许" : "未允许，无法拦截工具栏 Option 点击",
                control: button("打开设置", action: #selector(openInputMonitoring)))
        addCard(title: "通知", subtitle: notificationStatus, control: button("打开设置", action: #selector(openNotifications)))
        addCard(title: "自动化", subtitle: "首次控制 Finder 或终端时由系统询问",
                control: button("打开设置", action: #selector(openAutomation)))
    }

    private static func notificationText(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral: return "已允许"
        case .denied: return "已拒绝"
        case .notDetermined: return "尚未请求"
        @unknown default: return "状态未知"
        }
    }

    @objc private func openExtensions() { FIFinderSyncController.showExtensionManagementInterface() }
    @objc private func openAccessibility() { openPrivacy("Privacy_Accessibility") }
    @objc private func openInputMonitoring() { openPrivacy("Privacy_ListenEvent") }
    @objc private func openAutomation() { openPrivacy("Privacy_Automation") }
    @objc private func openNotifications() { open("x-apple.systempreferences:com.apple.Notifications-Settings.extension") }

    private func openPrivacy(_ anchor: String) {
        open("x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }

    private func open(_ value: String) {
        guard let url = URL(string: value) else { return }
        NSWorkspace.shared.open(url)
    }
}

final class AdvancedSettingsViewController: SettingsPageViewController {
    private var logSize = "计算中…"

    override func viewWillAppear() {
        super.viewWillAppear()
        PluginService.shared.logStorageSize { [weak self] size in
            self?.logSize = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
            self?.rebuild()
        }
    }

    override func buildContent() {
        addSection("运行日志")
        addCard(title: "日志目录",
                subtitle: "\(FWRunLog.defaultDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) · 当前 \(logSize)",
                control: buttons([("今日日志", #selector(openTodayLog)), ("打开目录", #selector(openLogDirectory)), ("清理", #selector(clearLogs))]))
        addCard(title: "保留天数", subtitle: "超过保留期的完整日期日志会被删除。",
                control: popup(AppSettings.logRetentionDayOptions.map { "\($0) 天" },
                               values: AppSettings.logRetentionDayOptions,
                               selected: AppSettings.shared.logRetentionDays,
                               action: #selector(changeRetention(_:))))
        addCard(title: "单文件大小", subtitle: "达到上限后按序号写入下一段日志。",
                control: popup(AppSettings.logSegmentByteOptions.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) },
                               values: AppSettings.logSegmentByteOptions,
                               selected: AppSettings.shared.logSegmentBytes,
                               action: #selector(changeSegmentSize(_:))))
        addCard(title: "日志内容", subtitle: "日志可能包含路径、选中项和插件输出。FinderWand 不会自动上传日志。")

        addSection("维护")
        addCard(title: "设置文件", subtitle: AppSettings.fileURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                control: button("在 Finder 中显示", action: #selector(revealSettings)))
        addCard(title: "恢复默认设置", subtitle: "恢复终端、插件目录、日志、更新和开机自动运行；不移动插件文件。",
                control: button("恢复…", action: #selector(resetSettings)))
    }

    private func popup(_ titles: [String], values: [Int], selected: Int, action: Selector) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        for (title, value) in zip(titles, values) {
            popup.addItem(withTitle: title)
            popup.lastItem?.representedObject = value
            if value == selected { popup.select(popup.lastItem) }
        }
        popup.target = self
        popup.action = action
        popup.controlSize = .regular
        popup.bezelStyle = .rounded
        popup.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true
        return popup
    }

    @objc private func openTodayLog() {
        let url = FWRunLog.currentLogURL
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            openLogDirectory()
        }
    }

    @objc private func openLogDirectory() {
        try? FileManager.default.createDirectory(at: FWRunLog.defaultDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(FWRunLog.defaultDirectory)
    }

    @objc private func revealSettings() {
        NSWorkspace.shared.activateFileViewerSelecting([AppSettings.fileURL])
    }

    @objc private func changeRetention(_ sender: NSPopUpButton) {
        guard let value = sender.selectedItem?.representedObject as? Int, AppSettings.shared.setLogRetentionDays(value) else { return }
        PluginService.shared.applyLogRetention()
    }

    @objc private func changeSegmentSize(_ sender: NSPopUpButton) {
        guard let value = sender.selectedItem?.representedObject as? Int else { return }
        AppSettings.shared.setLogSegmentBytes(value)
    }

    @objc private func clearLogs() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "清理全部运行日志？"
        alert.informativeText = "日志文件会被永久删除。后续运行仍会生成新日志。"
        alert.addButton(withTitle: "清理")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        PluginService.shared.clearRunLogs { [weak self] _ in
            self?.logSize = ByteCountFormatter.string(fromByteCount: 0, countStyle: .file)
            self?.rebuild()
        }
    }

    @objc private func resetSettings() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "恢复默认设置？"
        alert.informativeText = "FinderWand 会恢复终端、插件目录、日志、更新与开机自动运行设置。插件目录中的文件不会被移动或删除。"
        alert.addButton(withTitle: "恢复默认")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard AppSettings.shared.resetUserSettings() else {
            NSSound.beep()
            return
        }
        LoginItemManager.shared.enable()
        UpdateChecker.shared.restartAutomaticChecks()
        PluginService.shared.applyLogRetention()
        rebuild()
    }
}

final class HelpSettingsViewController: SettingsPageViewController {
    override func buildContent() {
        addSection("帮助")
        addCard(title: "FinderWand Wiki", subtitle: "查看安装、插件开发、Finder 工具栏和常见问题。",
                control: button("打开", action: #selector(openWiki)))
        addCard(title: "项目主页", subtitle: AppInfo.repositoryURL.absoluteString,
                control: button("打开", action: #selector(openRepository)))

        addSection("反馈")
        addCard(title: "问题反馈", subtitle: "在 GitHub Issues 中提交问题。请不要附带含隐私信息的日志。",
                control: button("新建 Issue", action: #selector(openIssues)))
    }

    @objc private func openWiki() { NSWorkspace.shared.open(AppInfo.repositoryURL.appendingPathComponent("wiki")) }
    @objc private func openRepository() { NSWorkspace.shared.open(AppInfo.repositoryURL) }
    @objc private func openIssues() { NSWorkspace.shared.open(AppInfo.repositoryURL.appendingPathComponent("issues/new")) }
}

final class AboutSettingsViewController: SettingsPageViewController {
    private let onCheckUpdates: () -> Void

    init(onCheckUpdates: @escaping () -> Void) {
        self.onCheckUpdates = onCheckUpdates
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func buildContent() {
        addSection("版本")
        addCard(title: "当前版本", subtitle: "\(AppInfo.displayVersion) · 渠道 \(AppInfo.channel)",
                control: button("立即检查更新", action: #selector(checkUpdates)))
        let automatic = NSSwitch()
        automatic.state = AppSettings.shared.automaticUpdateChecks ? .on : .off
        automatic.target = self
        automatic.action = #selector(toggleAutomaticUpdates(_:))
        addCard(title: "自动检查更新", subtitle: "发现新版本时发送通知。开发构建不会自动检查。", control: automatic)
        addCard(title: "检查频率", subtitle: "仅在自动检查开启时生效。", control: updateFrequencyPopup())
        let preview = NSSwitch()
        preview.state = AppSettings.shared.receivePreviewUpdates ? .on : .off
        preview.target = self
        preview.action = #selector(togglePreviewUpdates(_:))
        addCard(title: "接收预览版", subtitle: "正式版也会检查更新的预发布版本。", control: preview)
        addCard(title: "发布说明", subtitle: AppInfo.releaseURL.absoluteString,
                control: button("打开 Release", action: #selector(openRelease)))
        addSection("开源")
        addCard(title: "源代码", subtitle: AppInfo.repositoryURL.absoluteString,
                control: button("打开 GitHub", action: #selector(openRepository)))
    }

    @objc private func checkUpdates() { onCheckUpdates() }
    @objc private func toggleAutomaticUpdates(_ sender: NSSwitch) {
        AppSettings.shared.setAutomaticUpdateChecks(sender.state == .on)
        UpdateChecker.shared.restartAutomaticChecks()
    }

    @objc private func togglePreviewUpdates(_ sender: NSSwitch) {
        AppSettings.shared.setReceivePreviewUpdates(sender.state == .on)
    }

    private func updateFrequencyPopup() -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        for days in AppSettings.updateCheckDayOptions {
            popup.addItem(withTitle: days == 1 ? "每天" : "每 \(days) 天")
            popup.lastItem?.representedObject = days
            if days == AppSettings.shared.updateCheckIntervalDays { popup.select(popup.lastItem) }
        }
        popup.target = self
        popup.action = #selector(changeUpdateFrequency(_:))
        popup.bezelStyle = .rounded
        popup.controlSize = .regular
        popup.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true
        return popup
    }

    @objc private func changeUpdateFrequency(_ sender: NSPopUpButton) {
        guard let days = sender.selectedItem?.representedObject as? Int else { return }
        AppSettings.shared.setUpdateCheckIntervalDays(days)
        UpdateChecker.shared.restartAutomaticChecks()
    }

    @objc private func openRelease() { NSWorkspace.shared.open(AppInfo.releaseURL) }
    @objc private func openRepository() { NSWorkspace.shared.open(AppInfo.repositoryURL) }
}
