import AppKit
import ApplicationServices
import Foundation

/// Finder 原生重命名的受限宿主能力。插件只能返回一个目标路径，不能注入任意按键。
enum FinderRenameService {

    enum RenameError: LocalizedError {
        case invalidOutput
        case targetMissing(String)
        case accessibilityDenied
        case finderUnavailable
        case eventCreationFailed

        var errorDescription: String? {
            switch self {
            case .invalidOutput:
                return "finderRename 要求命令输出一个 NUL 结尾的绝对文件路径，且不能混入其他输出"
            case .targetMissing(let path):
                return "待重命名文件不存在：\(path)"
            case .accessibilityDenied:
                return "请在“系统设置 → 隐私与安全性 → 辅助功能”中允许 FinderWand，然后重新执行一次"
            case .finderUnavailable:
                return "Finder 当前不可用"
            case .eventCreationFailed:
                return "无法创建 Finder 重命名键盘事件"
            }
        }
    }

    /// 解码插件动作结果。NUL 作为终止符，路径自身即使含换行也不会产生歧义。
    static func targetURL(from output: String) throws -> URL {
        let parts = output.split(separator: "\0", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[1].isEmpty else {
            throw RenameError.invalidOutput
        }

        let path = String(parts[0])
        guard !path.isEmpty, (path as NSString).isAbsolutePath else {
            throw RenameError.invalidOutput
        }
        return URL(fileURLWithPath: path)
    }

    /// 先让 Finder 选中目标，再向 Finder 进程定向发送 Return。整个过程不移动鼠标。
    static func begin(output: String, completion: @escaping (Error?) -> Void) throws {
        let target = try targetURL(from: output)
        guard FileManager.default.fileExists(atPath: target.path) else {
            throw RenameError.targetMissing(target.path)
        }

        guard AXIsProcessTrusted() else {
            let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
            DispatchQueue.main.async {
                NSWorkspace.shared.activateFileViewerSelecting([target])
            }
            throw RenameError.accessibilityDenied
        }

        DispatchQueue.main.async {
            NSWorkspace.shared.activateFileViewerSelecting([target])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let finder = NSWorkspace.shared.runningApplications.first(where: {
                    $0.bundleIdentifier == "com.apple.finder"
                }) else {
                    completion(RenameError.finderUnavailable)
                    return
                }

                _ = finder.activate(options: [.activateAllWindows])
                let source = CGEventSource(stateID: .hidSystemState)
                guard
                    let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: true),
                    let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: false)
                else {
                    completion(RenameError.eventCreationFailed)
                    return
                }

                keyDown.postToPid(finder.processIdentifier)
                keyUp.postToPid(finder.processIdentifier)
                completion(nil)
            }
        }
    }
}
