import AppKit
import ApplicationServices
import FinderSync
import UserNotifications

/// 设置页通用卡片布局。各页面只描述内容和动作，避免重复实现视觉规范。
class SettingsPageViewController: NSViewController {
    let content = NSStackView()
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
        // 内容栈按自身内容取高，不被文档视图的剩余空间拉伸
        content.setHuggingPriority(.required, for: .vertical)
        content.setContentHuggingPriority(.required, for: .vertical)
        scrollView.documentView = document
        view = scrollView
        buildContent()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard let scrollView = view as? NSScrollView, let document = scrollView.documentView else { return }
        let width = scrollView.contentSize.width
        if document.frame.width != width { document.frame.size.width = width }
        // 文档高度取「内容在当前宽度下所需的高度」。不能用 content.frame：它受文档高度限制，
        // 内容变多时文档永远长不高，AppKit 只能压扁摘要或拉伸某一行来塞进去。
        let contentHeight = requiredContentHeight(width: width - SettingsLayout.contentHorizontalInset * 2)
        let target = max(scrollView.contentSize.height - scrollView.contentInsets.top - scrollView.contentInsets.bottom,
                         contentHeight)
        if abs(document.frame.height - target) > 0.5 {
            document.frame.size.height = target
        }
        if !didSetInitialScrollPosition {
            didSetInitialScrollPosition = true
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: -scrollView.contentInsets.top))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    /// 以固定宽度测量内容栈所需高度：临时加一条宽度约束，取 fittingSize 后立即移除
    private func requiredContentHeight(width: CGFloat) -> CGFloat {
        guard width > 0 else { return content.fittingSize.height }
        // 多行文字的高度取决于折行宽度；测量前先按目标宽度布局一次，让文字和标签行拿到真实宽度
        if abs(content.frame.width - width) > 0.5 {
            content.frame.size.width = width
        }
        content.layoutSubtreeIfNeeded()
        let probe = content.widthAnchor.constraint(equalToConstant: width)
        probe.priority = .required
        probe.isActive = true
        let height = content.fittingSize.height
        probe.isActive = false
        return ceil(height)
    }

    func buildContent() {}

    /// 页面在导航或关闭窗口前可拦截，返回 false 表示保持当前页面。
    func canLeavePage() -> Bool { true }

    /// 页头标题左侧的图标；返回 nil 表示只显示标题文字。
    func headerIcon() -> NSImageView? { nil }

    /// 页头右侧的操作区，例如图标按钮与开关。
    func headerAccessory() -> NSView? { nil }

    /// 分区标题为空时不加标题，只新建圆角容器，并且不插入额外的分区间距
    func addSection(_ title: String) {
        let label = SettingsLabel(title)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = SettingsTheme.secondaryText
        if !title.isEmpty {
            if !content.arrangedSubviews.isEmpty {
                content.setCustomSpacing(24, after: content.arrangedSubviews.last!)
            }
            content.addArrangedSubview(label)
            content.setCustomSpacing(10, after: label)
        }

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
                 subtitleLines: Int = 1, controlSpacing: CGFloat = 24,
                 titleDetail: String? = nil, fillsCopyWidth: Bool = false,
                 onClick: (() -> Void)? = nil) -> NSView {
        if currentGroup == nil { addSection("") }
        guard let group = currentGroup else { return NSView() }
        if !group.arrangedSubviews.isEmpty { addSeparator(to: group) }

        let card = SettingsCardView()
        card.onClick = onClick
        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(equalToConstant: subtitleLines > 1 ? 90 : 74).isActive = true

        let titleLabel = SettingsLabel(title)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = SettingsTheme.primaryText
        let titleLine: NSView
        if let titleDetail, !titleDetail.isEmpty {
            let detailLabel = SettingsLabel(titleDetail)
            detailLabel.font = .systemFont(ofSize: 11, weight: .medium)
            detailLabel.textColor = SettingsTheme.secondaryText
            detailLabel.lineBreakMode = .byTruncatingTail
            let line = NSStackView(views: [titleLabel, detailLabel])
            line.orientation = .horizontal
            line.alignment = .firstBaseline
            line.spacing = 6
            titleLine = line
        } else {
            titleLine = titleLabel
        }
        let subtitleLabel = SettingsLabel(subtitle)
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = SettingsTheme.secondaryText
        subtitleLabel.usesSingleLineMode = subtitleLines == 1
        subtitleLabel.maximumNumberOfLines = subtitleLines
        subtitleLabel.lineBreakMode = subtitleLines == 1 ? .byTruncatingMiddle : .byTruncatingTail
        subtitleLabel.cell?.truncatesLastVisibleLine = true
        if subtitleLines > 1 {
            subtitleLabel.cell?.wraps = true
            subtitleLabel.cell?.isScrollable = false
        }

        let copy = NSStackView(views: [titleLine, subtitleLabel])
        copy.orientation = .vertical
        copy.alignment = .leading
        copy.spacing = 3
        copy.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(copy)

        var constraints = [
            copy.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 22),
            copy.centerYAnchor.constraint(equalTo: card.centerYAnchor)
        ]
        if !fillsCopyWidth {
            constraints.append(subtitleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 430))
        }
        if let control {
            control.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(control)
            constraints += [
                fillsCopyWidth
                    ? copy.trailingAnchor.constraint(equalTo: control.leadingAnchor, constant: -controlSpacing)
                    : copy.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -controlSpacing),
                control.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22),
                control.centerYAnchor.constraint(equalTo: card.centerYAnchor)
            ]
            if fillsCopyWidth {
                constraints.append(subtitleLabel.widthAnchor.constraint(equalTo: copy.widthAnchor))
            }
        } else {
            constraints.append(copy.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -22))
        }
        NSLayoutConstraint.activate(constraints)
        group.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
        return card
    }

    private func addSeparator(to group: NSStackView) {
        addSeparatorLine(to: group)
    }

    /// 把自定义行放进当前分区，与普通设置行共用圆角容器和分隔线。
    func addRow(_ row: NSView) {
        if currentGroup == nil { addSection("") }
        guard let group = currentGroup else { return }
        if !group.arrangedSubviews.isEmpty { addSeparator(to: group) }
        row.translatesAutoresizingMaskIntoConstraints = false
        group.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
    }

    private func addSeparatorLine(to group: NSStackView) {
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

    /// 多行文字按实际宽度折行：宽度变化时更新折行宽度，并重新计算自身高度
    override func layout() {
        super.layout()
        guard maximumNumberOfLines != 1, abs(preferredMaxLayoutWidth - bounds.width) > 0.5 else { return }
        preferredMaxLayoutWidth = bounds.width
        invalidateIntrinsicContentSize()
    }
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
                control: buttons([("在 Finder 中显示", #selector(openPluginDirectory)), ("刷新列表", #selector(refresh))]))
        addCard(title: "新增插件", subtitle: "GitHub 来源默认以停用状态安装，请检查后再启用。",
                control: buttons([("新建插件", #selector(newPlugin)), ("从 GitHub 安装…", #selector(installGitHub)), ("从本地目录安装…", #selector(installDirectory))]))

        let plugins = PluginService.shared.installedPlugins()
        addSection("已安装插件（\(plugins.count)）")
        if plugins.isEmpty {
            addCard(title: "暂无插件", subtitle: "通过上方“新建插件”或安装按钮添加插件。")
        }
        for plugin in plugins {
            let metadata = plugin.metadata
            let version = metadata.version.map { "v\($0)" } ?? "未标注版本"
            let compatibility = metadata.schemaRejection(pluginID: plugin.id) == nil ? nil : "需升级到 v2 契约"
            let details = [version, plugin.id, metadata.author.map { "作者：\($0)" }, compatibility].compactMap { $0 }
            addCard(title: metadata.title ?? plugin.id,
                    subtitle: metadata.pluginDescription ?? "未填写插件描述",
                    control: pluginControls(plugin),
                    subtitleLines: 2,
                    controlSpacing: 22,
                    titleDetail: details.joined(separator: "  "),
                    fillsCopyWidth: true) { [weak self] in self?.onSelectPlugin(plugin) }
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
                control: button("打开扩展设置", action: #selector(openExtensions)))
        addCard(title: "辅助功能", subtitle: AXIsProcessTrusted() ? "已允许" : "未允许，Finder 原生重命名和 Option 工具栏点击不可用",
                control: button("打开辅助功能设置", action: #selector(openAccessibility)))
        addCard(title: "输入监控", subtitle: CGPreflightListenEventAccess() ? "已允许" : "未允许，无法拦截工具栏 Option 点击",
                control: button("打开输入监控设置", action: #selector(openInputMonitoring)))
        addCard(title: "通知", subtitle: notificationStatus, control: button("打开通知设置", action: #selector(openNotifications)))
        addCard(title: "自动化", subtitle: "首次控制 Finder 或终端时由系统询问",
                control: button("打开自动化设置", action: #selector(openAutomation)))
        addCard(title: "完全磁盘访问", subtitle: FullDiskAccess.isGranted ? "已允许" : "未允许，插件无法访问受保护目录（按需开启）",
                control: button("打开完全磁盘访问设置", action: #selector(openFullDiskAccess)))

        addSection("状态检查")
        addCard(title: "权限状态", subtitle: "在系统设置中修改权限后，重新检查以更新状态。",
                control: button("重新检查", action: #selector(recheck)))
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
    @objc private func openFullDiskAccess() { openPrivacy("Privacy_AllFiles") }
    @objc private func recheck() { viewWillAppear() }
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
                control: buttons([("打开今日日志", #selector(openTodayLog)), ("打开目录", #selector(openLogDirectory)), ("清理日志…", #selector(clearLogs))]))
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
                control: button("恢复默认设置…", action: #selector(resetSettings)))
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
        alert.addButton(withTitle: "清理日志")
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
        addSection("快速上手")
        for step in Self.quickStart {
            addCard(title: step.0, subtitle: step.1, subtitleLines: 2)
        }

        addSection("帮助")
        addCard(title: "FinderWand Wiki", subtitle: "查看安装、插件开发、Finder 工具栏和常见问题。",
                control: button("打开 Wiki", action: #selector(openWiki)))
        addCard(title: "项目主页", subtitle: AppInfo.repositoryURL.absoluteString,
                control: button("打开项目主页", action: #selector(openRepository)))

        addSection("反馈")
        addCard(title: "意见反馈", subtitle: "通过邮件发送建议，收件人 \(FeedbackService.address)。",
                control: button("发送意见…", action: #selector(sendSuggestion)))
        let pending = FeedbackService.unreportedReports().count
        addCard(title: "问题反馈",
                subtitle: pending > 0 ? "将附带 \(pending) 条未反馈的崩溃与卡顿记录。" : "通过邮件报告问题；暂无未反馈的崩溃与卡顿记录。",
                control: button("报告问题…", action: #selector(sendIssue)))
        addCard(title: "GitHub Issues", subtitle: "公开提交问题。请不要附带含隐私信息的日志。",
                control: button("新建 Issue", action: #selector(openIssues)))

        addSection("崩溃与卡顿记录（\(FeedbackService.reports().count)）")
        let reports = FeedbackService.reports().prefix(10)
        if reports.isEmpty {
            addCard(title: "暂无记录", subtitle: "系统诊断报告中没有 FinderWand 的崩溃或卡顿记录。")
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        for report in reports {
            addCard(title: report.isHang ? "卡顿" : "崩溃",
                    subtitle: "\(formatter.string(from: report.date)) · \(report.url.lastPathComponent)") {
                NSWorkspace.shared.activateFileViewerSelecting([report.url])
            }
        }
    }

    @objc private func openWiki() { NSWorkspace.shared.open(AppInfo.repositoryURL.appendingPathComponent("wiki")) }
    @objc private func openRepository() { NSWorkspace.shared.open(AppInfo.repositoryURL) }
    @objc private func openIssues() { NSWorkspace.shared.open(AppInfo.repositoryURL.appendingPathComponent("issues/new")) }
    @objc private func sendSuggestion() { FeedbackService.sendSuggestion() }

    /// 内置简短帮助，覆盖首次使用最常见的几步；完整内容见 Wiki
    private static let quickStart: [(String, String)] = [
        ("1. 启用 Finder 扩展", "在「权限与扩展」中打开 Finder 扩展，右键菜单才会出现 FinderWand 的插件。"),
        ("2. 安装或新建插件", "在「插件」页从 GitHub、本地目录安装，或用内置模板新建。GitHub 来源默认停用，检查后再启用。"),
        ("3. 使用 Finder 工具栏", "在插件详情页生成按钮，按住 ⌘ 拖到 Finder 工具栏。按住 ⌥ 点击按钮可显示完整菜单。"),
        ("4. 排查问题", "在「高级」页打开今日运行日志；插件执行失败的原因与输出都记录在这里。")
    ]
    @objc private func sendIssue() {
        FeedbackService.sendIssue()
        rebuild()
    }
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
        let autoInstall = NSSwitch()
        autoInstall.state = AppSettings.shared.autoInstallUpdates ? .on : .off
        autoInstall.target = self
        autoInstall.action = #selector(toggleAutoInstall(_:))
        addCard(title: "自动下载并安装", subtitle: "发现新版本后自动下载，下载完成后由你确认重启。", control: autoInstall)
        if let skipped = AppSettings.shared.skippedUpdateVersion {
            addCard(title: "已跳过 v\(skipped)", subtitle: "自动检查不再提醒该版本。",
                    control: button("恢复提醒", action: #selector(clearSkipped)))
        }
        addCard(title: "发布说明", subtitle: AppInfo.releaseURL.absoluteString,
                control: button("打开 Release", action: #selector(openRelease)))
        addSection("开源")
        addCard(title: "源代码", subtitle: AppInfo.repositoryURL.absoluteString,
                control: button("打开 GitHub", action: #selector(openRepository)))
        for item in OpenSourceLicenses.items {
            addCard(title: item.name, subtitle: item.license) { NSWorkspace.shared.open(item.url) }
        }
    }

    @objc private func checkUpdates() { onCheckUpdates() }
    @objc private func toggleAutoInstall(_ sender: NSSwitch) {
        AppSettings.shared.setAutoInstallUpdates(sender.state == .on)
    }

    @objc private func clearSkipped() {
        AppSettings.shared.setSkippedUpdateVersion(nil)
        rebuild()
    }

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
