import AppKit

/// 插件详情子页：概览、操作、元信息与文件编辑独立排版，不复用普通设置行。
final class PluginDetailSettingsViewController: SettingsPageViewController, NSTextViewDelegate {
    private let plugin: PluginService.InstalledPlugin
    private let actions: SettingsActions
    private let files: [PluginDocument]
    private var selectedDocument: PluginDocument
    private var savedText = ""
    private var savedModificationDate: Date?
    private var editor: NSTextView?
    private var editorStatus: SettingsLabel?
    private var saveButton: NSButton?
    private var revertButton: NSButton?

    init(plugin: PluginService.InstalledPlugin, actions: SettingsActions) {
        self.plugin = plugin
        self.actions = actions
        let folder = plugin.entryURL.deletingLastPathComponent()
        files = [
            PluginDocument(title: "说明", fileName: "README.md", url: folder.appendingPathComponent("README.md"), isScript: false),
            PluginDocument(title: "主脚本", fileName: "main.sh", url: plugin.entryURL, isScript: true),
            PluginDocument(title: "更新日志", fileName: "CHANGELOG.md", url: folder.appendingPathComponent("CHANGELOG.md"), isScript: false)
        ]
        selectedDocument = files[0]
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func buildContent() {
        content.spacing = 18
        content.addArrangedSubview(overview())
        content.addArrangedSubview(actionsBar())
        content.addArrangedSubview(metadataGrid())
        if plugin.metadata.entries.contains(.toolbar) {
            content.addArrangedSubview(toolbarPanel())
        }
        content.addArrangedSubview(documentPanel())
    }

    override func canLeavePage() -> Bool {
        discardOrSaveIfNeeded()
    }

    private func overview() -> NSView {
        let panel = panelView()
        let icon = NSImageView(image: NSImage(systemSymbolName: "puzzlepiece.extension", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 32, weight: .medium)
        icon.contentTintColor = SettingsTheme.secondaryText
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        PluginIconLoader.resolveImage(raw: plugin.metadata.iconUrl, pluginFolder: plugin.entryURL.deletingLastPathComponent()) { image in
            if let image { icon.image = PluginIconLoader.rounded(image, side: 64) }
        }

        let title = SettingsLabel(plugin.metadata.title ?? plugin.id)
        title.font = .systemFont(ofSize: 22, weight: .bold)
        title.textColor = SettingsTheme.primaryText
        let meta = SettingsLabel([plugin.metadata.version.map { "v\($0)" }, plugin.metadata.author, plugin.id].compactMap { $0 }.joined(separator: " · "))
        meta.font = .systemFont(ofSize: 12, weight: .medium)
        meta.textColor = SettingsTheme.secondaryText
        let description = SettingsLabel(plugin.metadata.pluginDescription ?? "未填写简介")
        description.font = .systemFont(ofSize: 13)
        description.textColor = SettingsTheme.sidebarText
        description.usesSingleLineMode = false
        description.maximumNumberOfLines = 3
        description.cell?.wraps = true
        description.cell?.truncatesLastVisibleLine = true

        let copy = NSStackView(views: [title, meta, description])
        copy.orientation = .vertical
        copy.alignment = .leading
        copy.spacing = 6
        copy.translatesAutoresizingMaskIntoConstraints = false

        let toggle = NSSwitch()
        toggle.state = plugin.metadata.enabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggleEnabled(_:))
        toggle.translatesAutoresizingMaskIntoConstraints = false
        let status = SettingsLabel(plugin.metadata.enabled ? "已启用" : "已停用")
        status.font = .systemFont(ofSize: 12, weight: .semibold)
        status.textColor = SettingsTheme.secondaryText
        let switchStack = NSStackView(views: [status, toggle])
        switchStack.orientation = .vertical
        switchStack.alignment = .trailing
        switchStack.spacing = 8
        switchStack.translatesAutoresizingMaskIntoConstraints = false

        panel.addSubview(icon)
        panel.addSubview(copy)
        panel.addSubview(switchStack)
        NSLayoutConstraint.activate([
            panel.heightAnchor.constraint(greaterThanOrEqualToConstant: 132),
            icon.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 24),
            icon.topAnchor.constraint(equalTo: panel.topAnchor, constant: 28),
            icon.widthAnchor.constraint(equalToConstant: 64),
            icon.heightAnchor.constraint(equalToConstant: 64),
            copy.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 18),
            copy.topAnchor.constraint(equalTo: panel.topAnchor, constant: 24),
            copy.bottomAnchor.constraint(lessThanOrEqualTo: panel.bottomAnchor, constant: -24),
            copy.trailingAnchor.constraint(lessThanOrEqualTo: switchStack.leadingAnchor, constant: -28),
            description.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            switchStack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -24),
            switchStack.topAnchor.constraint(equalTo: panel.topAnchor, constant: 26)
        ])
        return panel
    }

    private func actionsBar() -> NSView {
        let stack = NSStackView(views: [
            button("在 Finder 中显示", action: #selector(reveal)),
            button("导出 ZIP", action: #selector(exportZip)),
            button("卸载…", action: #selector(uninstall))
        ])
        stack.orientation = .horizontal
        stack.spacing = 10
        return stack
    }

    private func metadataGrid() -> NSView {
        let metadata = plugin.metadata
        let items = [
            ("契约", metadata.schemaRejection(pluginID: plugin.id) == nil ? "schema 2 · 兼容" : "需升级到 schema 2"),
            ("入口", metadata.entries.map { $0 == .contextMenu ? "右键菜单" : "工具栏" }.sorted().joined(separator: "、")),
            ("最低版本", metadata.minAppVersion ?? "未声明"),
            ("超时", metadata.timeout.map { String(format: "%.1f 秒", $0) } ?? "默认"),
            ("标签", metadata.tags.isEmpty ? "无" : metadata.tags.joined(separator: ", ")),
            ("作者主页", metadata.authorUrl ?? "未填写")
        ]
        let grid = NSGridView(views: stride(from: 0, to: items.count, by: 2).map { index in
            let pair = items[index ..< min(index + 2, items.count)].map(infoTile)
            return pair.count == 2 ? pair : pair + [NSView()]
        })
        grid.rowSpacing = 12
        grid.columnSpacing = 12
        grid.translatesAutoresizingMaskIntoConstraints = false
        for column in 0 ..< grid.numberOfColumns {
            grid.column(at: column).xPlacement = .fill
        }
        return grid
    }

    private func infoTile(_ item: (String, String)) -> NSView {
        let tile = panelView(cornerRadius: 12)
        let label = SettingsLabel(item.0)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = SettingsTheme.secondaryText
        let value = SettingsLabel(item.1)
        value.font = .systemFont(ofSize: 13, weight: .medium)
        value.textColor = SettingsTheme.primaryText
        value.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [label, value])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(stack)
        NSLayoutConstraint.activate([
            tile.heightAnchor.constraint(equalToConstant: 66),
            stack.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: tile.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
        ])
        return tile
    }

    private func toolbarPanel() -> NSView {
        let hasButton = ToolbarButtonManager.shared.button(for: plugin.id) != nil
        let panel = panelView()
        let title = SettingsLabel("Finder 工具栏")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = SettingsTheme.primaryText
        let subtitle = SettingsLabel(hasButton ? "按钮已生成。按住 ⌘ 可拖入或拖出 Finder 工具栏。" : "尚未生成工具栏按钮。")
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.textColor = SettingsTheme.secondaryText
        let copy = NSStackView(views: [title, subtitle])
        copy.orientation = .vertical
        copy.alignment = .leading
        copy.spacing = 4
        copy.translatesAutoresizingMaskIntoConstraints = false
        let controls = buttons(hasButton
            ? [("重新生成", #selector(generateToolbar)), ("移除", #selector(removeToolbar))]
            : [("生成按钮", #selector(generateToolbar))])
        controls.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(copy)
        panel.addSubview(controls)
        NSLayoutConstraint.activate([
            panel.heightAnchor.constraint(equalToConstant: 82),
            copy.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 22),
            copy.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            copy.trailingAnchor.constraint(lessThanOrEqualTo: controls.leadingAnchor, constant: -24),
            controls.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -22),
            controls.centerYAnchor.constraint(equalTo: panel.centerYAnchor)
        ])
        return panel
    }

    private func documentPanel() -> NSView {
        let panel = panelView()
        let selector = NSSegmentedControl(labels: files.map(\.title), trackingMode: .selectOne, target: self, action: #selector(selectDocument(_:)))
        selector.selectedSegment = files.firstIndex(where: { $0.url == selectedDocument.url }) ?? 0
        selector.translatesAutoresizingMaskIntoConstraints = false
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

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = SettingsTheme.mainBackground
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let text = NSTextView()
        text.isRichText = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.allowsUndo = true
        text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        text.textColor = SettingsTheme.primaryText
        text.backgroundColor = SettingsTheme.mainBackground
        text.insertionPointColor = SettingsTheme.primaryText
        text.textContainerInset = NSSize(width: 14, height: 12)
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.delegate = self
        scroll.documentView = text
        editor = text

        panel.addSubview(selector)
        panel.addSubview(status)
        panel.addSubview(revert)
        panel.addSubview(save)
        panel.addSubview(scroll)
        NSLayoutConstraint.activate([
            panel.heightAnchor.constraint(equalToConstant: 360),
            selector.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 18),
            selector.topAnchor.constraint(equalTo: panel.topAnchor, constant: 16),
            save.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -18),
            save.centerYAnchor.constraint(equalTo: selector.centerYAnchor),
            revert.trailingAnchor.constraint(equalTo: save.leadingAnchor, constant: -8),
            revert.centerYAnchor.constraint(equalTo: selector.centerYAnchor),
            status.trailingAnchor.constraint(equalTo: revert.leadingAnchor, constant: -12),
            status.centerYAnchor.constraint(equalTo: selector.centerYAnchor),
            scroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: selector.bottomAnchor, constant: 14),
            scroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12)
        ])
        loadDocument(selectedDocument)
        return panel
    }

    private func panelView(cornerRadius: CGFloat = 16) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = SettingsTheme.cardBackground.cgColor
        view.layer?.cornerRadius = cornerRadius
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 0).isActive = true
        return view
    }

    private func loadDocument(_ document: PluginDocument) {
        selectedDocument = document
        savedText = (try? String(contentsOf: document.url, encoding: .utf8)) ?? ""
        savedModificationDate = modificationDate(for: document.url)
        editor?.string = savedText
        updateEditorState()
    }

    private func updateEditorState(message: String? = nil) {
        let exists = FileManager.default.fileExists(atPath: selectedDocument.url.path)
        let dirty = editor.map { $0.string != savedText } ?? false
        saveButton?.isEnabled = dirty || !exists
        revertButton?.isEnabled = dirty
        editorStatus?.stringValue = message ?? {
            if dirty { return "\(selectedDocument.fileName) · 未保存" }
            return exists ? selectedDocument.fileName : "\(selectedDocument.fileName) · 保存后创建"
        }()
    }

    private func discardOrSaveIfNeeded() -> Bool {
        guard let editor, editor.string != savedText else { return true }
        let alert = NSAlert()
        alert.messageText = "保存对 \(selectedDocument.fileName) 的修改？"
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
        guard let text = editor?.string else { return false }
        if hasExternalChange() {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "\(selectedDocument.fileName) 已在外部修改"
            alert.informativeText = "覆盖保存会丢弃外部修改。可以先还原并查看最新内容。"
            alert.addButton(withTitle: "覆盖保存")
            alert.addButton(withTitle: "还原为磁盘内容")
            alert.addButton(withTitle: "取消")
            switch alert.runModal() {
            case .alertFirstButtonReturn: break
            case .alertSecondButtonReturn:
                loadDocument(selectedDocument)
                return false
            default:
                return false
            }
        }
        do {
            if selectedDocument.isScript {
                let attributes = try FileManager.default.attributesOfItem(atPath: selectedDocument.url.path)
                try text.write(to: selectedDocument.url, atomically: true, encoding: .utf8)
                if let permissions = attributes[.posixPermissions] {
                    try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: selectedDocument.url.path)
                }
            } else {
                try text.write(to: selectedDocument.url, atomically: true, encoding: .utf8)
            }
            savedText = text
            savedModificationDate = modificationDate(for: selectedDocument.url)
            updateEditorState(message: "\(selectedDocument.fileName) · 已保存")
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: nil)
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    @objc private func selectDocument(_ sender: NSSegmentedControl) {
        let index = sender.selectedSegment
        guard files.indices.contains(index), discardOrSaveIfNeeded() else {
            sender.selectedSegment = files.firstIndex(where: { $0.url == selectedDocument.url }) ?? 0
            return
        }
        loadDocument(files[index])
    }

    @objc private func saveDocument() { save() }

    @objc private func revertDocument() {
        loadDocument(selectedDocument)
    }

    func textDidChange(_ notification: Notification) {
        updateEditorState()
    }

    private func modificationDate(for url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    }

    private func hasExternalChange() -> Bool {
        modificationDate(for: selectedDocument.url) != savedModificationDate
    }

    @objc private func toggleEnabled(_ sender: NSSwitch) {
        let succeeded = PluginMetadataStore.setEnabled(sender.state == .on, forEntry: plugin.entryURL)
        if succeeded {
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: nil)
        } else {
            sender.state = sender.state == .on ? .off : .on
            NSSound.beep()
        }
    }

    @objc private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([plugin.entryURL.deletingLastPathComponent()]) }
    @objc private func exportZip() { actions.exportPlugin(plugin.entryURL.deletingLastPathComponent()) }
    @objc private func generateToolbar() { actions.generateToolbarButton(plugin) }
    @objc private func removeToolbar() { actions.removeToolbarButton(plugin) }
    @objc private func uninstall() { actions.uninstallPlugin(plugin.entryURL.deletingLastPathComponent()) }
}

private struct PluginDocument {
    let title: String
    let fileName: String
    let url: URL
    let isScript: Bool
}
