#if DEBUG
import AppKit

/// 在应用启动后验证主菜单派发、真实编辑器和退出代理。
enum SettingsShortcutSmokeTest {
    static func run(window: NSWindow, page: PluginDetailSettingsViewController) {
        guard let editor = window.firstResponder as? NSTextView else { fail("编辑器未获得焦点") }
        let initialText = editor.string
        let marker = "ShortcutSmoke123"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        let clipboard = NSPasteboard.general
        let previous: [NSPasteboardItem] = clipboard.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        } ?? []
        clipboard.clearContents()
        clipboard.setString(marker, forType: .string)
        let changeCount = clipboard.changeCount
        let pasted = send("v", window: window)
        if clipboard.changeCount == changeCount {
            clipboard.clearContents()
            if !previous.isEmpty { clipboard.writeObjects(previous) }
        }
        guard pasted, editor.string == marker + initialText, page.hasUnsavedChanges else {
            fail("⌘V 未将剪贴板内容写入编辑器 (handled=\(pasted), key=\(window.isKeyWindow), dirty=\(page.hasUnsavedChanges))")
        }

        answerDialog("取消")
        guard send("w", window: window), window.isVisible, page.hasUnsavedChanges else {
            fail("取消关闭后未保留窗口和未保存内容")
        }

        answerDialog("取消")
        guard send("q", window: window), page.hasUnsavedChanges else { fail("取消退出后未保留编辑") }

        answerDialog("退出")
        answerDialog("取消", messagePrefix: "保存对")
        guard send("q", window: window), page.hasUnsavedChanges else { fail("退出时取消保存提示未保留编辑") }

        answerDialog("不保存")
        guard send("w", window: window), !window.isVisible, !page.hasUnsavedChanges else {
            fail("放弃编辑后窗口未关闭")
        }
        window.makeKeyAndOrderFront(nil)
        answerDialog("退出", beforeClick: { print("FW_SETTINGS_SMOKE_PASS") })
        _ = send("q", window: window)
        fail("确认后应用未退出")
    }

    private static func send(_ character: String, window: NSWindow) -> Bool {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                           timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                           characters: character, charactersIgnoringModifiers: character,
                                           isARepeat: false, keyCode: 0) else { return false }
        return NSApp.mainMenu?.performKeyEquivalent(with: event) == true
    }

    private static func answerDialog(_ title: String, messagePrefix: String? = nil,
                                     beforeClick: @escaping () -> Void = {}) {
        let timer = Timer(timeInterval: 0.02, repeats: true) { timer in
            guard let dialog = NSApp.modalWindow, let content = dialog.contentView else { return }
            let views = descendants(of: content)
            if let messagePrefix, !views.contains(where: {
                ($0 as? NSTextField)?.stringValue.hasPrefix(messagePrefix) == true
            }) { return }
            guard let button = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == title }) else { return }
            timer.invalidate()
            beforeClick()
            button.performClick(nil)
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
    }

    private static func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { descendants(of: $0) }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("设置快捷键自检失败：\(message)\n".utf8))
        exit(1)
    }
}
#endif
