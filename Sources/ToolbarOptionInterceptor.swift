import ApplicationServices
import AppKit

final class ToolbarOptionInterceptor {
    static let shared = ToolbarOptionInterceptor()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var suppressMouseUp = false
    private init() {}

    func start() {
        guard tap == nil else { return }
        guard AXIsProcessTrusted() else {
            log("option interceptor accessibility permission missing")
            notifyPermissionRequired()
            return
        }
        guard CGPreflightListenEventAccess() else {
            log("option interceptor input monitoring permission missing")
            notifyPermissionRequired()
            return
        }
        let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        guard let eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(mask), callback: Self.callback, userInfo: pointer) else {
            log("option interceptor eventTap=create_failed")
            return
        }
        tap = eventTap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        CGEvent.tapEnable(tap: eventTap, enable: true)
        log("option interceptor started")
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
    private func parent(of element: AXUIElement) -> AXUIElement? { var value: CFTypeRef?; guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value) == .success else { return nil }; return value as! AXUIElement }
    private func log(_ message: String) { PluginService.shared.appendRunLog(FWRunLogRecord(event: FWRunLogEvent.build, summary: message, status: 0, level: FWRunLogLevel.info, phase: FWIPC.Phase.build)) }

    private func notifyPermissionRequired() {
        UserNotifier.notify(title: "FinderWand 需要系统权限",
                            body: "请在“系统设置 → 隐私与安全性 → 辅助功能”和“输入监控”中允许 FinderWand-Dev，然后重新启动 App")
    }
}
