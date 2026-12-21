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
    func addCard(title: String, subtitle: String, control: NSView? = nil) -> NSView {
        if currentGroup == nil { addSection("") }
        guard let group = currentGroup else { return NSView() }
        if !group.arrangedSubviews.isEmpty { addSeparator(to: group) }

        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(equalToConstant: 74).isActive = true

        let titleLabel = SettingsLabel(title)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = SettingsTheme.primaryText
        let subtitleLabel = SettingsLabel(subtitle)
        subtitleLabel.font = .systemFont(ofSize: 12)
        subtitleLabel.textColor = SettingsTheme.secondaryText
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        subtitleLabel.cell?.truncatesLastVisibleLine = true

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
    override func buildContent() {
        addSection("插件管理")
        addCard(title: "插件目录",
                subtitle: AppInfo.pluginDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                control: buttons([("在 Finder 中显示", #selector(openPluginDirectory)), ("刷新", #selector(refresh))]))

        let plugins = PluginService.shared.installedPlugins()
        addSection("已安装插件（\(plugins.count)）")
        if plugins.isEmpty {
            addCard(title: "暂无插件", subtitle: "可通过菜单栏的“安装插件”或“新建自定义插件”添加。")
        }
        for plugin in plugins {
            let metadata = plugin.metadata
            let toggle = NSSwitch()
            toggle.state = metadata.enabled ? .on : .off
            toggle.target = self
            toggle.action = #selector(togglePlugin(_:))
            toggle.identifier = NSUserInterfaceItemIdentifier(plugin.entryURL.path)
            let version = metadata.version.map { "v\($0)" } ?? "未标注版本"
            let status = metadata.schemaRejection(pluginID: plugin.id) == nil ? version : "需升级到 v2 契约"
            let description = metadata.pluginDescription.map { " · \($0)" } ?? ""
            addCard(title: metadata.title ?? plugin.id, subtitle: "\(status) · \(plugin.id)\(description)", control: toggle)
        }
    }

    @objc private func openPluginDirectory() {
        try? FileManager.default.createDirectory(at: AppInfo.pluginDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppInfo.pluginDirectory)
    }

    @objc private func refresh() { rebuild() }

    @objc private func togglePlugin(_ sender: NSSwitch) {
        guard let path = sender.identifier?.rawValue else { return }
        let succeeded = PluginMetadataStore.setEnabled(sender.state == .on, forEntry: URL(fileURLWithPath: path))
        if !succeeded {
            sender.state = sender.state == .on ? .off : .on
            NSSound.beep()
        }
    }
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
    override func buildContent() {
        addSection("运行日志")
        addCard(title: "日志目录",
                subtitle: "\(FWRunLog.defaultDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) · 保留 \(FWRunLog.retentionDays) 天，单文件 1 MiB",
                control: buttons([("打开今日日志", #selector(openTodayLog)), ("打开目录", #selector(openLogDirectory))]))
        addCard(title: "日志内容", subtitle: "日志可能包含路径、选中项和插件输出。FinderWand 不会自动上传日志。")

        addSection("配置")
        addCard(title: "设置文件", subtitle: AppSettings.fileURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                control: button("在 Finder 中显示", action: #selector(revealSettings)))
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
        addCard(title: "发布说明", subtitle: AppInfo.releaseURL.absoluteString,
                control: button("打开 Release", action: #selector(openRelease)))
        addSection("开源")
        addCard(title: "源代码", subtitle: AppInfo.repositoryURL.absoluteString,
                control: button("打开 GitHub", action: #selector(openRepository)))
    }

    @objc private func checkUpdates() { onCheckUpdates() }
    @objc private func openRelease() { NSWorkspace.shared.open(AppInfo.releaseURL) }
    @objc private func openRepository() { NSWorkspace.shared.open(AppInfo.repositoryURL) }
}
