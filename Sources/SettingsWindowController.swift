import AppKit

/// 原生设置窗口：固定侧栏、页面切换与前进/后退历史。
final class SettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSToolbarDelegate, NSWindowDelegate {

    private var history = SettingsNavigationHistory()
    private let sidebarTable = NSTableView()
    private let detailContainer = NSView()
    private let backItemIdentifier = NSToolbarItem.Identifier("SettingsBack")
    private let forwardItemIdentifier = NSToolbarItem.Identifier("SettingsForward")
    private var detailViewController: NSViewController?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "FinderWand 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 760, height: 520)
        window.delegate = self
        configureWindowContent()
        configureToolbar()
        show(page: .general, recordHistory: false)
    }

    required init?(coder: NSCoder) { nil }

    func showSettings() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureWindowContent() {
        let splitView = NSSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.translatesAutoresizingMaskIntoConstraints = false

        let sidebar = makeSidebar()
        splitView.addSubview(sidebar)
        splitView.addSubview(detailContainer)

        let root = NSView()
        root.addSubview(splitView)
        NSLayoutConstraint.activate([
            splitView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            splitView.topAnchor.constraint(equalTo: root.topAnchor),
            splitView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 220)
        ])
        splitView.setPosition(220, ofDividerAt: 0)
        window?.contentView = root
    }

    private func makeSidebar() -> NSView {
        let effect = NSVisualEffectView()
        effect.material = .sidebar
        effect.blendingMode = .behindWindow
        effect.state = .active

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false

        let name = NSTextField(labelWithString: "FinderWand")
        name.font = .systemFont(ofSize: 14, weight: .semibold)
        let nameStack = NSStackView(views: [icon, name])
        nameStack.orientation = .horizontal
        nameStack.alignment = .centerY
        nameStack.spacing = 8
        nameStack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        sidebarTable.headerView = nil
        sidebarTable.style = .sourceList
        sidebarTable.dataSource = self
        sidebarTable.delegate = self
        sidebarTable.rowHeight = 30
        sidebarTable.selectionHighlightStyle = .sourceList
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SettingsPage"))
        sidebarTable.addTableColumn(column)
        scroll.documentView = sidebarTable

        let version = NSTextField(labelWithString: AppInfo.displayVersion)
        version.font = .systemFont(ofSize: 11)
        version.textColor = .secondaryLabelColor
        version.translatesAutoresizingMaskIntoConstraints = false

        effect.addSubview(nameStack)
        effect.addSubview(scroll)
        effect.addSubview(version)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),
            nameStack.topAnchor.constraint(equalTo: effect.topAnchor, constant: 18),
            nameStack.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 18),
            nameStack.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: nameStack.bottomAnchor, constant: 16),
            scroll.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: version.topAnchor, constant: -12),
            version.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 18),
            version.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -16)
        ])
        return effect
    }

    private func configureToolbar() {
        let toolbar = NSToolbar(identifier: "FinderWandSettingsToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        window?.toolbar = toolbar
    }

    private func show(page: SettingsPage, recordHistory: Bool) {
        if recordHistory { history.navigate(to: page) }
        sidebarTable.selectRowIndexes(IndexSet(integer: SettingsPage.allCases.firstIndex(of: page) ?? 0), byExtendingSelection: false)

        let controller: NSViewController
        if page == .general {
            controller = GeneralSettingsViewController()
        } else {
            controller = PlaceholderSettingsViewController(page: page)
        }
        replaceDetail(with: controller)
        updateToolbar()
    }

    private func replaceDetail(with controller: NSViewController) {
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
    }

    private func updateToolbar() {
        window?.toolbar?.validateVisibleItems()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { SettingsPage.allCases.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let page = SettingsPage.allCases[row]
        let cell = NSTableCellView()
        let image = NSImageView(image: NSImage(systemSymbolName: page.symbolName, accessibilityDescription: nil) ?? NSImage())
        image.contentTintColor = .secondaryLabelColor
        image.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: page.title)
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(image)
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6)
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = sidebarTable.selectedRow
        guard row >= 0 else { return }
        let page = SettingsPage.allCases[row]
        guard page != history.current else { return }
        show(page: page, recordHistory: true)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [backItemIdentifier, forwardItemIdentifier, .flexibleSpace]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [backItemIdentifier, forwardItemIdentifier, .flexibleSpace]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        if itemIdentifier == backItemIdentifier {
            item.label = "后退"
            item.toolTip = "后退"
            item.image = NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: "后退")
            item.target = self
            item.action = #selector(goBack)
        } else if itemIdentifier == forwardItemIdentifier {
            item.label = "前进"
            item.toolTip = "前进"
            item.image = NSImage(systemSymbolName: "chevron.forward", accessibilityDescription: "前进")
            item.target = self
            item.action = #selector(goForward)
        } else {
            return nil
        }
        return item
    }

    func validateToolbarItem(_ toolbarItem: NSToolbarItem) -> Bool {
        if toolbarItem.itemIdentifier == backItemIdentifier { return history.canGoBack }
        if toolbarItem.itemIdentifier == forwardItemIdentifier { return history.canGoForward }
        return true
    }

    @objc private func goBack() {
        guard let page = history.goBack() else { return }
        show(page: page, recordHistory: false)
    }

    @objc private func goForward() {
        guard let page = history.goForward() else { return }
        show(page: page, recordHistory: false)
    }
}

/// 尚未进入实现范围的页面会明确提示，保留框架和导航路径但不伪造功能状态。
private final class PlaceholderSettingsViewController: NSViewController {
    private let page: SettingsPage

    init(page: SettingsPage) {
        self.page = page
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = NSView()
        let title = NSTextField(labelWithString: page.title)
        title.font = .systemFont(ofSize: 24, weight: .bold)
        let message = NSTextField(wrappingLabelWithString: "此模块将在后续迭代中实现。")
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 13)
        let stack = NSStackView(views: [title, message])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 32),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -36)
        ])
    }
}
