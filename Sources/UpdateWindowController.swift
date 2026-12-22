import AppKit

/// 「软件更新」窗口，按四个阶段切换：检查中 → 发现新版本 → 下载中 → 可以开始安装。
/// 布局参考设计稿截图：左侧 App 图标，右侧标题、说明与进度，按钮右下对齐。
final class UpdateWindowController: NSObject, NSWindowDelegate {

    enum Stage {
        case checking
        case found(UpdateInfo)
        case downloading(UpdateInfo)
        case ready(UpdateInfo, UpdateInstaller.PreparedUpdate)
        case failed(String, UpdateInfo?)
    }

    private var window: NSWindow?
    private var onClose: (() -> Void)?
    private var stage: Stage = .checking
    private let body = NSStackView()
    private let progress = NSProgressIndicator()
    private let contentWidth: CGFloat = 420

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
        body.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch stage {
        case .checking: buildChecking()
        case .found(let update): buildFound(update)
        case .downloading: buildDownloading()
        case .ready: buildReady()
        case .failed(let message, let update): buildFailed(message, update: update)
        }
        resize()
    }

    // MARK: - 窗口

    private func makeWindow() {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.translatesAutoresizingMaskIntoConstraints = false
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 10
        body.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(icon)
        container.addSubview(body)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            icon.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            icon.widthAnchor.constraint(equalToConstant: 64),
            icon.heightAnchor.constraint(equalToConstant: 64),
            body.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 16),
            body.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            body.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            body.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
            body.widthAnchor.constraint(equalToConstant: contentWidth),
            container.heightAnchor.constraint(greaterThanOrEqualToConstant: 104)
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
        if !wasVisible { window.center() }
    }

    // MARK: - 各阶段

    private func buildChecking() {
        body.addArrangedSubview(title("正在检查更新…"))
        progress.isIndeterminate = true
        progress.startAnimation(nil)
        addStretched(progress)
        addButtons([("取消", #selector(cancelCheck), "\u{1b}")])
    }

    private func buildFound(_ update: UpdateInfo) {
        body.addArrangedSubview(title("FinderWand 有新版本可用！"))
        body.addArrangedSubview(caption("FinderWand v\(update.version) 可供下载，您现在的版本为 \(AppInfo.displayVersion)。您现在要下载吗？"))
        body.addArrangedSubview(sectionTitle("更新说明："))
        addStretched(notesView(update))

        let box = NSButton(checkboxWithTitle: "以后自动下载并安装更新", target: self, action: #selector(toggleAutoInstall(_:)))
        box.state = AppSettings.shared.autoInstallUpdates ? .on : .off
        box.font = .systemFont(ofSize: 12)
        body.addArrangedSubview(box)

        let canInstall = update.downloadURL != nil && UpdateInstaller.shared.preflightProblem() == nil
        addButtons([
            ("跳过这个版本", #selector(skipVersion), ""),
            ("稍后提醒我", #selector(remindLater), "\u{1b}"),
            (canInstall ? "安装更新" : "前往下载页", #selector(startInstall), "\r")
        ], leadingFirst: true)
    }

    private func buildDownloading() {
        body.addArrangedSubview(title("正在下载更新…"))
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.doubleValue = 0
        addStretched(progress)
        addButtons([("取消", #selector(cancelDownload), "\u{1b}")])
    }

    private func buildReady() {
        body.addArrangedSubview(title("可以开始安装了！"))
        progress.isIndeterminate = false
        progress.doubleValue = 1
        addStretched(progress)
        addButtons([("安装并重启应用", #selector(installAndRelaunch), "\r")])
    }

    private func buildFailed(_ message: String, update: UpdateInfo?) {
        body.addArrangedSubview(title("更新未完成"))
        body.addArrangedSubview(caption(message))
        var items: [(String, Selector, String)] = [("关闭", #selector(close), "\r")]
        if update != nil { items.insert(("前往下载页", #selector(openPage), ""), at: 0) }
        addButtons(items)
    }

    // MARK: - 视图组件

    private func title(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        return label
    }

    private func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 11)
        return label
    }

    private func caption(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.preferredMaxLayoutWidth = contentWidth
        return label
    }

    /// 先加入内容栈再约束等宽，避免跨视图层级约束异常
    private func addStretched(_ view: NSView) {
        body.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
    }

    /// `leadingFirst` 为真时第一个按钮靠左（如「跳过这个版本」），其余靠右
    private func addButtons(_ items: [(String, Selector, String)], leadingFirst: Bool = false) {
        let buttons = items.map { item -> NSButton in
            let button = NSButton(title: item.0, target: self, action: item.1)
            button.bezelStyle = .rounded
            button.keyEquivalent = item.2
            return button
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var views: [NSView] = buttons
        views.insert(spacer, at: leadingFirst && buttons.count > 1 ? 1 : 0)
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = 8
        addStretched(row)
    }

    /// 更新说明：最高 220pt，超出可滚动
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
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        let used = (textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 40) + 16
        textView.frame.size.height = used

        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = used > 220
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: min(max(used, 60), 220)).isActive = true
        scroll.contentView.scroll(to: .zero)
        return scroll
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
        guard update.downloadURL != nil else {
            NSWorkspace.shared.open(update.pageURL)
            close()
            return
        }
        beginDownload(update)
    }

    /// 直接进入下载阶段（开启「以后自动下载并安装」时由外部调用）
    func beginDownload(_ update: UpdateInfo, installAutomatically: Bool = false) {
        apply(.downloading(update))
        UpdateInstaller.shared.prepare(update, progress: { [weak self] value in
            self?.progress.doubleValue = value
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

    @objc private func cancelDownload() {
        UpdateInstaller.shared.cancel()
    }

    @objc private func installAndRelaunch() {
        guard case .ready(_, let prepared) = stage, canInstall() else { return }
        commitInstall(prepared)
    }

    private func commitInstall(_ prepared: UpdateInstaller.PreparedUpdate) {
        stage = .checking
        UpdateInstaller.shared.installAndRelaunch(prepared)
    }

    @objc private func openPage() {
        if case .failed(_, let update?) = stage { NSWorkspace.shared.open(update.pageURL) }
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
