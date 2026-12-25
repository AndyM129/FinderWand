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
    private var markdownPreview: AutoHeightTextView?

    private var folder: URL { plugin.entryURL.deletingLastPathComponent() }

    init(plugin: PluginService.InstalledPlugin, actions: SettingsActions) {
        self.plugin = plugin
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshOverview),
                                               name: MenuBarController.pluginsDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func refreshOverview() {
        guard isViewLoaded, tab == .overview else { return }
        rebuild()
    }

    // MARK: - 页头

    override func headerIcon() -> NSImageView? {
        let icon = NSImageView(image: NSImage(systemSymbolName: "puzzlepiece.extension", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = SettingsTypography.pluginHeaderPlaceholderSymbol
        icon.contentTintColor = SettingsTheme.secondaryText
        icon.imageScaling = .scaleProportionallyUpOrDown
        PluginIconLoader.resolveImage(raw: plugin.metadata.iconUrl, pluginFolder: folder) { image in
            if let image { icon.image = PluginIconLoader.rounded(image, side: SettingsLayout.pluginHeaderIconRasterSize) }
        }
        return icon
    }

    override func headerAccessory() -> NSView? {
        let edit = iconButton("square.and.pencil", tooltip: "编辑插件文件", action: #selector(toggleEditing))
        editButton = edit
        let reveal = iconButton("folder", tooltip: "在 Finder 中显示", action: #selector(reveal))
        let more = iconButton("ellipsis.circle", tooltip: "更多操作", action: #selector(showMoreMenu(_:)))
        let toggle = smallSwitch()
        toggle.state = plugin.metadata.enabled ? .on : .off
        toggle.toolTip = plugin.metadata.enabled ? "已启用，点击停用" : "已停用，点击启用"
        toggle.setAccessibilityLabel("启用插件")
        toggle.target = self
        toggle.action = #selector(toggleEnabled(_:))

        let stack = NSStackView(views: [edit, reveal, more, toggle])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = SettingsLayout.pluginHeaderActionGap
        stack.setCustomSpacing(SettingsLayout.pluginHeaderTabsGap, after: more)
        updateEditButton()
        return stack
    }

    private func iconButton(_ symbol: String, tooltip: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.isBordered = false
        button.bezelStyle = .inline
        button.symbolConfiguration = SettingsTypography.pluginHeaderActionSymbol
        button.contentTintColor = SettingsTheme.sidebarText
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: SettingsLayout.pluginHeaderActionSize).isActive = true
        button.heightAnchor.constraint(equalToConstant: SettingsLayout.pluginHeaderActionSize).isActive = true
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
        markdownPreview = nil
        content.spacing = 0
        addStretched(summary())
        content.setCustomSpacing(SettingsLayout.pluginSummaryToTabs, after: content.arrangedSubviews.last!)
        addStretched(tabBar())
        content.setCustomSpacing(SettingsLayout.pluginTabsToContent, after: content.arrangedSubviews.last!)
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

    override var hasUnsavedChanges: Bool { isDirty }

    #if DEBUG
    func startShortcutSmokeEditing() { toggleEditing() }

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
    private func summary() -> NSView {
        let metadata = plugin.metadata
        let meta = SettingsLabel([metadata.version.map { "v\($0)" }, plugin.id, metadata.author].compactMap { $0 }.joined(separator: " · "))
        meta.font = SettingsTypography.caption
        meta.textColor = SettingsTheme.descriptionText

        let description = SettingsLabel(metadata.pluginDescription ?? "未填写插件描述")
        description.font = SettingsTypography.description
        description.textColor = SettingsTheme.descriptionText
        description.usesSingleLineMode = false
        description.maximumNumberOfLines = SettingsLayout.rowDescriptionLines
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
        stack.spacing = SettingsLayout.pluginSummaryGap
        stack.setCustomSpacing(SettingsLayout.pluginSummaryBadgeTop, after: description)
        // 三段都不允许被压缩：垂直空间不足时让外层滚动，而不是把摘要文字压成 0 高度
        for view in [meta, description] as [NSView] {
            view.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        stack.setHuggingPriority(.required, for: .vertical)
        chipRow.translatesAutoresizingMaskIntoConstraints = false
        chipRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        description.translatesAutoresizingMaskIntoConstraints = false
        // 描述与摘要同宽，保证换行宽度确定；否则首次布局时按较窄宽度折行，高度会被算错
        let fullWidth = description.widthAnchor.constraint(equalTo: stack.widthAnchor)
        fullWidth.priority = .defaultHigh
        fullWidth.isActive = true
        description.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsLayout.pluginDescriptionMaxWidth).isActive = true
        return stack
    }

    private func chip(_ text: String) -> NSView {
        let label = SettingsLabel(text)
        label.font = SettingsTypography.metadata
        label.textColor = SettingsTheme.sidebarText
        label.translatesAutoresizingMaskIntoConstraints = false
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = SettingsTheme.cardBackground.cgColor
        box.layer?.cornerRadius = SettingsLayout.badgeRadius
        box.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: SettingsLayout.badgeHeight),
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: SettingsLayout.badgeInset),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -SettingsLayout.badgeInset),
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
            bar.heightAnchor.constraint(equalToConstant: SettingsLayout.editorToolbarHeight),
            selector.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            selector.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
        ]
        if isEditing, tab != .overview {
            let status = SettingsLabel("")
            status.font = SettingsTypography.metadata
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
            let format = tab == .script ? button("格式化…", action: #selector(formatScript)) : nil
            if let format {
                format.translatesAutoresizingMaskIntoConstraints = false
                bar.addSubview(format)
                constraints += [format.trailingAnchor.constraint(equalTo: revert.leadingAnchor, constant: -SettingsLayout.editorActionGap),
                                format.centerYAnchor.constraint(equalTo: bar.centerYAnchor)]
            }
            constraints += [
                save.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
                save.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
                revert.trailingAnchor.constraint(equalTo: save.leadingAnchor, constant: -SettingsLayout.editorActionGap),
                revert.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
                status.trailingAnchor.constraint(equalTo: (format ?? revert).leadingAnchor, constant: -SettingsLayout.editorStatusGap),
                status.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
                status.leadingAnchor.constraint(greaterThanOrEqualTo: selector.trailingAnchor, constant: SettingsLayout.editorStatusGap)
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
        let metadata = PluginMetadataStore.metadata(forEntry: plugin.entryURL)
        let hasButton = ToolbarButtonManager.shared.button(for: plugin.id) != nil
        if metadata.entries.contains(.toolbar) || hasButton {
            let blocked = metadata.schemaRejection(pluginID: plugin.id)
                ?? (!metadata.enabled ? "插件已停用" : nil)
                ?? (!metadata.entries.contains(.toolbar) ? "插件未声明工具栏入口" : nil)
            var controls: [(String, String, Selector)] = []
            if blocked == nil {
                controls.append((hasButton ? "arrow.clockwise" : "plus.square", hasButton ? "重新生成工具栏按钮" : "生成工具栏按钮", #selector(generateToolbar)))
            }
            if hasButton {
                controls += [("folder", "在 Finder 中显示工具栏按钮", #selector(revealToolbar)),
                             ("trash", "移除工具栏按钮…", #selector(removeToolbar))]
            }
            addSection("Finder 工具栏")
            let toolbarControls = controls.isEmpty ? nil : symbolButtons(controls)
            addCard(title: blocked ?? (hasButton ? "按钮已生成" : "尚未生成按钮"),
                    subtitle: "⌘ 拖入或拖出工具栏，⌥ 点击显示完整菜单。",
                    control: toolbarControls)
        }
    }

    /// 一行「键 值」。所有行左对齐到同一列、同一基线；行高由内容决定，不会被父视图拉伸。
    /// 数组值显示为 `#a #b` 文本，过长时换行。
    private func addMetadataRow(key: String, value: String) {
        let displayValue: String
        if let items = PluginMetadataStore.arrayItems(value), !items.isEmpty {
            let isTags = key == "tags"
            displayValue = items.map { isTags ? "#\($0)" : $0 }.joined(separator: isTags ? "  " : ", ")
        } else {
            displayValue = value.isEmpty ? "—" : value
        }
        let url = URL(string: value).flatMap { url in
            ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host != nil ? url : nil
        }
        let valueView = SettingsLabel(displayValue)
        valueView.font = SettingsTypography.caption
        valueView.textColor = url == nil ? SettingsTheme.primaryText : .linkColor
        valueView.usesSingleLineMode = false
        valueView.maximumNumberOfLines = 0
        valueView.lineBreakMode = url == nil ? .byWordWrapping : .byCharWrapping
        valueView.cell?.wraps = true
        valueView.cell?.isScrollable = false
        valueView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        valueView.setContentCompressionResistancePriority(.required, for: .vertical)

        let keyLabel = SettingsLabel(key)
        keyLabel.font = SettingsTypography.detailKey
        keyLabel.textColor = SettingsTheme.descriptionText
        keyLabel.translatesAutoresizingMaskIntoConstraints = false
        valueView.translatesAutoresizingMaskIntoConstraints = false

        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(keyLabel)
        row.addSubview(valueView)
        NSLayoutConstraint.activate([
            keyLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: SettingsLayout.listRowInset),
            keyLabel.widthAnchor.constraint(equalToConstant: SettingsLayout.detailKeyWidth),
            keyLabel.firstBaselineAnchor.constraint(equalTo: valueView.firstBaselineAnchor),
            valueView.leadingAnchor.constraint(equalTo: keyLabel.trailingAnchor, constant: SettingsLayout.detailKeyGap),
            valueView.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -SettingsLayout.listRowInset),
            valueView.topAnchor.constraint(equalTo: row.topAnchor, constant: SettingsLayout.detailValueVerticalInset),
            valueView.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -SettingsLayout.detailValueVerticalInset),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: SettingsLayout.detailRowMinimumHeight)
        ])
        if let url {
            let link = NSButton(title: "", target: self, action: #selector(openLink(_:)))
            link.isTransparent = true
            link.identifier = NSUserInterfaceItemIdentifier(url.absoluteString)
            link.toolTip = value
            link.setAccessibilityLabel(value)
            valueView.setAccessibilityElement(false)
            link.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(link)
            NSLayoutConstraint.activate([
                link.leadingAnchor.constraint(equalTo: valueView.leadingAnchor),
                link.trailingAnchor.constraint(equalTo: valueView.trailingAnchor),
                link.topAnchor.constraint(equalTo: valueView.topAnchor),
                link.bottomAnchor.constraint(equalTo: valueView.bottomAnchor)
            ])
        }
        // 行高完全由内容决定；拉伸优先级拉满，父视图有多余空间时不会分给某一行
        row.setContentHuggingPriority(.required, for: .vertical)
        valueView.setContentHuggingPriority(.required, for: .vertical)
        addRow(row)
    }

    // MARK: - 文件标签页

    private func addDocument(fileName: String, isScript: Bool) {
        let url = folder.appendingPathComponent(fileName)
        let exists = FileManager.default.fileExists(atPath: url.path)
        let text: String
        if exists {
            do { text = try String(contentsOf: url, encoding: .utf8) }
            catch {
                addCard(title: "无法读取 \(fileName)", subtitle: error.localizedDescription)
                return
            }
        } else {
            guard isEditing else {
                addCard(title: "暂无 \(fileName)", subtitle: "点击右上角的编辑按钮可创建该文件。")
                return
            }
            text = ""
        }
        if !isEditing {
            let attributed = isScript
                ? ShellHighlighter.highlight(text, font: SettingsTypography.code,
                                             baseColor: SettingsTheme.primaryText)
                : MarkdownRenderer.render(text)
            addStretched(textPanel(attributed: attributed, editable: false))
            return
        }

        savedText = text
        savedModificationDate = modificationDate(for: url)
        addStretched(textPanel(attributed: monospaced(savedText), editable: true))
        if isScript {
            highlightScriptEditor()
        } else {
            addSection("实时预览")
            let panel = textPanel(attributed: MarkdownRenderer.render(text), editable: false)
            markdownPreview = panel.subviews.first as? AutoHeightTextView
            addStretched(panel)
        }
        updateEditorState()
    }

    private func textPanel(attributed: NSAttributedString, editable: Bool) -> NSView {
        let panel = NSView()
        panel.wantsLayer = true
        panel.layer?.backgroundColor = SettingsTheme.cardBackground.cgColor
        panel.layer?.cornerRadius = SettingsLayout.cardRadius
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
        text.textContainerInset = SettingsLayout.editorTextInset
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
            panel.heightAnchor.constraint(greaterThanOrEqualToConstant: SettingsLayout.editorMinimumHeight)
        ])
        return panel
    }

    private var monospacedAttributes: [NSAttributedString.Key: Any] {
        [.font: SettingsTypography.code,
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
        case .alertSecondButtonReturn:
            editor?.string = savedText
            if tab == .script { highlightScriptEditor() }
            updateEditorState()
            return true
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
        if tab == .script { highlightScriptEditor() }
        if let editor, !editor.hasMarkedText(), let markdownPreview {
            markdownPreview.textStorage?.setAttributedString(MarkdownRenderer.render(editor.string))
            markdownPreview.invalidateIntrinsicContentSize()
            view.needsLayout = true
        }
        updateEditorState()
    }

    private func highlightScriptEditor() {
        guard let editor, !editor.hasMarkedText(), let storage = editor.textStorage else { return }
        let highlighted = ShellHighlighter.highlight(editor.string,
            font: SettingsTypography.code, baseColor: SettingsTheme.primaryText)
        let range = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        highlighted.enumerateAttributes(in: range) { attributes, range, _ in
            storage.setAttributes(attributes, range: range)
        }
        storage.endEditing()
    }

    // MARK: - 动作

    @objc private func formatScript() {
        guard let editor, let window = view.window else { return }
        let candidates = ["/opt/homebrew/bin/shfmt", "/usr/local/bin/shfmt", "/opt/local/bin/shfmt"]
        guard let tool = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            showFormatError("请先安装 shfmt（例如 brew install shfmt）。", in: window)
            return
        }
        let original = editor.string
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak editor] in
            let result = Result { try Self.formattedShell(original, using: tool) }
            DispatchQueue.main.async {
                guard let self, let editor, self.editor === editor, editor.string == original,
                      let window = self.view.window else { return }
                switch result {
                case .success(let formatted):
                    guard formatted != original else { return }
                    let range = NSRange(original.startIndex..., in: original)
                    if editor.shouldChangeText(in: range, replacementString: formatted) {
                        editor.replaceCharacters(in: range, with: formatted)
                        editor.didChangeText()
                    }
                case .failure(let error): self.showFormatError(error.localizedDescription, in: window)
                }
            }
        }
    }

    private func showFormatError(_ detail: String, in window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = "无法格式化主脚本"
        alert.informativeText = detail
        alert.beginSheetModal(for: window)
    }

    private static func formattedShell(_ source: String, using tool: String) throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("main.sh")
        let errorFile = directory.appendingPathComponent("stderr")
        try source.write(to: file, atomically: true, encoding: .utf8)
        try Data().write(to: errorFile)
        let errors = try FileHandle(forWritingTo: errorFile)
        defer { try? errors.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["-ln", "bash", "-w", file.path]
        process.standardError = errors
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let detail = (try? String(contentsOf: errorFile, encoding: .utf8)) ?? ""
            throw NSError(domain: "FinderWand.ScriptFormatter", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: detail.isEmpty ? "shfmt 无法解析该脚本。" : detail])
        }
        var formatted = try String(contentsOf: file, encoding: .utf8)
        let metadata = #"(?m)^[ \t]*#[ \t]*---[ \t]*\r?$[\s\S]*?^[ \t]*#[ \t]*---[ \t]*\r?$"#
        if let originalMetadata = source.range(of: metadata, options: .regularExpression) {
            guard let formattedMetadata = formatted.range(of: metadata, options: .regularExpression) else {
                throw NSError(domain: "FinderWand.ScriptFormatter", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "格式化结果缺少插件元信息块。"])
            }
            formatted.replaceSubrange(formattedMetadata, with: source[originalMetadata])
        }
        return formatted
    }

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
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + SettingsLayout.editorMenuGap), in: sender)
    }

    @objc private func openLink(_ sender: NSButton) {
        guard let address = sender.identifier?.rawValue, let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func toggleEnabled(_ sender: NSSwitch) {
        let succeeded = PluginMetadataStore.setEnabled(sender.state == .on, forEntry: plugin.entryURL)
        if succeeded {
            sender.toolTip = sender.state == .on ? "已启用，点击停用" : "已停用，点击启用"
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: nil)
        } else {
            sender.state = sender.state == .on ? .off : .on
            NSSound.beep()
        }
    }

    @objc private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
    @objc private func exportZip() { actions.exportPlugin(folder) }
    @objc private func generateToolbar() {
        guard let current = PluginService.shared.installedPlugins().first(where: { $0.entryURL == plugin.entryURL }) else { return }
        actions.generateToolbarButton(current)
    }
    @objc private func revealToolbar() {
        guard let button = ToolbarButtonManager.shared.button(for: plugin.id) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([button.url])
    }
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
