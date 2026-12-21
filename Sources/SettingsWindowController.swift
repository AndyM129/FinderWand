import AppKit

/// 原生设置窗口：应用级侧栏、卡片式内容区与页面历史。
final class SettingsWindowController: NSWindowController {

    private var history = SettingsNavigationHistory()
    private let sidebar = SettingsSidebarView()
    private let detailContainer = NSView()
    private let navigationControl = NSSegmentedControl(
        images: [
            NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: "后退")!,
            NSImage(systemSymbolName: "chevron.forward", accessibilityDescription: "前进")!
        ], trackingMode: .momentary, target: nil, action: nil
    )
    private var detailViewController: NSViewController?

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1_080, height: 720),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "FinderWand 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 900, height: 620)
        configureWindowContent()
        show(page: .general, recordHistory: false)
    }

    required init?(coder: NSCoder) { nil }

    func showSettings() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureWindowContent() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = SettingsTheme.mainBackground.cgColor
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = SettingsTheme.divider.cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.onSelect = { [weak self] page in self?.show(page: page, recordHistory: true) }
        detailContainer.translatesAutoresizingMaskIntoConstraints = false
        navigationControl.translatesAutoresizingMaskIntoConstraints = false
        navigationControl.segmentStyle = .texturedRounded
        navigationControl.controlSize = .large
        navigationControl.target = self
        navigationControl.action = #selector(navigateHistory(_:))
        navigationControl.setWidth(42, forSegment: 0)
        navigationControl.setWidth(42, forSegment: 1)

        root.addSubview(sidebar)
        root.addSubview(divider)
        root.addSubview(detailContainer)
        root.addSubview(navigationControl)
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 292),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            detailContainer.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            detailContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            detailContainer.topAnchor.constraint(equalTo: root.topAnchor),
            detailContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            navigationControl.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 34),
            navigationControl.topAnchor.constraint(equalTo: root.topAnchor, constant: 22)
        ])
        window?.contentView = root
    }

    private func show(page: SettingsPage, recordHistory: Bool) {
        if recordHistory { history.navigate(to: page) }
        sidebar.select(page: page)
        let controller: NSViewController = page == .general
            ? GeneralSettingsViewController()
            : PlaceholderSettingsViewController(page: page)
        detailViewController?.view.removeFromSuperview()
        detailViewController = controller
        let detail = controller.view
        detail.translatesAutoresizingMaskIntoConstraints = false
        detailContainer.addSubview(detail)
        NSLayoutConstraint.activate([
            detail.leadingAnchor.constraint(equalTo: detailContainer.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: detailContainer.trailingAnchor),
            detail.topAnchor.constraint(equalTo: detailContainer.topAnchor),
            detail.bottomAnchor.constraint(equalTo: detailContainer.bottomAnchor)
        ])
        navigationControl.setEnabled(history.canGoBack, forSegment: 0)
        navigationControl.setEnabled(history.canGoForward, forSegment: 1)
    }

    @objc private func navigateHistory(_ sender: NSSegmentedControl) {
        let page = sender.selectedSegment == 0 ? history.goBack() : history.goForward()
        sender.selectedSegment = -1
        guard let page else { return }
        show(page: page, recordHistory: false)
    }
}

private final class SettingsSidebarItem: NSControl {
    let page: SettingsPage
    private let icon = NSImageView()
    private let label: NSTextField
    var isSelected = false { didSet { updateAppearance() } }

    init(page: SettingsPage) {
        self.page = page
        label = NSTextField(labelWithString: page.title)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 13
        icon.image = NSImage(systemSymbolName: page.symbolName, accessibilityDescription: page.title)
        icon.symbolConfiguration = .init(pointSize: 18, weight: .medium)
        icon.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 16, weight: .semibold)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        addSubview(label)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 17),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 22), icon.heightAnchor.constraint(equalToConstant: 22),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 13),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        updateAppearance()
    }

    required init?(coder: NSCoder) { nil }
    override func mouseUp(with event: NSEvent) { sendAction(action, to: target) }

    private func updateAppearance() {
        layer?.backgroundColor = (isSelected ? SettingsTheme.sidebarSelection : .clear).cgColor
        let color = isSelected ? SettingsTheme.primaryText : SettingsTheme.sidebarText
        label.textColor = color
        icon.contentTintColor = color
    }
}

private final class SettingsSidebarView: NSView {
    var onSelect: ((SettingsPage) -> Void)?
    private var items: [SettingsSidebarItem] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = SettingsTheme.sidebarBackground.cgColor
        buildContent()
    }

    required init?(coder: NSCoder) { nil }
    func select(page: SettingsPage) { items.forEach { $0.isSelected = $0.page == page } }

    private func buildContent() {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 12
        icon.layer?.masksToBounds = true
        icon.translatesAutoresizingMaskIntoConstraints = false
        let name = NSTextField(labelWithString: "FinderWand")
        name.font = .systemFont(ofSize: 25, weight: .bold)
        name.textColor = SettingsTheme.primaryText
        let subtitle = NSTextField(labelWithString: "文件操作工具")
        subtitle.font = .systemFont(ofSize: 13, weight: .medium)
        subtitle.textColor = SettingsTheme.secondaryText
        let identity = NSStackView(views: [name, subtitle])
        identity.orientation = .vertical
        identity.alignment = .leading
        identity.spacing = 3
        let brand = NSStackView(views: [icon, identity])
        brand.orientation = .horizontal
        brand.alignment = .centerY
        brand.spacing = 12
        brand.translatesAutoresizingMaskIntoConstraints = false

        let navigation = NSStackView()
        navigation.orientation = .vertical
        navigation.spacing = 7
        navigation.translatesAutoresizingMaskIntoConstraints = false
        for page in SettingsPage.allCases {
            let item = SettingsSidebarItem(page: page)
            item.target = self
            item.action = #selector(selectItem(_:))
            item.translatesAutoresizingMaskIntoConstraints = false
            item.heightAnchor.constraint(equalToConstant: 48).isActive = true
            navigation.addArrangedSubview(item)
            items.append(item)
        }
        let version = NSTextField(labelWithString: AppInfo.displayVersion)
        version.font = .systemFont(ofSize: 12, weight: .medium)
        version.textColor = SettingsTheme.secondaryText
        version.translatesAutoresizingMaskIntoConstraints = false
        addSubview(brand)
        addSubview(navigation)
        addSubview(version)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 48), icon.heightAnchor.constraint(equalToConstant: 48),
            brand.topAnchor.constraint(equalTo: topAnchor, constant: 84),
            brand.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32),
            navigation.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 46),
            navigation.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            navigation.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            version.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32),
            version.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -26)
        ])
    }

    @objc private func selectItem(_ sender: SettingsSidebarItem) { onSelect?(sender.page) }
}

private final class PlaceholderSettingsViewController: NSViewController {
    private let page: SettingsPage
    init(page: SettingsPage) { self.page = page; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { nil }
    override func loadView() {
        view = NSView()
        let title = NSTextField(labelWithString: page.title)
        title.font = .systemFont(ofSize: 34, weight: .bold)
        title.textColor = SettingsTheme.primaryText
        let message = NSTextField(labelWithString: "此模块将在后续迭代中实现。")
        message.font = .systemFont(ofSize: 15)
        message.textColor = SettingsTheme.secondaryText
        let stack = NSStackView(views: [title, message])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 74),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 58)
        ])
    }
}

enum SettingsTheme {
    static let sidebarBackground = NSColor(calibratedRed: 0.108, green: 0.108, blue: 0.122, alpha: 1)
    static let mainBackground = NSColor(calibratedRed: 0.061, green: 0.061, blue: 0.070, alpha: 1)
    static let cardBackground = NSColor(calibratedRed: 0.094, green: 0.094, blue: 0.106, alpha: 1)
    static let sidebarSelection = NSColor(calibratedRed: 0.075, green: 0.075, blue: 0.084, alpha: 1)
    static let divider = NSColor(calibratedWhite: 1, alpha: 0.045)
    static let primaryText = NSColor(calibratedWhite: 0.94, alpha: 1)
    static let sidebarText = NSColor(calibratedWhite: 0.84, alpha: 1)
    static let secondaryText = NSColor(calibratedWhite: 0.57, alpha: 1)
}
