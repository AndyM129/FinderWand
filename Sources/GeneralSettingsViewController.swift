import AppKit

/// 设置页「通用」模块：使用共享分区布局承载当前可保存的偏好。
final class GeneralSettingsViewController: SettingsPageViewController {
    private let terminalPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let loginSwitch = NSSwitch()

    override func buildContent() {
        addSection("应用生命周期")
        addCard(title: "开机自动运行", subtitle: "登录 Mac 后自动启动 FinderWand，保持 Finder 右键菜单可用。", control: configureLoginSwitch())
        addSection("终端")
        addCard(title: "默认终端", subtitle: "插件未指定终端时，FinderWand 会在这里选择的终端中运行命令。", control: configureTerminalPopup())
        let settings = AppSettings.shared
        addSection("插件")
        addDirectoryRow(title: "插件目录", description: "FinderWand 从此目录加载插件。更改后重启生效，已有插件留在原处。",
                        effective: AppInfo.pluginDirectory, pending: settings.pluginsDirectory,
                        open: #selector(openPluginDirectory), choose: #selector(choosePluginDirectory),
                        restore: #selector(restorePluginDirectory))
        addDirectoryRow(title: "工具栏 App 目录", description: "新生成的 Finder 工具栏 App 存放在这里。更改后重启生效，已有按钮留在原处。",
                        effective: ToolbarButtonManager.shared.directory, pending: settings.toolbarDirectory,
                        open: #selector(openToolbarDirectory), choose: #selector(chooseToolbarDirectory),
                        restore: #selector(restoreToolbarDirectory))
    }

    private func addDirectoryRow(title: String, description: String, effective: URL, pending: URL,
                                 open: Selector, choose: Selector, restore: Selector) {
        let heading = SettingsLabel(title)
        heading.font = SettingsTypography.rowTitle
        heading.textColor = SettingsTheme.primaryText

        let explanation = NSTextField(wrappingLabelWithString: description)
        explanation.font = SettingsTypography.description
        explanation.textColor = SettingsTheme.descriptionText
        explanation.maximumNumberOfLines = SettingsLayout.rowDescriptionLines
        explanation.cell?.truncatesLastVisibleLine = true
        explanation.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let current = (effective.path as NSString).abbreviatingWithTildeInPath
        let field = NSTextField(labelWithString: current)
        field.isSelectable = true
        field.lineBreakMode = .byTruncatingMiddle
        field.toolTip = effective.path
        field.setAccessibilityLabel("当前生效的\(title)")
        field.font = SettingsTypography.pathValue
        field.textColor = SettingsTheme.primaryText
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.translatesAutoresizingMaskIntoConstraints = false

        let reveal = symbolButton("folder", label: "在 Finder 中打开\(title)", action: open)
        let fieldBox = NSView()
        fieldBox.wantsLayer = true
        fieldBox.layer?.cornerRadius = SettingsLayout.pathFieldRadius
        fieldBox.layer?.backgroundColor = SettingsTheme.pathFieldBackground.cgColor
        fieldBox.addSubview(field)
        fieldBox.addSubview(reveal)
        NSLayoutConstraint.activate([
            fieldBox.heightAnchor.constraint(equalToConstant: SettingsLayout.pathFieldHeight),
            field.leadingAnchor.constraint(equalTo: fieldBox.leadingAnchor, constant: SettingsLayout.pathFieldTextInset),
            field.centerYAnchor.constraint(equalTo: fieldBox.centerYAnchor),
            field.trailingAnchor.constraint(equalTo: reveal.leadingAnchor, constant: -SettingsLayout.pathRevealInset),
            reveal.trailingAnchor.constraint(equalTo: fieldBox.trailingAnchor, constant: -SettingsLayout.pathRevealInset),
            reveal.centerYAnchor.constraint(equalTo: fieldBox.centerYAnchor)
        ])

        let controls = NSView()
        let change = symbolButton("pencil", label: "修改\(title)…", action: choose)
        let reset = symbolButton("arrow.counterclockwise", label: "恢复默认\(title)", action: restore)
        for button in [change, reset] {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        for control in [fieldBox, change, reset] {
            control.translatesAutoresizingMaskIntoConstraints = false
            controls.addSubview(control)
        }
        NSLayoutConstraint.activate([
            fieldBox.leadingAnchor.constraint(equalTo: controls.leadingAnchor),
            fieldBox.topAnchor.constraint(equalTo: controls.topAnchor),
            fieldBox.bottomAnchor.constraint(equalTo: controls.bottomAnchor),
            change.leadingAnchor.constraint(equalTo: fieldBox.trailingAnchor, constant: SettingsLayout.pathActionGap),
            change.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            reset.leadingAnchor.constraint(equalTo: change.trailingAnchor, constant: SettingsLayout.pathActionGap),
            reset.trailingAnchor.constraint(equalTo: controls.trailingAnchor),
            reset.centerYAnchor.constraint(equalTo: controls.centerYAnchor)
        ])

        let row = NSStackView(views: [heading, explanation, controls])
        row.orientation = .vertical
        row.alignment = .leading
        row.spacing = SettingsLayout.pathTextGap
        let inset = SettingsLayout.listRowInset
        let verticalInset = SettingsLayout.listRowVerticalInset
        row.edgeInsets = NSEdgeInsets(top: verticalInset, left: inset, bottom: verticalInset, right: inset)
        row.setCustomSpacing(SettingsLayout.pathFieldTopGap, after: explanation)
        addRow(row)
        let hasPendingChange = effective.path != pending.path
        row.heightAnchor.constraint(equalToConstant: SettingsLayout.pathRowHeight + (hasPendingChange ? SettingsLayout.pathPendingStatusHeight : 0)).isActive = true
        controls.widthAnchor.constraint(equalTo: row.widthAnchor, constant: -2 * inset).isActive = true
        explanation.widthAnchor.constraint(equalTo: controls.widthAnchor).isActive = true

        if hasPendingChange {
            let next = (pending.path as NSString).abbreviatingWithTildeInPath
            let status = SettingsLabel("重启后生效：\(next)")
            status.font = SettingsTypography.caption
            status.textColor = SettingsTheme.descriptionText
            status.lineBreakMode = .byTruncatingMiddle
            status.toolTip = pending.path
            status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            row.addArrangedSubview(status)
        }
    }

    private func configureLoginSwitch() -> NSSwitch {
        loginSwitch.state = LoginItemManager.shared.isEnabled ? .on : .off
        loginSwitch.controlSize = SettingsLayout.switchControlSize
        loginSwitch.target = self
        loginSwitch.action = #selector(changeLoginItem(_:))
        return loginSwitch
    }

    private func configureTerminalPopup() -> NSPopUpButton {
        terminalPopup.removeAllItems()
        terminalPopup.menu?.autoenablesItems = false
        let preferredID = TerminalDriverRegistry.resolve(.followSetting)?.id
        for driver in TerminalDriverRegistry.all {
            terminalPopup.addItem(withTitle: driver.displayName + (driver.isInstalled ? "" : "（未安装）"))
            guard let item = terminalPopup.lastItem else { continue }
            item.representedObject = driver.id
            item.isEnabled = driver.isInstalled
            if driver.id == preferredID, driver.isInstalled { terminalPopup.select(item) }
        }
        if terminalPopup.selectedItem == nil { terminalPopup.selectItem(at: 0) }
        terminalPopup.controlSize = SettingsLayout.buttonControlSize
        terminalPopup.bezelStyle = .rounded
        terminalPopup.target = self
        terminalPopup.action = #selector(selectTerminal(_:))
        terminalPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: SettingsLayout.terminalPickerMinimumWidth).isActive = true
        return terminalPopup
    }

    @objc private func changeLoginItem(_ sender: NSSwitch) {
        let wantsOn = sender.state == .on
        let failure = wantsOn ? LoginItemManager.shared.enable() : LoginItemManager.shared.disable()
        sender.state = LoginItemManager.shared.isEnabled ? .on : .off
        if let failure {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = wantsOn ? "无法开启开机自动运行" : "无法关闭开机自动运行"
            alert.informativeText = "\(failure)\n\n可在「系统设置 → 通用 → 登录项与扩展」中手动调整。"
            alert.addButton(withTitle: "打开登录项设置")
            alert.addButton(withTitle: "取消")
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    @objc private func selectTerminal(_ sender: NSPopUpButton) {
        guard let id = sender.selectedItem?.representedObject as? String,
              TerminalDriverRegistry.driver(id: id)?.isInstalled == true else { return }
        if !AppSettings.shared.setTerminalAppID(id) {
            _ = configureTerminalPopup()
            showFailure("无法保存默认终端", detail: "请检查设置文件是否可写。")
        }
    }

    @objc private func openPluginDirectory() {
        openDirectory(AppInfo.pluginDirectory)
    }

    @objc private func choosePluginDirectory() {
        guard let url = chooseDirectory(current: AppInfo.pluginDirectory, message: "选择插件目录。重启后生效，现有插件保留在原处。") else { return }
        saveDirectory("插件目录") { AppSettings.shared.setPluginsDirectory(url.path) }
    }

    @objc private func chooseToolbarDirectory() {
        guard let url = chooseDirectory(current: ToolbarButtonManager.shared.directory, message: "选择新工具栏 App 的生成目录。重启后生效，已有按钮保留在原处。") else { return }
        saveDirectory("工具栏 App 目录") { AppSettings.shared.setToolbarDirectory(url) }
    }

    private func chooseDirectory(current: URL, message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择"
        panel.message = message
        panel.directoryURL = current
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let manager = FileManager.default
        guard manager.isReadableFile(atPath: url.path), manager.isWritableFile(atPath: url.path) else {
            showFailure("无法使用此目录", detail: "请选择可读写的目录。")
            return nil
        }
        return url
    }

    @objc private func restorePluginDirectory() {
        saveDirectory("插件目录") { AppSettings.shared.setPluginsDirectory(AppSettings.defaultPluginsDirectoryValue) }
    }

    @objc private func restoreToolbarDirectory() {
        saveDirectory("工具栏 App 目录") { AppSettings.shared.setToolbarDirectory(nil) }
    }

    @objc private func openToolbarDirectory() {
        openDirectory(ToolbarButtonManager.shared.directory)
    }

    private func openDirectory(_ directory: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if !NSWorkspace.shared.open(directory) {
                showFailure("无法在 Finder 中打开目录", detail: directory.path)
            }
        } catch {
            showFailure("无法访问目录", detail: error.localizedDescription)
        }
    }

    private func saveDirectory(_ title: String, save: () -> Bool) {
        guard save() else {
            showFailure("无法保存\(title)", detail: "请检查设置文件是否可写。")
            return
        }
        rebuild()
    }

    private func showFailure(_ title: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }
}
