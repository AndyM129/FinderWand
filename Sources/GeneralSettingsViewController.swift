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
        let pluginsDirectory = AppInfo.pluginDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        addSection("插件")
        addCard(title: "插件目录", subtitle: pluginsDirectory, control: button("在 Finder 中显示", action: #selector(openPluginDirectory)))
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
