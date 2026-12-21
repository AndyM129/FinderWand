import AppKit

/// 设置页「通用」模块：分组标签与圆角卡片承载当前可保存的偏好。
final class GeneralSettingsViewController: NSViewController {
    private let terminalPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let loginSwitch = NSSwitch()

    override func loadView() {
        view = NSView()
        let title = NSTextField(labelWithString: "通用")
        title.font = .systemFont(ofSize: 28, weight: .bold)
        title.textColor = SettingsTheme.primaryText
        let lifecycleCard = settingCard(title: "开机自动运行", subtitle: "登录 Mac 后自动启动 FinderWand，保持 Finder 右键菜单可用。", control: configureLoginSwitch())
        let terminalCard = settingCard(title: "默认终端", subtitle: "插件未指定终端时，FinderWand 会在这里选择的终端中运行命令。", control: configureTerminalPopup())
        let pluginsDirectory = AppInfo.pluginDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let openDirectory = NSButton(title: "在 Finder 中显示", target: self, action: #selector(openPluginDirectory))
        openDirectory.bezelStyle = .rounded
        openDirectory.controlSize = .large
        let pluginsCard = settingCard(title: "插件目录", subtitle: pluginsDirectory, control: openDirectory)
        let content = NSStackView(views: [title, sectionLabel("应用生命周期"), lifecycleCard, sectionLabel("终端"), terminalCard, sectionLabel("插件"), pluginsCard])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: 58),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 44),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -44),
            lifecycleCard.widthAnchor.constraint(equalTo: content.widthAnchor),
            terminalCard.widthAnchor.constraint(equalTo: content.widthAnchor),
            pluginsCard.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])
    }

    private func sectionLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = SettingsTheme.secondaryText
        return label
    }

    private func settingCard(title: String, subtitle: String, control: NSView) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = SettingsTheme.cardBackground.cgColor
        card.layer?.cornerRadius = 16
        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(equalToConstant: 84).isActive = true
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = SettingsTheme.primaryText
        let subtitleLabel = NSTextField(wrappingLabelWithString: subtitle)
        subtitleLabel.font = .systemFont(ofSize: 12)
        subtitleLabel.textColor = SettingsTheme.secondaryText
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        let copy = NSStackView(views: [titleLabel, subtitleLabel])
        copy.orientation = .vertical
        copy.alignment = .leading
        copy.spacing = 3
        copy.translatesAutoresizingMaskIntoConstraints = false
        control.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(copy)
        card.addSubview(control)
        NSLayoutConstraint.activate([
            copy.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 22),
            copy.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            copy.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -24),
            control.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22),
            control.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            subtitleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 430)
        ])
        return card
    }

    private func configureLoginSwitch() -> NSSwitch {
        loginSwitch.state = LoginItemManager.shared.isEnabled ? .on : .off
        loginSwitch.controlSize = .regular
        loginSwitch.target = self
        loginSwitch.action = #selector(changeLoginItem(_:))
        return loginSwitch
    }

    private func configureTerminalPopup() -> NSPopUpButton {
        let preferredID = TerminalDriverRegistry.preferred.id
        for driver in TerminalDriverRegistry.all {
            terminalPopup.addItem(withTitle: driver.displayName + (driver.isInstalled ? "" : "（未安装）"))
            guard let item = terminalPopup.lastItem else { continue }
            item.representedObject = driver.id
            item.isEnabled = driver.isInstalled
            if driver.id == preferredID, driver.isInstalled { terminalPopup.select(item) }
        }
        if terminalPopup.selectedItem == nil { terminalPopup.selectItem(at: 0) }
        terminalPopup.controlSize = .regular
        terminalPopup.bezelStyle = .rounded
        terminalPopup.target = self
        terminalPopup.action = #selector(selectTerminal(_:))
        terminalPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 132).isActive = true
        return terminalPopup
    }

    @objc private func changeLoginItem(_ sender: NSSwitch) {
        sender.state == .on ? LoginItemManager.shared.enable() : LoginItemManager.shared.disable()
        sender.state = LoginItemManager.shared.isEnabled ? .on : .off
    }

    @objc private func selectTerminal(_ sender: NSPopUpButton) {
        guard let id = sender.selectedItem?.representedObject as? String else { return }
        TerminalDriverRegistry.setPreferred(id: id)
    }

    @objc private func openPluginDirectory() {
        let directory = AppInfo.pluginDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }
}
