import ApplicationServices
import AppKit

final class ToolbarOptionInterceptor {
    enum MissingPermission {
        case accessibility
        case inputMonitoring

        var title: String {
            switch self {
            case .accessibility: return "辅助功能"
            case .inputMonitoring: return "输入监控"
            }
        }

        var settingsURL: URL {
            switch self {
            case .accessibility: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
            case .inputMonitoring: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
            }
        }
    }

    static let shared = ToolbarOptionInterceptor()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var suppressMouseUp = false
    private init() {}

    func start() {
        _ = ensureReadyForOptionClick(notify: false)
    }

    /// 在每次 Option 点击链路中重新检查权限。启动时未授权时，用户可能随后在系统设置中开启权限。
    func ensureReadyForOptionClick(notify: Bool = true) -> Bool {
        guard tap == nil else { return true }
        guard AXIsProcessTrusted() else {
            log("option interceptor accessibility permission missing")
            if notify { showPermissionAlert(.accessibility) }
            return false
        }
        guard CGPreflightListenEventAccess() else {
            log("option interceptor input monitoring permission missing")
            if notify { showPermissionAlert(.inputMonitoring) }
            return false
        }
        let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(mask), callback: Self.callback, userInfo: pointer) else {
            log("option interceptor eventTap=create_failed")
            if notify { showPermissionAlert(.inputMonitoring) }
            return false
        }
        tap = eventTap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        CGEvent.tapEnable(tap: eventTap, enable: true)
        log("option interceptor started")
        return true
    }

    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let owner = Unmanaged<ToolbarOptionInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
        return owner.handle(type: type, event: event)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            log("option interceptor tap disabled type=\(type.rawValue)")
            return Unmanaged.passUnretained(event)
        }
        if type == .leftMouseUp, suppressMouseUp {
            suppressMouseUp = false
            log("option interceptor swallow mouseUp")
            return nil
        }
        guard type == .leftMouseDown, event.flags.contains(.maskAlternate), let pluginID = toolbarPluginID(at: event.location) else {
            return Unmanaged.passUnretained(event)
        }
        suppressMouseUp = true
        log("option interceptor swallow mouseDown plugin=\(pluginID)")
        DispatchQueue.main.async { ToolbarActionHandler.shared.handleInterceptedOptionClick(pluginID: pluginID) }
        return nil
    }

    private func toolbarPluginID(at point: CGPoint) -> String? {
        guard let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" && $0.isActive }) else { log("option interceptor no active Finder"); return nil }
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success, let hit else { log("option interceptor AX hit failed point=\(point.x),\(point.y)"); return nil }
        var current: AXUIElement? = hit
        var inToolbar = false
        var labels: [String] = []
        for _ in 0..<10 {
            guard let element = current else { break }
            if let role = attribute(kAXRoleAttribute as String, of: element) as? String, role == kAXToolbarRole { inToolbar = true }
            for key in [kAXDescriptionAttribute as String, kAXTitleAttribute as String, kAXIdentifierAttribute as String] { if let value = attribute(key, of: element) as? String, !value.isEmpty { labels.append(value) } }
            current = parent(of: element)
        }
        guard inToolbar else { log("option interceptor hit outside toolbar labels=\(labels)"); return nil }
        let match = ToolbarButtonManager.shared.buttons().first { labels.contains($0.url.lastPathComponent) }?.pluginID
        log("option interceptor toolbar hit labels=\(labels) match=\(match ?? "none")")
        return match
    }

    private func attribute(_ name: String, of element: AXUIElement) -> AnyObject? { var value: CFTypeRef?; guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }; return value }
    private func parent(of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private func log(_ message: String) { PluginService.shared.appendRunLog(FWRunLogRecord(event: FWRunLogEvent.build, summary: message, status: 0, level: FWRunLogLevel.info, phase: FWIPC.Phase.build)) }

    private func showPermissionAlert(_ permission: MissingPermission) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "FinderWand 无法处理 Option 工具栏点击"
        alert.informativeText = "当前未开启“\(permission.title)”权限。为避免 Finder 继续处理 Option 点击并关闭标签页，插件执行已取消。请开启权限后重新点击工具栏按钮。"
        alert.addButton(withTitle: "打开“\(permission.title)”设置")
        alert.addButton(withTitle: "稍后处理")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(permission.settingsURL)
        }
    }
}
