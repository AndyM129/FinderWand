import AppKit

/// 软件更新窗口与检查结果。
final class UpdateWindowController: NSObject, NSWindowDelegate {

    enum Stage {
        case checking
        case found(UpdateInfo)
        case downloading(UpdateInfo)
        case ready(UpdateInfo, UpdateInstaller.PreparedUpdate)
        case upToDate
        case failed(String, UpdateInfo?)
    }

    private var window: NSWindow?
    private var onClose: (() -> Void)?
    private var stage: Stage = .checking
    private let body = NSStackView()
    private let progress = NSProgressIndicator()
    private let downloadStatus = NSTextField(labelWithString: "正在连接…")
    /// 发现新版本页保留 520 pt 内容宽度，历史注释称其为「完整内容宽度」。
    private let contentWidth: CGFloat = 520
    /// 与发现新版本页使用相同内容宽度，避免检查、下载、安装各阶段切换时窗口变窄。
    private let transferWidth: CGFloat = 520
    private let compactWidth: CGFloat = 234
    private let iconSize: CGFloat = 60
    private var widthConstraint: NSLayoutConstraint?

    /// 检查阶段被用户取消时回调
    var onCancelCheck: (() -> Void)?
    var canInstallAutomatically: () -> Bool = { false }
    var canInstall: () -> Bool = { true }

    func show(stage: Stage, onClose: @escaping () -> Void) {
        self.onClose = onClose
        if window == nil { makeWindow() }
        apply(stage)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// 切换到指定阶段并重建窗口内容
    func apply(_ stage: Stage) {
        self.stage = stage
        progress.stopAnimation(nil)
        window?.defaultButtonCell = nil
        body.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let isChecking: Bool
        let isTransfer: Bool
        switch stage {
        case .checking: (isChecking, isTransfer) = (true, false)
        case .downloading, .ready: (isChecking, isTransfer) = (false, true)
        default: (isChecking, isTransfer) = (false, false)
        }
        if case .upToDate = stage {
            body.alignment = .centerX
            widthConstraint?.constant = compactWidth
            window?.titlebarAppearsTransparent = true
            window?.titleVisibility = .hidden
            window?.styleMask.insert(.fullSizeContentView)
        } else {
            body.alignment = .leading
            widthConstraint?.constant = isChecking || isTransfer ? transferWidth : contentWidth
            window?.styleMask.remove(.fullSizeContentView)
            window?.titlebarAppearsTransparent = false
            window?.titleVisibility = .visible
        }
        window?.title = isTransfer ? "正在更新 FinderWand" : "软件更新"
        if isTransfer {
            window?.styleMask.insert(.miniaturizable)
        } else {
            window?.styleMask.remove(.miniaturizable)
        }
        setWindowButtonsHidden(isChecking || body.alignment == .centerX)
        window?.standardWindowButton(.closeButton)?.isEnabled = !isTransfer
        switch stage {
        case .checking: buildChecking()
        case .found(let update): buildFound(update)
        case .downloading: buildDownloading()
        case .ready: buildReady()
        case .upToDate: buildUpToDate()
        case .failed(let message, let update): buildFailed(message, update: update)
        }
        resize()
    }

    // MARK: - 窗口

    private func setWindowButtonsHidden(_ hidden: Bool) {
        for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(button)?.isHidden = hidden
        }
    }

    private func makeWindow() {
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 10
        body.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(body)
        let width = body.widthAnchor.constraint(equalToConstant: contentWidth)
        widthConstraint = width
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            body.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            body.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            body.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
            width
        ])

        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "软件更新"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = container
        self.window = window
        progress.style = .bar
        progress.translatesAutoresizingMaskIntoConstraints = false
    }

    private func resize() {
        guard let window, let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let wasVisible = window.isVisible
        window.setContentSize(content.fittingSize)
        if !wasVisible || body.alignment == .centerX || widthConstraint?.constant == transferWidth { window.center() }
    }

    // MARK: - 各阶段

    private func buildChecking() {
        progress.isIndeterminate = true
        let cancel = actionButton("取消", action: #selector(cancelCheck), key: "\u{1b}")
        cancel.widthAnchor.constraint(greaterThanOrEqualToConstant: 100).isActive = true
        addTransferLayout("正在检查更新…", button: cancel)
        progress.startAnimation(nil)
    }

    private func buildFound(_ update: UpdateInfo) {
        addHeader("FinderWand 有新版本可用！",
                  detail: "FinderWand v\(update.version) 可供下载，当前版本为 \(AppInfo.displayVersion)。")
        if let header = body.arrangedSubviews.last { body.setCustomSpacing(16, after: header) }
        addStretched(notesView(update))

        if !AppInfo.isDevelopmentBuild && update.downloadURL != nil && UpdateInstaller.shared.preflightProblem() == nil {
            let box = NSButton(checkboxWithTitle: "以后自动下载并安装更新", target: self, action: #selector(toggleAutoInstall(_:)))
            box.state = AppSettings.shared.autoInstallUpdates ? .on : .off
            box.font = .systemFont(ofSize: 12)
            body.addArrangedSubview(box)
        }

        let canInstall = update.downloadURL != nil && UpdateInstaller.shared.preflightProblem() == nil
        addButtons([
            ("跳过这个版本", #selector(skipVersion), ""),
            ("稍后提醒我", #selector(remindLater), "\u{1b}"),
            (canInstall ? "安装更新" : "前往下载页", canInstall ? #selector(startInstall) : #selector(openPage), "\r")
        ], leadingFirst: true)
    }

    private func buildDownloading() {
        downloadStatus.stringValue = "正在连接…"
        downloadStatus.font = .systemFont(ofSize: 13)
        progress.isIndeterminate = true
        progress.minValue = 0
        progress.maxValue = 1
        progress.doubleValue = 0
        let cancel = actionButton("取消", action: #selector(cancelDownload), key: "\u{1b}")
        cancel.widthAnchor.constraint(greaterThanOrEqualToConstant: 100).isActive = true
        addTransferLayout("正在下载更新…", status: downloadStatus, button: cancel)
        progress.startAnimation(nil)
    }

    private func buildReady() {
        progress.isIndeterminate = false
        progress.doubleValue = 1
        let install = actionButton(AppInfo.isDevelopmentBuild ? "安装并打开" : "安装并重启应用",
                                   action: #selector(installAndRelaunch), key: "\r")
        if AppInfo.isDevelopmentBuild { install.toolTip = "将分发版安装到「应用程序」并打开。" }
        addTransferLayout("可以开始安装了", button: install)
        window?.defaultButtonCell = install.cell as? NSButtonCell
    }

    /// 下载与安装确认共用两栏布局。进度与操作和右栏标题对齐。
    private func addTransferLayout(_ heading: String, status: NSTextField? = nil, button: NSButton) {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var footerViews: [NSView] = [spacer, button]
        if let status { footerViews.insert(status, at: 0) }
        let footer = NSStackView(views: footerViews)
        footer.alignment = .centerY

        let column = NSStackView(views: [title(heading), progress, footer])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 12
        progress.controlSize = .regular
        progress.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        footer.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

        let row = NSStackView(views: [appIcon(), column])
        row.alignment = .top
        row.spacing = 12
        addStretched(row)
        column.widthAnchor.constraint(equalToConstant: transferWidth - iconSize - row.spacing).isActive = true
    }

    private func buildUpToDate() {
        let icon = appIcon()
        body.addArrangedSubview(icon)
        body.setCustomSpacing(16, after: icon)
        body.addArrangedSubview(title("您使用的就是最新版！"))
        let detail = caption("FinderWand \(AppInfo.shortVersion) 是当前的最新版本。", width: compactWidth)
        detail.font = .systemFont(ofSize: 13)
        detail.alignment = .center
        addStretched(detail)
        body.setCustomSpacing(16, after: detail)
        let confirm = actionButton("好", action: #selector(close), key: "\r")
        confirm.bezelColor = .controlAccentColor
        addStretched(confirm)
        window?.defaultButtonCell = confirm.cell as? NSButtonCell
    }

    private func buildFailed(_ message: String, update: UpdateInfo?) {
        addHeader("更新未完成", detail: message)
        var items: [(String, Selector, String)] = [("关闭", #selector(close), "\r")]
        if update != nil { items.insert(("前往下载页", #selector(openPage), ""), at: 0) }
        addButtons(items)
    }

    // MARK: - 视图组件

    private func title(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 14)
        return label
    }

    private func appIcon() -> NSImageView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: iconSize),
            icon.heightAnchor.constraint(equalToConstant: iconSize)
        ])
        return icon
    }

    private func addHeader(_ heading: String, detail: String? = nil) {
        let labels = NSStackView(views: [title(heading)])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 6
        if let detail {
            let label = caption(detail, width: contentWidth - iconSize - 12)
            labels.addArrangedSubview(label)
            label.widthAnchor.constraint(equalTo: labels.widthAnchor).isActive = true
        }
        let row = NSStackView(views: [appIcon(), labels])
        row.alignment = .centerY
        row.spacing = 12
        addStretched(row)
    }

    private func caption(_ text: String, width: CGFloat) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.preferredMaxLayoutWidth = width
        return label
    }

    /// 先加入内容栈再约束等宽，避免跨视图层级约束异常
    private func addStretched(_ view: NSView) {
        body.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
    }

    private func actionButton(_ text: String, action: Selector, key: String) -> NSButton {
        let button = NSButton(title: text, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.keyEquivalent = key
        return button
    }

    /// `leadingFirst` 为真时第一个按钮靠左（如「跳过这个版本」），其余靠右
    private func addButtons(_ items: [(String, Selector, String)], leadingFirst: Bool = false) {
        let buttons = items.map { actionButton($0.0, action: $0.1, key: $0.2) }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var views: [NSView] = buttons
        views.insert(spacer, at: leadingFirst && buttons.count > 1 ? 1 : 0)
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = 8
        addStretched(row)
    }

    /// 更新说明在完整内容宽度上排版，超高时在边框内滚动。
    private func notesView(_ update: UpdateInfo) -> NSView {
        let markdown = ReleaseNotesRenderer.removingChangelogLink(update.notes)
        let text = markdown.isEmpty
            ? NSAttributedString(string: "这个版本没有填写更新说明，可在发布页查看。",
                                 attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])
            : ReleaseNotesRenderer.attributedString(markdown: markdown)

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: contentWidth, height: 10))
        textView.isEditable = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textStorage?.setAttributedString(text)
        let maxHeight: CGFloat = 240
        let used: CGFloat
        if let layout = textView.layoutManager, let container = textView.textContainer {
            layout.ensureLayout(for: container)
            used = ceil(layout.usedRect(for: container).height) + 16
        } else {
            used = 60
        }
        textView.frame.size.height = used

        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let border = NSBox()
        border.boxType = .custom
        border.borderColor = .separatorColor
        border.borderWidth = 1
        border.cornerRadius = 6
        border.contentViewMargins = NSSize(width: 1, height: 1)
        border.contentView = scroll
        border.heightAnchor.constraint(equalToConstant: min(max(used + 4, 64), maxHeight)).isActive = true
        scroll.contentView.scroll(to: .zero)
        return border
    }

    // MARK: - 动作

    @objc private func cancelCheck() {
        onCancelCheck?()
        close()
    }

    @objc private func toggleAutoInstall(_ sender: NSButton) {
        AppSettings.shared.setAutoInstallUpdates(sender.state == .on)
    }

    @objc private func skipVersion() {
        guard case .found(let update) = stage else { return }
        AppSettings.shared.setSkippedUpdateVersion(update.version)
        close()
    }

    @objc private func remindLater() { close() }

    @objc private func startInstall() {
        guard case .found(let update) = stage else { return }
        if let problem = UpdateInstaller.shared.preflightProblem() {
            apply(.failed(problem, update))
            return
        }
        beginDownload(update)
    }

    /// 直接进入下载阶段（开启「以后自动下载并安装」时由外部调用）
    func beginDownload(_ update: UpdateInfo, installAutomatically: Bool = false) {
        apply(.downloading(update))
        UpdateInstaller.shared.prepare(update, progress: { [weak self] value in
            self?.applyDownloadProgress(value)
        }, completion: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let prepared):
                self.apply(.ready(update, prepared))
                if installAutomatically, AppSettings.shared.autoInstallUpdates, self.canInstallAutomatically() {
                    self.commitInstall(prepared)
                }
            case .failure(let error):
                if case UpdateInstaller.InstallError.cancelled = error {
                    self.stage = .checking
                    self.close()
                } else {
                    self.apply(.failed(error.localizedDescription, update))
                }
            }
        })
    }

    private func applyDownloadProgress(_ value: UpdateInstaller.DownloadProgress) {
        guard case .downloading = stage else { return }
        switch value {
        case .receiving(let received, let total):
            let receivedText = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
            if let total {
                progress.stopAnimation(nil)
                progress.isIndeterminate = false
                progress.doubleValue = min(Double(received) / Double(total), 1)
                downloadStatus.stringValue = "\(receivedText) / \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))"
            } else {
                downloadStatus.stringValue = receivedText
            }
        case .verifying:
            progress.stopAnimation(nil)
            progress.isIndeterminate = false
            progress.doubleValue = 1
            downloadStatus.stringValue = "正在校验安装包…"
        }
    }

    @objc private func cancelDownload() {
        UpdateInstaller.shared.cancel()
    }

    @objc private func installAndRelaunch() {
        guard case .ready(_, let prepared) = stage else { return }
        guard prepared.isSeparateInstall || canInstall() else { return }
        commitInstall(prepared)
    }

    private func commitInstall(_ prepared: UpdateInstaller.PreparedUpdate) {
        guard case .ready(let update, _) = stage else { return }
        do {
            try UpdateInstaller.shared.installAndRelaunch(prepared)
            stage = .checking
            if prepared.isSeparateInstall { close() }
        } catch {
            UpdateInstaller.shared.discard(prepared)
            apply(.failed(error.localizedDescription, update))
        }
    }

    @objc private func openPage() {
        switch stage {
        case .found(let update), .failed(_, let update?): NSWorkspace.shared.open(update.pageURL)
        default: return
        }
        close()
    }

    @objc private func close() {
        window?.close()
    }

    /// 下载中关闭窗口视为取消下载；下载任务结束后窗口再关闭
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if case .downloading = stage {
            UpdateInstaller.shared.cancel()
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if case .ready(_, let prepared) = stage { UpdateInstaller.shared.discard(prepared) }
        onClose?()
    }
}
