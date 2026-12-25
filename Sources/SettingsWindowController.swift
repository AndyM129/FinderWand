import AppKit

/// 原生设置窗口：应用级侧栏、卡片式内容区与页面历史。
final class SettingsWindowController: NSWindowController, NSWindowDelegate {

    private static let frameAutosaveName = "FinderWand Settings"
    private var hasShownSettings = false
    private var history = SettingsNavigationHistory()
    private let sidebar = SettingsSidebarView()
    private let sidebarDivider = NSView()
    private let sidebarToggle = NSButton()
    private var isSidebarCollapsed = false
    private var detailLeading: NSLayoutConstraint?
    private var historyLeading: NSLayoutConstraint?
    private var sidebarTransition = 0
    private var sidebarToggleLeading: NSLayoutConstraint?
    private let detailContainer = NSView()
    private let pageTitle = SettingsLabel("")
    private let headerStack = NSStackView()
    private let headerAccessoryContainer = NSView()
    private let pageContentContainer = NSView()
    private let headerBackground = NSView()
    private let headerFade = SettingsHeaderFadeView()
    private let backButton = NSButton()
    private let forwardButton = NSButton()
    private var titlebarCenterConstraint: NSLayoutConstraint?
    private var detailViewController: NSViewController?

    private let actions: SettingsActions

    init(actions: SettingsActions) {
        self.actions = actions
        let window = SettingsWindow(contentRect: NSRect(origin: .zero, size: SettingsLayout.initialWindowSize),
                                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                    backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "FinderWand 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentMinSize = SettingsLayout.minimumWindowSize
        window.delegate = self
        configureWindowContent()
        show(route: .page(.general), recordHistory: false)
    }

    required init?(coder: NSCoder) { nil }

    func showSettings() {
        if !hasShownSettings, let window {
            hasShownSettings = true
            let pointer = NSEvent.mouseLocation
            let pointerScreen = NSScreen.screens.first { $0.frame.contains(pointer) }
            let restored = window.setFrameUsingName(Self.frameAutosaveName)
            let frame = (pointerScreen ?? window.screen ?? NSScreen.main)?.visibleFrame
            if (AppInfo.channel != "dev" || !restored), let frame {
                window.setFrameOrigin(NSPoint(x: (frame.midX - window.frame.width / 2).rounded(),
                                              y: (frame.midY - window.frame.height / 2).rounded()))
            }
            // 先确定首开位置，再启用 AppKit 的窗口位置和尺寸保存。
            window.setFrameAutosaveName(Self.frameAutosaveName)
            window.saveFrame(usingName: Self.frameAutosaveName)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateTitlebarAlignment()
    }

    func showInstalledPlugin(id: String) {
        guard let plugin = PluginService.shared.installedPlugins().first(where: { $0.id == id }) else { return }
        showSettings()
        show(route: .pluginDetail(plugin.entryURL.path), recordHistory: true)
    }

    #if DEBUG
    func runShortcutSmokeTest(scriptPath: String) {
        guard let window else { exit(1) }
        let entry = URL(fileURLWithPath: scriptPath)
        let plugin = PluginService.InstalledPlugin(id: "ShortcutFixture", entryURL: entry,
                                                   metadata: PluginMetadataStore.metadata(forEntry: entry))
        let page = PluginDetailSettingsViewController(plugin: plugin, actions: actions)
        installPage(page, title: plugin.id)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        page.startShortcutSmokeEditing()
        DispatchQueue.main.async { SettingsShortcutSmokeTest.run(window: window, page: page) }
    }

    /// 调试自检：打开某插件详情页并汇报正文布局结果，用于在无法截图时确认页面不是空白。
    func debugInspectPluginDetail(path: String) -> String {
        if path == "a11y" {
            // 自检：侧栏的读屏角色与标签，以及键盘上下键切换页面
            showSettings()
            show(route: .page(.general), recordHistory: true)
            var report: [String] = []
            report.append("sidebarRole=\(sidebar.accessibilityRole()?.rawValue ?? "nil")")
            let rows = (sidebar.accessibilityChildren() as? [NSView]) ?? []
            report.append("rows=\(rows.map { "\($0.accessibilityRole()?.rawValue ?? "?"):\($0.accessibilityLabel() ?? "?")" })")
            report.append("selected=\((sidebar.accessibilitySelectedChildren() as? [NSView])?.compactMap { $0.accessibilityLabel() } ?? [])")
            report.append("acceptsFocus=\(sidebar.acceptsFirstResponder) becameFirst=\(window?.makeFirstResponder(sidebar) ?? false)")
            func press(_ keyCode: UInt16) {
                guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                   windowNumber: window?.windowNumber ?? 0, context: nil,
                                                   characters: "", charactersIgnoringModifiers: "",
                                                   isARepeat: false, keyCode: keyCode) else { return }
                window?.sendEvent(event)
            }
            press(125); report.append("down→\(pageTitle.stringValue)")
            press(125); report.append("down→\(pageTitle.stringValue)")
            press(126); report.append("up→\(pageTitle.stringValue)")
            report.append("firstResponderIsSidebar=\(window?.firstResponder === sidebar)")
            return report.joined(separator: " ")
        }
        if path.hasPrefix("history:") {
            // 模拟：通用 → 插件 → 详情 → 后退 → 后退 → 前进 → 前进 → 后退，每步记录内容区里的页面视图数
            let detail = String(path.dropFirst("history:".count))
            showSettings()
            var steps: [String] = []
            func record(_ name: String) {
                window?.contentView?.layoutSubtreeIfNeeded()
                steps.append("\(name)=\(pageContentContainer.subviews.count)")
            }
            show(route: .page(.plugins), recordHistory: true); record("plugins")
            show(route: .pluginDetail(detail), recordHistory: true); record("detail")
            goBack(); record("back")
            goBack(); record("back")
            goForward(); record("forward")
            goForward(); record("forward")
            goBack(); record("back")
            return steps.joined(separator: " ") + " title=\(pageTitle.stringValue)"
        }
        if path == "all" {
            showSettings()
            return SettingsPage.allCases.map { page -> String in
                show(route: .page(page), recordHistory: true)
                guard let controller = detailViewController as? SettingsPageViewController else { return "\(page)=no-page" }
                window?.contentView?.layoutSubtreeIfNeeded()
                controller.view.layoutSubtreeIfNeeded()
                let content = controller.content
                return "\(page.rawValue)=\(content.arrangedSubviews.count)rows/\(Int(content.frame.height))h"
            }.joined(separator: " ")
        }
        showSettings()
        if let width = Double(UserDefaults.standard.string(forKey: "FWDebugInspectWidth") ?? ""), let window {
            var frame = window.frame
            frame.size.width = width
            window.setFrame(frame, display: true)
            window.contentView?.layoutSubtreeIfNeeded()
        }
        show(route: .pluginDetail(path), recordHistory: true)
        guard let page = detailViewController as? SettingsPageViewController else { return "no-page" }
        if UserDefaults.standard.bool(forKey: "FWDebugMeasureTabs"),
           let detail = page as? PluginDetailSettingsViewController {
            return detail.debugMeasureTabs()
        }
        page.view.layoutSubtreeIfNeeded()
        page.view.superview?.layoutSubtreeIfNeeded()
        window?.contentView?.layoutSubtreeIfNeeded()
        page.view.layoutSubtreeIfNeeded()
        let content = page.content
        let size = content.fittingSize
        let scroll = page.view as? NSScrollView
        let documentHeight = scroll?.documentView?.frame.height ?? 0
        let rows = content.arrangedSubviews.map { "\(type(of: $0))=\(Int($0.frame.width))x\(Int($0.frame.height))" }.joined(separator: ",")
        var chipLines: [String] = []
        func collectChips(_ view: NSView) {
            if let wrap = view as? WrappingChipsView {
                let lines = Set(wrap.subviews.map { Int($0.frame.minY) }).count
                let overflow = wrap.subviews.contains { $0.frame.maxX > wrap.bounds.width + 0.5 }
                chipLines.append("\(wrap.subviews.count)chips/\(lines)lines/w\(Int(wrap.bounds.width))\(overflow ? "/OVERFLOW" : "")")
            }
            view.subviews.forEach(collectChips)
        }
        collectChips(content)
        return "title=\(pageTitle.stringValue) arranged=\(content.arrangedSubviews.count) "
            + "window=\(Int(window?.frame.width ?? 0)) "
            + "fitting=\(Int(size.width))x\(Int(size.height)) frame=\(Int(content.frame.width))x\(Int(content.frame.height)) "
            + "document=\(Int(documentHeight)) viewport=\(Int(scroll?.contentSize.height ?? 0)) rows=[\(rows)] chips=[\(chipLines.joined(separator: " "))]"
    }
    #endif

    private func configureWindowContent() {
        let root = NSView()
        let divider = sidebarDivider
        divider.wantsLayer = true
        divider.layer?.backgroundColor = SettingsTheme.windowDivider.cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.onSelect = { [weak self] page in self?.show(route: .page(page), recordHistory: true) }
        detailContainer.translatesAutoresizingMaskIntoConstraints = false
        detailContainer.wantsLayer = true
        detailContainer.layer?.backgroundColor = SettingsTheme.mainBackground.cgColor
        pageTitle.font = SettingsTypography.pageTitle
        pageTitle.textColor = SettingsTheme.primaryText
        pageTitle.lineBreakMode = .byTruncatingTail
        pageTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = SettingsLayout.headerIconGap
        headerStack.addArrangedSubview(pageTitle)
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        headerAccessoryContainer.translatesAutoresizingMaskIntoConstraints = false
        pageContentContainer.translatesAutoresizingMaskIntoConstraints = false
        headerBackground.wantsLayer = true
        headerBackground.layer?.backgroundColor = SettingsTheme.mainBackground.cgColor
        headerBackground.translatesAutoresizingMaskIntoConstraints = false
        headerFade.translatesAutoresizingMaskIntoConstraints = false
        let navigation = NSStackView(views: [backButton, forwardButton])
        navigation.orientation = .horizontal
        navigation.spacing = SettingsLayout.titlebarButtonGap
        navigation.translatesAutoresizingMaskIntoConstraints = false
        configureTitlebarButton(backButton, symbol: "chevron.backward", action: #selector(goBack), label: "后退")
        configureTitlebarButton(forwardButton, symbol: "chevron.forward", action: #selector(goForward), label: "前进")
        configureTitlebarButton(sidebarToggle, symbol: "sidebar.left", action: #selector(toggleSidebar), label: "收起边栏")
        // 保留原生按钮的键盘操作，去掉侧栏开关的焦点环和按下时的填色。
        sidebarToggle.focusRingType = .none
        (sidebarToggle.cell as? NSButtonCell)?.highlightsBy = []

        root.addSubview(sidebar)
        root.addSubview(divider)
        root.addSubview(detailContainer)
        root.addSubview(navigation)
        // 开关与历史导航叠在内容上方，收起边栏后仍保留在标题栏上。
        root.addSubview(sidebarToggle)
        let toggleLeading = sidebarToggle.leadingAnchor.constraint(equalTo: root.leadingAnchor,
                                                                    constant: SettingsLayout.sidebarToggleFallbackLeading)
        sidebarToggleLeading = toggleLeading
        let center = navigation.centerYAnchor.constraint(equalTo: root.topAnchor,
                                                          constant: SettingsLayout.titlebarFallbackCenter)
        titlebarCenterConstraint = center
        // 侧栏维持固定宽度，跟着正文左边线滑出窗口，避免过渡中挤压侧栏文字。
        let detailLeading = detailContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor)
        let historyLeading = navigation.leadingAnchor.constraint(equalTo: root.leadingAnchor)
        self.detailLeading = detailLeading
        self.historyLeading = historyLeading
        NSLayoutConstraint.activate([
            detailLeading,
            historyLeading,
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: SettingsLayout.sidebarWidth),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.trailingAnchor.constraint(equalTo: detailContainer.leadingAnchor),
            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: SettingsLayout.separatorThickness),
            detailContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            detailContainer.topAnchor.constraint(equalTo: root.topAnchor),
            detailContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebarToggle.centerYAnchor.constraint(equalTo: navigation.centerYAnchor),
            toggleLeading,
            center
        ])
        detailContainer.addSubview(pageContentContainer)
        detailContainer.addSubview(headerBackground)
        detailContainer.addSubview(headerStack)
        detailContainer.addSubview(headerAccessoryContainer)
        detailContainer.addSubview(headerFade)
        let headerTop = headerStack.topAnchor.constraint(equalTo: detailContainer.topAnchor,
                                                          constant: SettingsLayout.headerTopInset)
        NSLayoutConstraint.activate([
            // 两种边栏状态共用页头上边距，正文在切换时只沿水平方向移动。
            headerTop,
            headerStack.leadingAnchor.constraint(equalTo: detailContainer.leadingAnchor, constant: SettingsLayout.contentHorizontalInset),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: headerAccessoryContainer.leadingAnchor, constant: -SettingsLayout.headerAccessoryGap),
            headerAccessoryContainer.trailingAnchor.constraint(equalTo: detailContainer.trailingAnchor, constant: -SettingsLayout.contentHorizontalInset),
            headerAccessoryContainer.centerYAnchor.constraint(equalTo: headerStack.centerYAnchor),
            // 首个内容项位于渐变层之后，静止状态不应被页头遮住。
            pageContentContainer.topAnchor.constraint(equalTo: headerStack.bottomAnchor),
            pageContentContainer.leadingAnchor.constraint(equalTo: detailContainer.leadingAnchor),
            pageContentContainer.trailingAnchor.constraint(equalTo: detailContainer.trailingAnchor),
            pageContentContainer.bottomAnchor.constraint(equalTo: detailContainer.bottomAnchor),
            headerBackground.topAnchor.constraint(equalTo: detailContainer.topAnchor),
            headerBackground.leadingAnchor.constraint(equalTo: detailContainer.leadingAnchor),
            headerBackground.trailingAnchor.constraint(equalTo: detailContainer.trailingAnchor),
            headerBackground.bottomAnchor.constraint(equalTo: headerStack.bottomAnchor),
            headerFade.topAnchor.constraint(equalTo: headerStack.bottomAnchor),
            headerFade.leadingAnchor.constraint(equalTo: detailContainer.leadingAnchor),
            headerFade.trailingAnchor.constraint(equalTo: detailContainer.trailingAnchor),
            headerFade.heightAnchor.constraint(equalToConstant: SettingsLayout.headerFadeHeight)
        ])
        window?.contentView = root
        updateTitlebarAlignment()
    }

    private func updateTitlebarAlignment() {
        guard let window, let root = window.contentView, let center = titlebarCenterConstraint else { return }
        // 根视图使用 AppKit 的左下原点。通过标准窗口按钮的 superview 读取实际布局，
        // 再换算到根视图坐标；避免依赖对窗口高度做固定常量猜测。
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let frames = buttons.compactMap { type -> NSRect? in
            guard let button = window.standardWindowButton(type), let parent = button.superview,
                  button.window === window, !button.isHiddenOrHasHiddenAncestor, !button.frame.isEmpty else { return nil }
            return root.convert(button.frame, from: parent)
        }
        let top = root.bounds.maxY
        let nativeFrame = frames.reduce(NSRect.null) { $0.union($1) }
        let centerInset = top - nativeFrame.midY
        let hasNativeCenter = !nativeFrame.isNull && centerInset > 0 && centerInset < root.bounds.height
        let inset = hasNativeCenter ? centerInset : SettingsLayout.titlebarFallbackCenter
        // topAnchor 的正向常量指向内容内部，直接使用从顶部量出的距离。
        center.constant = inset
        let nativeDepth = hasNativeCenter ? top - nativeFrame.minY : 0
        let titlebarDepth = max(nativeDepth, inset + SettingsLayout.titlebarButtonSize / 2)
        let toggleLeading = hasNativeCenter
            ? nativeFrame.maxX - root.bounds.minX + SettingsLayout.sidebarToggleGap
            : SettingsLayout.sidebarToggleFallbackLeading
        sidebarToggleLeading?.constant = toggleLeading
        detailLeading?.constant = isSidebarCollapsed ? 0 : SettingsLayout.sidebarWidth + SettingsLayout.separatorThickness
        historyLeading?.constant = isSidebarCollapsed
            ? toggleLeading + SettingsLayout.titlebarButtonSize + SettingsLayout.titlebarButtonGap
            : SettingsLayout.sidebarWidth - SettingsLayout.titlebarTrailingInset - SettingsLayout.titlebarHistoryWidth
        sidebar.reserveTitlebarSpace(titlebarDepth + SettingsLayout.titlebarBrandClearance)
    }

    func windowDidResize(_ notification: Notification) { updateTitlebarAlignment() }
    func windowDidEnterFullScreen(_ notification: Notification) { updateTitlebarAlignment() }
    func windowDidExitFullScreen(_ notification: Notification) { updateTitlebarAlignment() }
    func windowDidBecomeKey(_ notification: Notification) { updateTitlebarAlignment() }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame: NSRect) -> NSRect {
        (window as? SettingsWindow)?.titlebarDoubleClickFillFrame ?? defaultFrame
    }

    private func show(route: SettingsRoute, recordHistory: Bool, checkLeave: Bool = true) {
        guard !checkLeave || canLeaveCurrentPage() else {
            sidebar.select(page: history.current.rootPage)
            return
        }
        if recordHistory { history.navigate(to: route) }
        sidebar.select(page: route.rootPage)
        let controller: NSViewController
        let title: String
        switch route {
        case .page(.general):
            controller = GeneralSettingsViewController()
            title = SettingsPage.general.title
        case .page(.plugins):
            controller = PluginsSettingsViewController(actions: actions) { [weak self] plugin in
                self?.show(route: .pluginDetail(plugin.entryURL.path), recordHistory: true)
            }
            title = SettingsPage.plugins.title
        case .page(.permissions):
            controller = PermissionsSettingsViewController()
            title = SettingsPage.permissions.title
        case .page(.advanced):
            controller = AdvancedSettingsViewController()
            title = SettingsPage.advanced.title
        case .page(.help):
            let help = HelpSettingsViewController()
            help.onShowDiagnostics = { [weak self] in self?.show(route: .diagnosticReports, recordHistory: true) }
            controller = help
            title = SettingsPage.help.title
        case .diagnosticReports:
            controller = DiagnosticReportsSettingsViewController()
            title = "崩溃与卡顿记录"
        case .page(.about):
            controller = AboutSettingsViewController(onCheckUpdates: actions.checkForUpdates)
            title = SettingsPage.about.title
        case .pluginDetail(let path):
            if let plugin = PluginService.shared.installedPlugins().first(where: { $0.entryURL.path == path }) {
                controller = PluginDetailSettingsViewController(plugin: plugin, actions: actions)
                title = plugin.metadata.title ?? plugin.id
            } else {
                controller = PluginsSettingsViewController(actions: actions) { [weak self] plugin in
                    self?.show(route: .pluginDetail(plugin.entryURL.path), recordHistory: true)
                }
                title = SettingsPage.plugins.title
            }
        }
        installPage(controller, title: title)
    }

    private func installPage(_ controller: NSViewController, title: String) {
        pageTitle.stringValue = title
        updateHeader(for: controller)
        // 移除内容区里的所有旧页面视图；只移除记录中的上一页会在引用丢失时留下残影，叠在新页面上
        pageContentContainer.subviews.forEach { $0.removeFromSuperview() }
        detailViewController = controller
        let detail = controller.view
        detail.translatesAutoresizingMaskIntoConstraints = false
        pageContentContainer.addSubview(detail)
        NSLayoutConstraint.activate([
            detail.leadingAnchor.constraint(equalTo: pageContentContainer.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: pageContentContainer.trailingAnchor),
            detail.topAnchor.constraint(equalTo: pageContentContainer.topAnchor),
            detail.bottomAnchor.constraint(equalTo: pageContentContainer.bottomAnchor)
        ])
        backButton.isEnabled = history.canGoBack
        forwardButton.isEnabled = history.canGoForward
    }

    private func updateHeader(for controller: NSViewController) {
        let page = controller as? SettingsPageViewController
        headerStack.arrangedSubviews.filter { $0 !== pageTitle }.forEach { $0.removeFromSuperview() }
        if let icon = page?.headerIcon() {
            icon.translatesAutoresizingMaskIntoConstraints = false
            headerStack.insertArrangedSubview(icon, at: 0)
            NSLayoutConstraint.activate([
                icon.widthAnchor.constraint(equalToConstant: SettingsLayout.headerIconSize),
                icon.heightAnchor.constraint(equalToConstant: SettingsLayout.headerIconSize)
            ])
        }
        headerAccessoryContainer.subviews.forEach { $0.removeFromSuperview() }
        if let accessory = page?.headerAccessory() {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            headerAccessoryContainer.addSubview(accessory)
            NSLayoutConstraint.activate([
                accessory.leadingAnchor.constraint(equalTo: headerAccessoryContainer.leadingAnchor),
                accessory.trailingAnchor.constraint(equalTo: headerAccessoryContainer.trailingAnchor),
                accessory.topAnchor.constraint(equalTo: headerAccessoryContainer.topAnchor),
                accessory.bottomAnchor.constraint(equalTo: headerAccessoryContainer.bottomAnchor)
            ])
        }
    }

    private func configureTitlebarButton(_ button: NSButton, symbol: String, action: Selector, label: String) {
        button.isBordered = false
        button.bezelStyle = .inline
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageOnly
        button.symbolConfiguration = SettingsTypography.titlebarSymbol
        button.contentTintColor = SettingsTheme.titlebarButtonTint
        button.target = self
        button.action = action
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: SettingsLayout.titlebarButtonSize).isActive = true
        button.heightAnchor.constraint(equalToConstant: SettingsLayout.titlebarButtonSize).isActive = true
    }

    @objc private func toggleSidebar() {
        guard let window, let root = window.contentView else { return }
        root.layoutSubtreeIfNeeded()
        isSidebarCollapsed.toggle()
        sidebarTransition += 1
        let transition = sidebarTransition
        if isSidebarCollapsed, window.firstResponder === sidebar {
            window.makeFirstResponder(sidebarToggle)
        }
        sidebar.isHidden = false
        sidebarDivider.isHidden = false
        let label = isSidebarCollapsed ? "展开边栏" : "收起边栏"
        // 图标呈现当前布局，提示和读屏名称说明点击后的操作。
        let symbol = isSidebarCollapsed ? "rectangle" : "sidebar.left"
        sidebarToggle.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        sidebarToggle.toolTip = label
        sidebarToggle.setAccessibilityLabel(label)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : SettingsMotion.sidebarDuration
            context.timingFunction = SettingsMotion.sidebarTiming
            context.allowsImplicitAnimation = true
            updateTitlebarAlignment()
            root.layoutSubtreeIfNeeded()
        } completionHandler: { [weak self] in
            guard let self, self.sidebarTransition == transition, self.isSidebarCollapsed else { return }
            self.sidebar.isHidden = true
            self.sidebarDivider.isHidden = true
        }
    }

    @objc private func goBack() {
        guard canLeaveCurrentPage() else { return }
        guard let route = history.goBack() else { return }
        show(route: route, recordHistory: false, checkLeave: false)
    }

    @objc private func goForward() {
        guard canLeaveCurrentPage() else { return }
        guard let route = history.goForward() else { return }
        show(route: route, recordHistory: false, checkLeave: false)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        canLeaveCurrentPage()
    }

    func canLeaveCurrentPage() -> Bool {
        (detailViewController as? SettingsPageViewController)?.canLeavePage() ?? true
    }

    var hasUnsavedChanges: Bool {
        (detailViewController as? SettingsPageViewController)?.hasUnsavedChanges ?? false
    }
}

private final class SettingsWindow: NSWindow {
    fileprivate private(set) var titlebarDoubleClickFillFrame: NSRect?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, event.clickCount == 2,
           isKeyWindow, attachedSheet == nil, !styleMask.contains(.fullScreen),
           isBlankTitlebar(at: event.locationInWindow) {
            // 透明标题栏的空白处由内容视图接收，按 macOS 的标题栏双击偏好处理。
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize":
                performMiniaturize(nil)
            case "Fill":
                titlebarDoubleClickFillFrame = screen?.visibleFrame
                performZoom(nil)
                titlebarDoubleClickFillFrame = nil
            case "Maximize", "Zoom", nil:
                performZoom(nil)
            default:
                break
            }
            return
        }
        super.sendEvent(event)
    }

    private func isBlankTitlebar(at point: NSPoint) -> Bool {
        guard let contentView, let frameView = contentView.superview,
              point.y >= contentLayoutRect.maxY, point.y < frame.height else { return false }
        // 从窗口框架命中测试，原生窗口按钮和自绘导航按钮都保留原来的点击行为。
        var target = frameView.hitTest(frameView.superview?.convert(point, from: nil) ?? point)
        while let view = target {
            if view is NSControl { return false }
            if view === contentView { return true }
            target = view.superview
        }
        return false
    }
}

private final class SettingsSidebarItem: NSControl {
    let page: SettingsPage
    private let icon = NSImageView()
    private let label: NSTextField
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovered = false
    var isSelected = false { didSet { updateAppearance() } }

    init(page: SettingsPage) {
        self.page = page
        label = SettingsLabel(page.title)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = SettingsLayout.sidebarItemRadius
        icon.image = NSImage(systemSymbolName: page.symbolName, accessibilityDescription: page.title)
        icon.symbolConfiguration = SettingsTypography.sidebarSymbol
        icon.translatesAutoresizingMaskIntoConstraints = false
        label.font = SettingsTypography.rowTitle
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        addSubview(label)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsLayout.sidebarItemInset),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: SettingsLayout.sidebarItemIconSize), icon.heightAnchor.constraint(equalToConstant: SettingsLayout.sidebarItemIconSize),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: SettingsLayout.sidebarItemLabelGap),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        updateAppearance()
    }

    required init?(coder: NSCoder) { nil }
    override func mouseUp(with event: NSEvent) {
        // 点击后把键盘焦点交给侧栏，之后可以直接用上下键切换
        window?.makeFirstResponder(superview?.superview)
        sendAction(action, to: target)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }

    private func updateAppearance() {
        let background = isSelected ? SettingsTheme.sidebarSelection : (isHovered ? SettingsTheme.sidebarHover : .clear)
        layer?.backgroundColor = background.cgColor
        let color = isSelected ? SettingsTheme.primaryText : SettingsTheme.sidebarText
        label.textColor = SettingsTheme.primaryText
        icon.contentTintColor = color
        setAccessibilitySelected(isSelected)
    }

    // 读屏：每一项是侧栏列表中的一行，读出页面名
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .row }
    override func accessibilityLabel() -> String? { page.title }
    override func accessibilityPerformPress() -> Bool {
        sendAction(action, to: target)
        return true
    }
}

private final class SettingsSidebarView: NSVisualEffectView {
    var onSelect: ((SettingsPage) -> Void)?
    private var items: [SettingsSidebarItem] = []
    private var selectedPage: SettingsPage = .general
    private let navigation = NSStackView()
    private var brandTopConstraint: NSLayoutConstraint?

    func reserveTitlebarSpace(_ depth: CGFloat) {
        brandTopConstraint?.constant = max(SettingsLayout.sidebarBrandTop, depth)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appearance = SettingsTheme.sidebarAppearance
        material = SettingsTheme.sidebarMaterial
        blendingMode = SettingsTheme.sidebarBlending
        state = .followsWindowActiveState
        let tint = NSView(frame: bounds)
        tint.autoresizingMask = [.width, .height]
        tint.wantsLayer = true
        tint.layer?.backgroundColor = SettingsTheme.sidebarTint.cgColor
        addSubview(tint)
        focusRingType = .none
        buildContent()
    }

    required init?(coder: NSCoder) { nil }
    func select(page: SettingsPage) {
        selectedPage = page
        items.forEach { $0.isSelected = $0.page == page }
    }

    // 键盘：侧栏整体可获得焦点（Tab 进入），上下键在页面间移动
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func keyDown(with event: NSEvent) {
        let pages = SettingsPage.allCases
        guard let index = pages.firstIndex(of: selectedPage) else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 125 where index < pages.count - 1: onSelect?(pages[index + 1])
        case 126 where index > 0: onSelect?(pages[index - 1])
        case 125, 126: NSSound.beep()
        default: super.keyDown(with: event)
        }
    }

    // 读屏：侧栏是一个列表
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }
    override func accessibilityLabel() -> String? { "设置分类" }
    override func accessibilityChildren() -> [Any]? { items }
    override func accessibilitySelectedChildren() -> [Any]? { items.filter(\.isSelected) }

    private func buildContent() {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = SettingsLayout.sidebarBrandIconRadius
        icon.layer?.masksToBounds = true
        icon.translatesAutoresizingMaskIntoConstraints = false
        let name = SettingsLabel("FinderWand")
        name.font = SettingsTypography.brandTitle
        name.textColor = SettingsTheme.primaryText
        let subtitle = SettingsLabel("访达魔杖・自由扩展与增强")
        subtitle.font = SettingsTypography.caption
        subtitle.textColor = SettingsTheme.descriptionText
        let identity = NSStackView(views: [name, subtitle])
        identity.orientation = .vertical
        identity.alignment = .leading
        identity.spacing = SettingsLayout.textLineGap
        let brand = NSStackView(views: [icon, identity])
        brand.orientation = .horizontal
        brand.alignment = .centerY
        brand.spacing = SettingsLayout.sidebarBrandGap
        brand.translatesAutoresizingMaskIntoConstraints = false

        navigation.orientation = .vertical
        navigation.spacing = SettingsLayout.sidebarItemGap
        navigation.translatesAutoresizingMaskIntoConstraints = false
        for page in SettingsPage.allCases {
            let item = SettingsSidebarItem(page: page)
            item.target = self
            item.action = #selector(selectItem(_:))
            item.translatesAutoresizingMaskIntoConstraints = false
            item.heightAnchor.constraint(equalToConstant: SettingsLayout.sidebarItemHeight).isActive = true
            navigation.addArrangedSubview(item)
            items.append(item)
        }
        let version = SettingsLabel(AppInfo.displayVersion)
        version.alignment = .center
        version.font = SettingsTypography.sidebarVersion(for: version.stringValue)
        version.textColor = SettingsTheme.descriptionText.withAlphaComponent(0.35)
        version.translatesAutoresizingMaskIntoConstraints = false
        addSubview(brand)
        addSubview(navigation)
        addSubview(version)
        let brandTop = brand.topAnchor.constraint(equalTo: topAnchor, constant: SettingsLayout.sidebarBrandTop)
        brandTopConstraint = brandTop
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: SettingsLayout.sidebarBrandIconSize), icon.heightAnchor.constraint(equalToConstant: SettingsLayout.sidebarBrandIconSize),
            brandTop,
            brand.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsLayout.sidebarBrandInset),
            navigation.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: SettingsLayout.sidebarNavigationTop),
            navigation.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsLayout.sidebarNavigationLeading),
            navigation.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsLayout.sidebarNavigationTrailing),
            version.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsLayout.sidebarVersionInset),
            version.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SettingsLayout.sidebarVersionInset),
            version.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -SettingsLayout.sidebarVersionBottom)
        ])
    }

    @objc private func selectItem(_ sender: SettingsSidebarItem) { onSelect?(sender.page) }
}

/// 固定在页头下方的渐变遮罩。内容列表滚动进入此区域时仍可辨认但会逐步淡出。
private final class SettingsHeaderFadeView: NSView {
    private let gradient = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        gradient.colors = [
            SettingsTheme.mainBackground.cgColor,
            SettingsTheme.mainBackground.withAlphaComponent(0).cgColor
        ]
        gradient.locations = [0, 1]
        gradient.startPoint = CGPoint(x: 0.5, y: 1)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
        layer?.addSublayer(gradient)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        gradient.frame = bounds
    }
}
