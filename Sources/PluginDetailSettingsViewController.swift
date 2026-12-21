import AppKit

/// 插件详情子页：页头承载身份与操作，正文为摘要与「概览 / 说明 / 主脚本 / 更新日志」标签页。
/// 默认只读；进入编辑模式后，文件标签页可编辑并保存。整页只有一条滚动条。
final class PluginDetailSettingsViewController: SettingsPageViewController, NSTextViewDelegate {
    private enum Tab: Int, CaseIterable {
        case overview, readme, script, changelog

        var title: String {
            switch self {
            case .overview: return "概览"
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
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    private func updateEditButton() {
        editButton?.contentTintColor = isEditing ? .controlAccentColor : SettingsTheme.sidebarText
        editButton?.toolTip = isEditing ? "结束编辑" : "编辑插件文件"
    }

    // MARK: - 正文

    override func buildContent() {
        editor = nil
        editorStatus = nil
        saveButton = nil
        revertButton = nil
        content.spacing = 0
        content.addArrangedSubview(summary())
        content.setCustomSpacing(22, after: content.arrangedSubviews.last!)
        content.addArrangedSubview(tabBar())
        content.setCustomSpacing(18, after: content.arrangedSubviews.last!)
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

        var chips: [String] = metadata.entries.map { $0 == .contextMenu ? "右键菜单" : "工具栏" }.sorted()
        chips.append(metadata.schemaRejection(pluginID: plugin.id) == nil ? "schema 2 兼容" : "需升级到 schema 2")
        chips += metadata.tags
        let chipRow = NSStackView(views: chips.map(chip))
        chipRow.orientation = .horizontal
        chipRow.spacing = 6

        let stack = NSStackView(views: [meta, description, chipRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(12, after: description)
        description.translatesAutoresizingMaskIntoConstraints = false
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
        stretch(bar)
        return bar
    }

    // MARK: - 概览

    private func addOverview() {
        addSection("插件信息")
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

    private func addMetadataRow(key: String, value: String) {
        let valueView: NSView
        if let items = PluginMetadataStore.arrayItems(value), !items.isEmpty {
            let row = NSStackView(views: items.map(chip))
            row.orientation = .horizontal
            row.spacing = 6
            valueView = row
        } else if let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            let link = NSButton(title: value, target: self, action: #selector(openLink(_:)))
            link.isBordered = false
            link.bezelStyle = .inline
            link.contentTintColor = .linkColor
            link.font = .systemFont(ofSize: 13)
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
            row.heightAnchor.constraint(equalToConstant: 40),
            keyLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 22),
            keyLabel.widthAnchor.constraint(equalToConstant: 120),
            keyLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            valueView.leadingAnchor.constraint(equalTo: keyLabel.trailingAnchor, constant: 12),
            valueView.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -22),
            valueView.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])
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
            let attributed = isScript ? monospaced(text) : MarkdownRenderer.render(text)
            content.addArrangedSubview(textPanel(attributed: attributed, editable: false))
            return
        }

        savedText = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        savedModificationDate = modificationDate(for: url)
        let panel = textPanel(attributed: monospaced(savedText), editable: true)
        content.addArrangedSubview(panel)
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
        stretch(panel)
        return panel
    }

    private var monospacedAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
         .foregroundColor: SettingsTheme.primaryText]
    }

    private func monospaced(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: monospacedAttributes)
    }

    private func stretch(_ view: NSView) {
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

/// 只读 Markdown 排版：标题、列表、引用、代码块与行内样式。
enum MarkdownRenderer {
    static func render(_ markdown: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var inCodeBlock = false
        for line in markdown.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inCodeBlock.toggle()
                continue
            }
            if inCodeBlock {
                result.append(NSAttributedString(string: line + "\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: SettingsTheme.sidebarText,
                    .backgroundColor: SettingsTheme.mainBackground
                ]))
                continue
            }
            result.append(renderLine(line))
        }
        return result
    }

    private static func renderLine(_ line: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = 6
        var text = line
        var font = NSFont.systemFont(ofSize: 13)
        var color = SettingsTheme.sidebarText

        if let level = headingLevel(line) {
            text = String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)
            font = .systemFont(ofSize: [0, 20, 17, 15, 14, 13, 13][min(level, 6)], weight: .semibold)
            color = SettingsTheme.primaryText
            paragraph.paragraphSpacingBefore = 8
        } else if line.hasPrefix("> ") {
            text = String(line.dropFirst(2))
            color = SettingsTheme.secondaryText
            paragraph.headIndent = 14
            paragraph.firstLineHeadIndent = 14
        } else if let range = line.range(of: #"^\s*([-*+]|\d+\.)\s+"#, options: .regularExpression) {
            let marker = line[range].trimmingCharacters(in: .whitespaces)
            let bullet = marker.first?.isNumber == true ? marker : "•"
            text = "\(bullet)\t" + line[range.upperBound...]
            paragraph.headIndent = 18
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 18)]
        }

        let attributed = NSMutableAttributedString(string: text + "\n", attributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraph
        ])
        applyInlineCode(to: attributed)
        applyBold(to: attributed, baseFont: font)
        return attributed
    }

    private static func headingLevel(_ line: String) -> Int? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1 ... 6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return hashes
    }

    private static func applyInlineCode(to text: NSMutableAttributedString) {
        replaceMatches(in: text, pattern: "`([^`]+)`") { _ in
            [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
             .foregroundColor: SettingsTheme.primaryText,
             .backgroundColor: SettingsTheme.mainBackground]
        }
    }

    private static func applyBold(to text: NSMutableAttributedString, baseFont: NSFont) {
        replaceMatches(in: text, pattern: #"\*\*([^*]+)\*\*"#) { _ in
            [.font: NSFont.systemFont(ofSize: baseFont.pointSize, weight: .semibold)]
        }
    }

    /// 把整段匹配替换为第 1 个捕获组，并叠加样式；倒序处理避免区间偏移。
    private static func replaceMatches(in text: NSMutableAttributedString, pattern: String,
                                       attributes: (String) -> [NSAttributedString.Key: Any]) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let matches = regex.matches(in: text.string, range: NSRange(location: 0, length: text.length))
        for match in matches.reversed() {
            let inner = (text.string as NSString).substring(with: match.range(at: 1))
            let existing = text.attributes(at: match.range.location, effectiveRange: nil)
            let replacement = NSAttributedString(string: inner, attributes: existing.merging(attributes(inner)) { $1 })
            text.replaceCharacters(in: match.range, with: replacement)
        }
    }
}
