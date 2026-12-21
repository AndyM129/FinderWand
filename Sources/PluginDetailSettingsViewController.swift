import AppKit

/// 插件详情子页：页头承载身份与操作，正文为摘要与「概览 / 说明 / 主脚本 / 更新日志」标签页。
/// 默认只读；进入编辑模式后，文件标签页可编辑并保存。整页只有一条滚动条。
final class PluginDetailSettingsViewController: SettingsPageViewController, NSTextViewDelegate {
    private enum Tab: Int, CaseIterable {
        case overview, readme, script, changelog

        var title: String {
            switch self {
            case .overview: return "插件信息"
            case .readme: return "说明"
            case .script: return "主脚本"
            case .changelog: return "更新日志"
            }
        }
    }

    private let plugin: PluginService.InstalledPlugin
    private let actions: SettingsActions
    private var tab: Tab = .overview
    private var isEditing = false
    private var savedText = ""
    private var savedModificationDate: Date?
    private var editor: NSTextView?
    private var editorStatus: SettingsLabel?
    private var saveButton: NSButton?
    private var revertButton: NSButton?
    private var editButton: NSButton?

    private var folder: URL { plugin.entryURL.deletingLastPathComponent() }

    init(plugin: PluginService.InstalledPlugin, actions: SettingsActions) {
        self.plugin = plugin
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - 页头

    override func headerIcon() -> NSImageView? {
        let icon = NSImageView(image: NSImage(systemSymbolName: "puzzlepiece.extension", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 22, weight: .medium)
        icon.contentTintColor = SettingsTheme.secondaryText
        icon.imageScaling = .scaleProportionallyUpOrDown
        PluginIconLoader.resolveImage(raw: plugin.metadata.iconUrl, pluginFolder: folder) { image in
            if let image { icon.image = PluginIconLoader.rounded(image, side: 64) }
        }
        return icon
    }

    override func headerAccessory() -> NSView? {
        let edit = iconButton("square.and.pencil", tooltip: "编辑插件文件", action: #selector(toggleEditing))
        editButton = edit
        let reveal = iconButton("folder", tooltip: "在 Finder 中显示", action: #selector(reveal))
        let more = iconButton("ellipsis.circle", tooltip: "更多操作", action: #selector(showMoreMenu(_:)))
        let toggle = NSSwitch()
        toggle.state = plugin.metadata.enabled ? .on : .off
        toggle.toolTip = plugin.metadata.enabled ? "已启用，点击停用" : "已停用，点击启用"
        toggle.setAccessibilityLabel("启用插件")
        toggle.target = self
        toggle.action = #selector(toggleEnabled(_:))

        let stack = NSStackView(views: [edit, reveal, more, toggle])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.setCustomSpacing(16, after: more)
        updateEditButton()
        return stack
    }

    private func iconButton(_ symbol: String, tooltip: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.isBordered = false
        button.bezelStyle = .inline
        button.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        button.contentTintColor = SettingsTheme.sidebarText
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    private func updateEditButton() {
        editButton?.contentTintColor = isEditing ? .controlAccentColor : SettingsTheme.sidebarText
        editButton?.toolTip = isEditing ? "结束编辑" : "编辑插件文件"
        editButton?.setAccessibilityLabel(editButton?.toolTip)
    }

    // MARK: - 正文

    override func buildContent() {
        editor = nil
        editorStatus = nil
        saveButton = nil
        revertButton = nil
        content.spacing = 0
        addStretched(summary())
        content.setCustomSpacing(Self.summaryToTabs, after: content.arrangedSubviews.last!)
        addStretched(tabBar())
        content.setCustomSpacing(Self.tabsToContent, after: content.arrangedSubviews.last!)
        switch tab {
        case .overview: addOverview()
        case .readme: addDocument(fileName: "README.md", isScript: false)
        case .script: addDocument(fileName: "main.sh", isScript: true)
        case .changelog: addDocument(fileName: "CHANGELOG.md", isScript: false)
        }
    }

    override func canLeavePage() -> Bool {
        discardOrSaveIfNeeded()
    }

    #if DEBUG
    /// 调试自检：依次切换每个标签页，汇报摘要→标签栏、标签栏→内容的实际间距，以及键值行高度
    func debugMeasureTabs() -> String {
        // 先把首个标签页也走一遍完整重建与布局，保证四个标签页的测量条件一致
        rebuild()
        view.layoutSubtreeIfNeeded()
        return Tab.allCases.map { next -> String in
            tab = next
            rebuild()
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            view.window?.contentView?.layoutSubtreeIfNeeded()
            view.layoutSubtreeIfNeeded()
            let rows = content.arrangedSubviews
            guard rows.count >= 3 else { return "\(next.title)=rows\(rows.count)" }
            // NSStackView 非翻转坐标：上方元素 minY 更大，间距 = 上方 minY − 下方 maxY
            let gapA = rows[0].frame.minY - rows[1].frame.maxY
            let gapB = rows[1].frame.minY - rows[2].frame.maxY
            var detail = ""
            let summary = rows[0]
            let parts = summary.subviews.map { "\(type(of: $0)):y\(Int($0.frame.minY))h\(Int($0.frame.height))" }
            detail += " summary=\(Int(summary.frame.minY))..\(Int(summary.frame.maxY))[\(parts.joined(separator: ","))]"
            detail += " tabs=\(Int(rows[1].frame.minY))..\(Int(rows[1].frame.maxY)) content=\(Int(content.frame.height))"
            if next == .overview, let group = rows[2] as? NSStackView {
                let heights = group.arrangedSubviews.filter { $0.frame.height > 2 }.map { Int($0.frame.height) }
                detail += " rowHeights=\(heights)"
            }
            return "\(next.title): summary→tabs=\(Int(gapA)) tabs→content=\(Int(gapB))\(detail)"
        }.joined(separator: " | ")
    }
    #endif

    /// 摘要与标签栏、标签栏与内容的间距，所有标签页统一使用
    private static let summaryToTabs: CGFloat = 22
    private static let tabsToContent: CGFloat = 16

    private func summary() -> NSView {
        let metadata = plugin.metadata
        let meta = SettingsLabel([metadata.version.map { "v\($0)" }, plugin.id, metadata.author].compactMap { $0 }.joined(separator: " · "))
        meta.font = .systemFont(ofSize: 12, weight: .medium)
        meta.textColor = SettingsTheme.secondaryText

        let description = SettingsLabel(metadata.pluginDescription ?? "未填写插件描述")
        description.font = .systemFont(ofSize: 13)
        description.textColor = SettingsTheme.sidebarText
        description.usesSingleLineMode = false
        description.maximumNumberOfLines = 2
        description.lineBreakMode = .byTruncatingTail
        description.cell?.wraps = true
        description.cell?.truncatesLastVisibleLine = true
        description.setContentCompressionResistancePriority(.required, for: .vertical)

        var chips: [String] = metadata.entries.map { $0 == .contextMenu ? "右键菜单" : "工具栏" }.sorted()
        chips.append(metadata.schemaRejection(pluginID: plugin.id) == nil ? "schema 2 兼容" : "需升级到 schema 2")
        chips += metadata.permissions.map { "需要 " + PluginPermission.displayName($0) }
        chips += metadata.tags
        let chipRow = WrappingChipsView(chips: chips.map(chip))

        let stack = NSStackView(views: [meta, description, chipRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(12, after: description)
        // 三段都不允许被压缩：垂直空间不足时让外层滚动，而不是把摘要文字压成 0 高度
        for view in [meta, description] as [NSView] {
            view.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        stack.setHuggingPriority(.required, for: .vertical)
        chipRow.translatesAutoresizingMaskIntoConstraints = false
        chipRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        description.translatesAutoresizingMaskIntoConstraints = false
        // 描述与摘要同宽（不超过 620），保证换行宽度确定；否则首次布局时按较窄宽度折行，高度会被算错
        let fullWidth = description.widthAnchor.constraint(equalTo: stack.widthAnchor)
        fullWidth.priority = .defaultHigh
        fullWidth.isActive = true
        description.widthAnchor.constraint(lessThanOrEqualToConstant: 620).isActive = true
        return stack
    }

    private func chip(_ text: String) -> NSView {
        let label = SettingsLabel(text)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = SettingsTheme.sidebarText
        label.translatesAutoresizingMaskIntoConstraints = false
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = SettingsTheme.cardBackground.cgColor
        box.layer?.cornerRadius = 9
        box.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: 20),
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -9),
            label.centerYAnchor.constraint(equalTo: box.centerYAnchor)
        ])
        return box
    }

    private func tabBar() -> NSView {
        let selector = NSSegmentedControl(labels: Tab.allCases.map(\.title), trackingMode: .selectOne,
                                          target: self, action: #selector(selectTab(_:)))
        selector.selectedSegment = tab.rawValue
        selector.translatesAutoresizingMaskIntoConstraints = false

        let bar = NSView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(selector)
        var constraints = [
            bar.heightAnchor.constraint(equalToConstant: 28),
            selector.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            selector.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
        ]
        if isEditing, tab != .overview {
            let status = SettingsLabel("")
            status.font = .systemFont(ofSize: 11, weight: .medium)
            status.textColor = SettingsTheme.secondaryText
            status.translatesAutoresizingMaskIntoConstraints = false
            editorStatus = status
            let revert = button("还原", action: #selector(revertDocument))
            revert.translatesAutoresizingMaskIntoConstraints = false
            revertButton = revert
            let save = button("保存", action: #selector(saveDocument))
            save.keyEquivalent = "s"
            save.keyEquivalentModifierMask = [.command]
            save.translatesAutoresizingMaskIntoConstraints = false
            saveButton = save
            [status, revert, save].forEach(bar.addSubview)
            constraints += [
                save.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
                save.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
                revert.trailingAnchor.constraint(equalTo: save.leadingAnchor, constant: -8),
                revert.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
                status.trailingAnchor.constraint(equalTo: revert.leadingAnchor, constant: -12),
                status.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
                status.leadingAnchor.constraint(greaterThanOrEqualTo: selector.trailingAnchor, constant: 12)
            ]
        }
        NSLayoutConstraint.activate(constraints)
        return bar
    }

    // MARK: - 概览

    private func addOverview() {
        addSection("")
        let entries = PluginMetadataStore.rawEntries(forEntry: plugin.entryURL)
        if entries.isEmpty {
            addCard(title: "未声明元信息", subtitle: "main.sh 头部缺少 # --- 元信息块。")
        }
        for entry in entries {
            addMetadataRow(key: entry.key, value: entry.value)
        }
        if plugin.metadata.entries.contains(.toolbar) {
            let hasButton = ToolbarButtonManager.shared.button(for: plugin.id) != nil
            addSection("Finder 工具栏")
            addCard(title: hasButton ? "按钮已生成" : "尚未生成按钮",
                    subtitle: hasButton ? "按住 ⌘ 可把按钮拖入或拖出 Finder 工具栏。" : "生成后按住 ⌘ 把按钮拖到 Finder 工具栏。",
                    control: buttons(hasButton
                        ? [("重新生成", #selector(generateToolbar)), ("移除", #selector(removeToolbar))]
                        : [("生成按钮", #selector(generateToolbar))]))
        }
    }

    /// 一行「键 值」。所有行左对齐到同一列、同一基线；行高由内容决定，不会被父视图拉伸。
    /// 数组值显示为 `#a #b` 文本，过长时换行。
    private func addMetadataRow(key: String, value: String) {
        let valueView: NSView
        if let items = PluginMetadataStore.arrayItems(value), !items.isEmpty {
            let isTags = key == "tags"
            let label = SettingsLabel(items.map { isTags ? "#\($0)" : $0 }.joined(separator: isTags ? "  " : ", "))
            label.font = .systemFont(ofSize: 13)
            label.textColor = SettingsTheme.primaryText
            label.usesSingleLineMode = false
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byWordWrapping
            label.cell?.wraps = true
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            valueView = label
        } else if let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            let link = NSButton(title: value, target: self, action: #selector(openLink(_:)))
            link.isBordered = false
            link.bezelStyle = .inline
            link.contentTintColor = .linkColor
            link.font = .systemFont(ofSize: 13)
            link.alignment = .left
            link.imagePosition = .noImage
            link.lineBreakMode = .byTruncatingMiddle
            link.toolTip = value
            link.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            valueView = link
        } else {
            let label = SettingsLabel(value.isEmpty ? "—" : value)
            label.font = .systemFont(ofSize: 13)
            label.textColor = SettingsTheme.primaryText
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            valueView = label
        }

        let keyLabel = SettingsLabel(key)
        keyLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        keyLabel.textColor = SettingsTheme.secondaryText
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        valueView.translatesAutoresizingMaskIntoConstraints = false

        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(keyLabel)
        row.addSubview(valueView)
        NSLayoutConstraint.activate([
            keyLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 22),
            keyLabel.widthAnchor.constraint(equalToConstant: 120),
            keyLabel.firstBaselineAnchor.constraint(equalTo: valueView.firstBaselineAnchor),
            valueView.leadingAnchor.constraint(equalTo: keyLabel.trailingAnchor, constant: 12),
            valueView.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -22),
            valueView.topAnchor.constraint(equalTo: row.topAnchor, constant: 11),
            valueView.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -11),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
        ])
        // 行高完全由内容决定；拉伸优先级拉满，父视图有多余空间时不会分给某一行
        row.setContentHuggingPriority(.required, for: .vertical)
        valueView.setContentHuggingPriority(.required, for: .vertical)
        addRow(row)
    }

    // MARK: - 文件标签页

    private func addDocument(fileName: String, isScript: Bool) {
        let url = folder.appendingPathComponent(fileName)
        let exists = FileManager.default.fileExists(atPath: url.path)
        if !isEditing {
            guard exists, let text = try? String(contentsOf: url, encoding: .utf8) else {
                addCard(title: "暂无 \(fileName)", subtitle: "点击右上角的编辑按钮可创建该文件。")
                return
            }
            let attributed = isScript
                ? ShellHighlighter.highlight(text, font: .monospacedSystemFont(ofSize: 12, weight: .regular),
                                             baseColor: SettingsTheme.primaryText)
                : MarkdownRenderer.render(text)
            addStretched(textPanel(attributed: attributed, editable: false))
            return
        }

        savedText = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        savedModificationDate = modificationDate(for: url)
        addStretched(textPanel(attributed: monospaced(savedText), editable: true))
        updateEditorState()
    }

    private func textPanel(attributed: NSAttributedString, editable: Bool) -> NSView {
        let panel = NSView()
        panel.wantsLayer = true
        panel.layer?.backgroundColor = SettingsTheme.cardBackground.cgColor
        panel.layer?.cornerRadius = 16
        panel.translatesAutoresizingMaskIntoConstraints = false

        let text = AutoHeightTextView()
        text.isRichText = !editable
        text.isEditable = editable
        text.isSelectable = true
        text.drawsBackground = false
        text.allowsUndo = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.textContainerInset = NSSize(width: 18, height: 16)
        text.insertionPointColor = SettingsTheme.primaryText
        text.textStorage?.setAttributedString(attributed)
        text.typingAttributes = monospacedAttributes
        text.translatesAutoresizingMaskIntoConstraints = false
        if editable {
            text.delegate = self
            editor = text
        }
        panel.addSubview(text)
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            text.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            text.topAnchor.constraint(equalTo: panel.topAnchor),
            text.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            panel.heightAnchor.constraint(greaterThanOrEqualToConstant: 120)
        ])
        return panel
    }

    private var monospacedAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
         .foregroundColor: SettingsTheme.primaryText]
    }

    private func monospaced(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: monospacedAttributes)
    }

    /// 先加入内容栈，再与其等宽。约束两端须已在同一视图层级，否则 AppKit 抛异常并中断页面构建。
    private func addStretched(_ view: NSView) {
        content.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
    }

    private var currentFileName: String? {
        switch tab {
        case .overview: return nil
        case .readme: return "README.md"
        case .script: return "main.sh"
        case .changelog: return "CHANGELOG.md"
        }
    }

    private var currentFileURL: URL? { currentFileName.map { folder.appendingPathComponent($0) } }

    // MARK: - 编辑状态

    private func updateEditorState(message: String? = nil) {
        guard let url = currentFileURL, let name = currentFileName else { return }
        let exists = FileManager.default.fileExists(atPath: url.path)
        let dirty = isDirty
        saveButton?.isEnabled = dirty || !exists
        revertButton?.isEnabled = dirty
        editorStatus?.stringValue = message ?? {
            if dirty { return "\(name) · 未保存" }
            return exists ? name : "\(name) · 保存后创建"
        }()
    }

    private var isDirty: Bool {
        guard isEditing, let editor else { return false }
        return editor.string != savedText
    }

    private func discardOrSaveIfNeeded() -> Bool {
        guard isDirty, let name = currentFileName else { return true }
        let alert = NSAlert()
        alert.messageText = "保存对 \(name) 的修改？"
        alert.informativeText = "如果不保存，修改将会丢失。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "不保存")
        alert.addButton(withTitle: "取消")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    @discardableResult
    private func save() -> Bool {
        guard let text = editor?.string, let url = currentFileURL, let name = currentFileName else { return false }
        if modificationDate(for: url) != savedModificationDate {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "\(name) 已在外部修改"
            alert.informativeText = "覆盖保存会丢弃外部修改。可以先还原并查看最新内容。"
            alert.addButton(withTitle: "覆盖保存")
            alert.addButton(withTitle: "还原为磁盘内容")
            alert.addButton(withTitle: "取消")
            switch alert.runModal() {
            case .alertFirstButtonReturn: break
            case .alertSecondButtonReturn:
                rebuild()
                return false
            default:
                return false
            }
        }
        do {
            let permissions = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions]
            try text.write(to: url, atomically: true, encoding: .utf8)
            if let permissions {
                try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
            }
            savedText = text
            savedModificationDate = modificationDate(for: url)
            if tab == .script { PluginMetadataStore.invalidateCache(path: url.path) }
            updateEditorState(message: "\(name) · 已保存")
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: nil)
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    private func modificationDate(for url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    }

    func textDidChange(_ notification: Notification) {
        updateEditorState()
    }

    // MARK: - 动作

    @objc private func selectTab(_ sender: NSSegmentedControl) {
        guard let next = Tab(rawValue: sender.selectedSegment), next != tab else { return }
        guard discardOrSaveIfNeeded() else {
            sender.selectedSegment = tab.rawValue
            return
        }
        tab = next
        rebuild()
    }

    @objc private func toggleEditing() {
        if isEditing {
            guard discardOrSaveIfNeeded() else { return }
            isEditing = false
        } else {
            isEditing = true
            if tab == .overview { tab = .script }
        }
        updateEditButton()
        rebuild()
        if isEditing, tab == .script, let editor {
            view.window?.makeFirstResponder(editor)
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
        }
    }

    @objc private func saveDocument() { save() }

    @objc private func revertDocument() { rebuild() }

    @objc private func showMoreMenu(_ sender: NSButton) {
        let menu = NSMenu()
        let export = NSMenuItem(title: "导出 ZIP…", action: #selector(exportZip), keyEquivalent: "")
        export.target = self
        menu.addItem(export)
        menu.addItem(.separator())
        let uninstall = NSMenuItem(title: "卸载插件…", action: #selector(uninstall), keyEquivalent: "")
        uninstall.target = self
        menu.addItem(uninstall)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func openLink(_ sender: NSButton) {
        guard let url = URL(string: sender.title) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func toggleEnabled(_ sender: NSSwitch) {
        let succeeded = PluginMetadataStore.setEnabled(sender.state == .on, forEntry: plugin.entryURL)
        if succeeded {
            sender.toolTip = sender.state == .on ? "已启用，点击停用" : "已停用，点击启用"
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: nil)
            if tab == .overview { rebuild() }
        } else {
            sender.state = sender.state == .on ? .off : .on
            NSSound.beep()
        }
    }

    @objc private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
    @objc private func exportZip() { actions.exportPlugin(folder) }
    @objc private func generateToolbar() { actions.generateToolbarButton(plugin) }
    @objc private func removeToolbar() { actions.removeToolbarButton(plugin) }
    @objc private func uninstall() { actions.uninstallPlugin(folder) }
}

/// 按内容撑开高度的文本视图，让文件内容随整页滚动，不出现内层滚动条。
private final class AutoHeightTextView: NSTextView {
    override var intrinsicContentSize: NSSize {
        guard let container = textContainer, let manager = layoutManager else { return super.intrinsicContentSize }
        manager.ensureLayout(for: container)
        let height = manager.usedRect(for: container).height + textContainerInset.height * 2
        return NSSize(width: NSView.noIntrinsicMetric, height: ceil(height))
    }

    override func didChangeText() {
        super.didChangeText()
        invalidateIntrinsicContentSize()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { invalidateIntrinsicContentSize() }
    }
}
