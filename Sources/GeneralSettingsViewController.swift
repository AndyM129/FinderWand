import AppKit

/// 设置页「通用」模块。当前承载默认终端这一完整、可保存的偏好项。
final class GeneralSettingsViewController: NSViewController {

    private let terminalPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let terminalStatusLabel = NSTextField(labelWithString: "")

    override func loadView() {
        view = NSView()

        let title = NSTextField(labelWithString: "通用")
        title.font = .systemFont(ofSize: 24, weight: .bold)

        let terminalSection = makeSectionTitle("默认终端")
        let terminalDescription = NSTextField(wrappingLabelWithString: "插件未指定终端时，FinderWand 会在这里选择的终端中运行命令。")
        terminalDescription.textColor = .secondaryLabelColor
        terminalDescription.font = .systemFont(ofSize: 13)
        terminalDescription.maximumNumberOfLines = 2

        configureTerminalPopup()
        terminalPopup.target = self
        terminalPopup.action = #selector(selectTerminal(_:))

        let terminalRow = NSStackView(views: [terminalPopup, terminalStatusLabel])
        terminalRow.orientation = .vertical
        terminalRow.alignment = .leading
        terminalRow.spacing = 7

        let divider = NSBox()
        divider.boxType = .separator

        let stack = NSStackView(views: [title, terminalSection, terminalDescription, terminalRow, divider])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 32),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -36),
            terminalPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
            divider.widthAnchor.constraint(equalToConstant: 420)
        ])
    }

    private func makeSectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func configureTerminalPopup() {
        terminalPopup.removeAllItems()

        let preferredID = TerminalDriverRegistry.preferred.id
        for driver in TerminalDriverRegistry.all {
            let suffix = driver.isInstalled ? "" : "（未安装）"
            terminalPopup.addItem(withTitle: driver.displayName + suffix)
            guard let item = terminalPopup.lastItem else { continue }
            item.representedObject = driver.id
            item.isEnabled = driver.isInstalled
            if driver.id == preferredID, driver.isInstalled {
                terminalPopup.select(item)
            }
        }

        if terminalPopup.selectedItem == nil {
            terminalPopup.selectItem(at: 0)
        }
        updateTerminalStatus()
    }

    private func updateTerminalStatus() {
        let driver = TerminalDriverRegistry.preferred
        terminalStatusLabel.stringValue = "当前使用：\(driver.displayName)。更改会立即用于后续终端动作。"
        terminalStatusLabel.font = .systemFont(ofSize: 12)
        terminalStatusLabel.textColor = .secondaryLabelColor
    }

    @objc private func selectTerminal(_ sender: NSPopUpButton) {
        guard let id = sender.selectedItem?.representedObject as? String else { return }
        TerminalDriverRegistry.setPreferred(id: id)
        updateTerminalStatus()
    }
}
