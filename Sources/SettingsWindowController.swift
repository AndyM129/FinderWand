import AppKit

/// 原生设置窗口：应用级侧栏、卡片式内容区与页面历史。
final class SettingsWindowController: NSWindowController, NSWindowDelegate {

    private var history = SettingsNavigationHistory()
    private let sidebar = SettingsSidebarView()
    private let detailContainer = NSView()
    private let pageTitle = SettingsLabel("")
    private let headerStack = NSStackView()
    private let headerAccessoryContainer = NSView()
    private let pageContentContainer = NSView()
    private let headerBackground = NSView()
    private let headerFade = SettingsHeaderFadeView()
    private let backButton = NSButton(image: NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: "后退")!,
                                       target: nil, action: nil)
    private let forwardButton = NSButton(image: NSImage(systemSymbolName: "chevron.forward", accessibilityDescription: "前进")!,
                                          target: nil, action: nil)
    private var detailViewController: NSViewController?

    private let actions: SettingsActions

    init(actions: SettingsActions) {
        self.actions = actions
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "FinderWand 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 780, height: 540)
        window.delegate = self
        configureWindowContent()
        show(route: .page(.general), recordHistory: false)
    }

    required init?(coder: NSCoder) { nil }

    func showSettings() {
        if let window {
            let pointer = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? window.screen ?? NSScreen.main
            if let frame = screen?.visibleFrame {
                window.setFrameOrigin(NSPoint(x: (frame.midX - window.frame.width / 2).rounded(),
                                              y: (frame.midY - window.frame.height / 2).rounded()))
            }
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showInstalledPlugin(id: String) {
        guard let plugin = PluginService.shared.installedPlugins().first(where: { $0.id == id }) else { return }
        showSettings()
        show(route: .pluginDetail(plugin.entryURL.path), recordHistory: true)
    }

    #if DEBUG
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
        let divider = NSView()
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
        headerStack.spacing = 12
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
        navigation.spacing = 8
        navigation.translatesAutoresizingMaskIntoConstraints = false
        configureNavigationButton(backButton, action: #selector(goBack), tooltip: "后退")
        configureNavigationButton(forwardButton, action: #selector(goForward), tooltip: "前进")

        root.addSubview(sidebar)
        root.addSubview(divider)
        root.addSubview(detailContainer)
        root.addSubview(navigation)
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 256),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            detailContainer.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            detailContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            detailContainer.topAnchor.constraint(equalTo: root.topAnchor),
            detailContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            // 红绿灯在标题栏左端，前进/后退固定在侧栏标题栏右端，形成两端分布。
            navigation.trailingAnchor.constraint(equalTo: divider.leadingAnchor, constant: -6),
            // 22pt 点击区域以标题栏 16pt 中线为中心，和红绿灯的圆心对齐。
            navigation.topAnchor.constraint(equalTo: root.topAnchor, constant: 5)
        ])
        detailContainer.addSubview(pageContentContainer)
        detailContainer.addSubview(headerBackground)
        detailContainer.addSubview(headerStack)
        detailContainer.addSubview(headerAccessoryContainer)
        detailContainer.addSubview(headerFade)
        NSLayoutConstraint.activate([
            // 页头脱离内容层。较紧凑的上、左内边距与内容区对齐。
            headerStack.topAnchor.constraint(equalTo: detailContainer.topAnchor, constant: 32),
            headerStack.leadingAnchor.constraint(equalTo: detailContainer.leadingAnchor, constant: 34),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: headerAccessoryContainer.leadingAnchor, constant: -16),
            headerAccessoryContainer.trailingAnchor.constraint(equalTo: detailContainer.trailingAnchor, constant: -34),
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
                icon.widthAnchor.constraint(equalToConstant: 32),
                icon.heightAnchor.constraint(equalToConstant: 32)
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

    private func configureNavigationButton(_ button: NSButton, action: Selector, tooltip: String) {
        button.isBordered = false
        button.bezelStyle = .inline
        button.contentTintColor = SettingsTheme.secondaryText
        button.alphaValue = 0.72
        button.target = self
        button.action = action
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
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
        layer?.cornerRadius = 10
        icon.image = NSImage(systemSymbolName: page.symbolName, accessibilityDescription: page.title)
        icon.symbolConfiguration = .init(pointSize: 16, weight: .medium)
        icon.translatesAutoresizingMaskIntoConstraints = false
        label.font = SettingsTypography.rowTitle
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        addSubview(label)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18), icon.heightAnchor.constraint(equalToConstant: 18),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 11),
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

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appearance = NSAppearance(named: .darkAqua)
        material = .sidebar
        blendingMode = .behindWindow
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
        icon.layer?.cornerRadius = 12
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
        identity.spacing = 3
        let brand = NSStackView(views: [icon, identity])
        brand.orientation = .horizontal
        brand.alignment = .centerY
        brand.spacing = 10
        brand.translatesAutoresizingMaskIntoConstraints = false

        navigation.orientation = .vertical
        navigation.spacing = 5
        navigation.translatesAutoresizingMaskIntoConstraints = false
        for page in SettingsPage.allCases {
            let item = SettingsSidebarItem(page: page)
            item.target = self
            item.action = #selector(selectItem(_:))
            item.translatesAutoresizingMaskIntoConstraints = false
            item.heightAnchor.constraint(equalToConstant: 42).isActive = true
            navigation.addArrangedSubview(item)
            items.append(item)
        }
        let version = SettingsLabel(AppInfo.displayVersion)
        version.font = SettingsTypography.metadata
        version.textColor = SettingsTheme.descriptionText
        version.translatesAutoresizingMaskIntoConstraints = false
        addSubview(brand)
        addSubview(navigation)
        addSubview(version)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 52), icon.heightAnchor.constraint(equalToConstant: 52),
            brand.topAnchor.constraint(equalTo: topAnchor, constant: 64),
            brand.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            navigation.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 32),
            navigation.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            navigation.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            version.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 26),
            version.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -20)
        ])
    }

    @objc private func selectItem(_ sender: SettingsSidebarItem) { onSelect?(sender.page) }
}

enum SettingsTheme {
    static let sidebarTint = NSColor(srgbRed: 0.145, green: 0.145, blue: 0.145, alpha: 0.68)
    static let mainBackground = NSColor(srgbRed: 0.094, green: 0.094, blue: 0.094, alpha: 1)
    static let cardBackground = NSColor(srgbRed: 0.141, green: 0.141, blue: 0.141, alpha: 1)
    static let windowDivider = NSColor(srgbRed: 0.16, green: 0.16, blue: 0.16, alpha: 1)
    static let sidebarSelection = NSColor(srgbRed: 0.22, green: 0.22, blue: 0.22, alpha: 1)
    static let sidebarHover = NSColor(srgbRed: 0.188, green: 0.188, blue: 0.188, alpha: 1)
    static let divider = NSColor(calibratedWhite: 1, alpha: 0.045)
    static let primaryText = NSColor(calibratedWhite: 0.94, alpha: 1)
    static let sectionText = NSColor(srgbRed: 0.69, green: 0.69, blue: 0.69, alpha: 1)
    static let descriptionText = NSColor(srgbRed: 0.65, green: 0.65, blue: 0.65, alpha: 1)
    static let sidebarText = NSColor(calibratedWhite: 0.84, alpha: 1)
    static let secondaryText = NSColor(calibratedWhite: 0.57, alpha: 1)
    static let pluginMetadataText = NSColor(srgbRed: 0.54, green: 0.54, blue: 0.54, alpha: 1)
}

enum SettingsTypography {
    static let pageTitle = NSFont.systemFont(ofSize: 27, weight: .bold)
    static let brandTitle = NSFont.systemFont(ofSize: 22, weight: .bold)
    static let sectionTitle = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let rowTitle = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let description = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let caption = NSFont.systemFont(ofSize: 12)
    static let metadata = NSFont.systemFont(ofSize: 11, weight: .medium)
}

enum SettingsLayout {
    static let headerFadeHeight: CGFloat = 40
    static let contentBottomInset: CGFloat = 34
    static let contentHorizontalInset: CGFloat = 34
    static let listRowInset: CGFloat = 18
    static let listRowHeight: CGFloat = 70
    static let symbolButtonSize: CGFloat = 28
    static let listRowVerticalInset: CGFloat = 12
    static let pathRowHeight: CGFloat = 112
    static let pathFieldHeight: CGFloat = 32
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
