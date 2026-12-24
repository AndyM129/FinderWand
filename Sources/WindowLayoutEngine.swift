import AppKit
import ApplicationServices

/// 通用窗口布局的执行层。终端驱动仍负责打开新窗口，本类型只向驱动传入算好的坐标。
enum WindowLayoutEngine {
    typealias ScriptRunner = (String, [String]) -> PluginService.RunResult

    struct FinderWindow: Decodable {
        let id: Int
        let bounds: Bounds

        struct Bounds: Decodable {
            let x: CGFloat
            let y: CGFloat
            let width: CGFloat
            let height: CGFloat
        }
    }

    struct Prepared {
        let finder: FinderWindow?
        let placement: WindowPlacement?
        let warning: String?
    }

    enum OpenError: LocalizedError {
        case appNotFound, invalidTarget, launchFailed, launchTimeout

        var errorDescription: String? {
            switch self {
            case .appNotFound: return "找不到指定的应用"
            case .invalidTarget: return "打开目标必须是绝对路径或有效 URL"
            case .launchFailed: return "系统未返回已打开的应用"
            case .launchTimeout: return "等待应用打开超时"
            }
        }
    }

    static func prepare(_ layout: WindowLayout?, finderID: Int?, run: ScriptRunner) -> Prepared {
        guard let layout else { return Prepared(finder: nil, placement: nil, warning: nil) }
        if case .invalid(let reason) = layout {
            return Prepared(finder: nil, placement: nil, warning: reason)
        }
        if layout == .center {
            let placement = centerPlacement(bounds: nil)
            return Prepared(finder: nil, placement: placement, warning: nil)
        }
        let result = run(finderSampleScript, [finderID.map(String.init) ?? ""])
        let finder = result.status == 0 ? try? JSONDecoder().decode(FinderWindow.self, from: Data(result.output.utf8)) : nil
        if layout.movesFinder && finder == nil {
            let reason = result.status == 0 ? "找不到触发操作的 Finder 窗口" : result.output
            return Prepared(finder: nil, placement: nil, warning: reason)
        }
        guard let screen = screen(for: finder), let placement = layout.resolve(in: screen) else {
            return Prepared(finder: finder, placement: nil, warning: "窗口布局超出可用屏幕区域，或无法读取屏幕")
        }
        return Prepared(finder: finder, placement: placement, warning: nil)
    }

    /// 旧 split=center 的居中尺寸保持 80% 高度与 3:2 宽高比，屏幕按 Finder 窗口中心选择。
    static func centerPlacement(bounds: CGRect?) -> WindowPlacement {
        let screen = screen(for: bounds)
        var height = (screen.height * 0.8).rounded(.down)
        var width = (height * 1.5).rounded(.down)
        if width > screen.width {
            width = screen.width
            height = (width / 1.5).rounded(.down)
        }
        return WindowPlacement(finder: nil, opened: CGRect(
            x: screen.minX + ((screen.width - width) / 2).rounded(.down),
            y: screen.minY + ((screen.height - height) / 2).rounded(.down),
            width: width, height: height))
    }

    private static func screen(for bounds: CGRect?) -> CGRect {
        let screens = NSScreen.screens
        let mainHeight = screens.first?.frame.height ?? 0
        let cgBounds = bounds.map {
            CGRect(x: $0.minX, y: mainHeight - ($0.minY + $0.height), width: $0.width, height: $0.height)
        }
        let visible = screens.map { screen -> CGRect in
            let frame = screen.visibleFrame
            return CGRect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height)
        }
        let center = cgBounds.map { CGPoint(x: $0.midX, y: $0.midY) }
        if let center, let hit = visible.first(where: { $0.contains(center) }) { return hit }
        return visible.first ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
    }

    private static func screen(for finder: FinderWindow?) -> CGRect? {
        let compute = { () -> CGRect? in
            let screens = NSScreen.screens
            guard let origin = screens.first?.frame.maxY else { return nil }
            let mouse = NSEvent.mouseLocation
            let point = finder.map {
                CGPoint(x: $0.bounds.x + $0.bounds.width / 2,
                        y: origin - ($0.bounds.y + $0.bounds.height / 2))
            } ?? mouse
            let screen = screens.first { $0.frame.contains(point) } ?? screens.first
            guard let frame = screen?.visibleFrame else { return nil }
            return CGRect(x: frame.minX, y: origin - frame.maxY, width: frame.width, height: frame.height)
        }
        return Thread.isMainThread ? compute() : DispatchQueue.main.sync(execute: compute)
    }

    static func placeFinder(_ prepared: Prepared, run: ScriptRunner) -> String? {
        guard let frame = prepared.placement?.finder, let finder = prepared.finder else { return nil }
        let result = run(finderPlacementScript, [String(finder.id)] + TerminalSplit.boundsArguments(frame))
        let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.status != 0 || output != "true" {
            return result.status == 0 ? "Finder 未接受请求的窗口尺寸" : result.output
        }
        return nil
    }

    static func open(_ command: OpenAppCommand, prepared: Prepared, run: ScriptRunner) throws -> String? {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: command.bundleID) else {
            throw OpenError.appNotFound
        }
        let target = try command.target.map(Self.targetURL)
        let desired = prepared.placement?.opened
        let trusted = desired != nil && AXIsProcessTrusted()
        var prior: [pid_t: [AXUIElement]] = [:]
        var unreadable = Set<pid_t>()
        if trusted {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: command.bundleID) {
                if let windows = windows(for: app.processIdentifier) {
                    prior[app.processIdentifier] = windows
                } else {
                    unreadable.insert(app.processIdentifier)
                }
            }
        }
        let app = try launch(appURL, target: target)
        if let warning = prepared.warning { return warning }
        if let desired {
            guard trusted else { return "应用已打开。调整新窗口需要辅助功能权限" }
            let pid = app.processIdentifier
            guard !unreadable.contains(pid) else { return "应用已打开，无法读取打开前的窗口列表" }
            guard let window = newWindow(pid: pid, excluding: prior[pid] ?? []) else {
                return "应用已打开，未能唯一识别本次新建的窗口"
            }
            guard setFrame(desired, for: window) else { return "应用已打开，新窗口未接受请求的位置或尺寸" }
        }
        return placeFinder(prepared, run: run)
    }

    static func targetURL(_ value: String) throws -> URL {
        if value.hasPrefix("/") { return URL(fileURLWithPath: value) }
        if value.hasPrefix("~/") { return URL(fileURLWithPath: (value as NSString).expandingTildeInPath) }
        guard let url = URL(string: value), url.scheme != nil else { throw OpenError.invalidTarget }
        return url
    }

    private static func launch(_ app: URL, target: URL?) throws -> NSRunningApplication {
        let completed = DispatchSemaphore(value: 0)
        var result: Result<NSRunningApplication, Error>?
        let callback: (NSRunningApplication?, Error?) -> Void = { application, error in
            if let error { result = .failure(error) }
            else if let application { result = .success(application) }
            else { result = .failure(OpenError.launchFailed) }
            completed.signal()
        }
        DispatchQueue.main.async {
            let configuration = NSWorkspace.OpenConfiguration()
            if let target {
                NSWorkspace.shared.open([target], withApplicationAt: app, configuration: configuration, completionHandler: callback)
            } else {
                NSWorkspace.shared.openApplication(at: app, configuration: configuration, completionHandler: callback)
            }
        }
        guard completed.wait(timeout: .now() + 10) == .success, let result else { throw OpenError.launchTimeout }
        return try result.get()
    }

    private static func newWindow(pid: pid_t, excluding prior: [AXUIElement]) -> AXUIElement? {
        let deadline = Date().addingTimeInterval(3)
        var candidate: AXUIElement?
        var stableSince = Date()
        while Date() < deadline {
            let fresh = windows(for: pid)?.filter { window in
                attribute(kAXSubroleAttribute, on: window) as? String == kAXStandardWindowSubrole
                    && !prior.contains { CFEqual($0, window) }
            } ?? []
            if fresh.count > 1 { return nil }
            if let window = fresh.first, let current = candidate, CFEqual(window, current) {
                if Date().timeIntervalSince(stableSince) >= 0.1 { return window }
            } else {
                candidate = fresh.first
                stableSince = Date()
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return nil
    }

    private static func windows(for pid: pid_t) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        return attribute(kAXWindowsAttribute, on: app) as? [AXUIElement]
    }

    private static func attribute(_ name: String, on element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        guard let position = attribute(kAXPositionAttribute, on: window),
              CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(kAXSizeAttribute, on: window),
              CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        return CGRect(origin: origin, size: dimensions)
    }

    private static func setFrame(_ target: CGRect, for window: AXUIElement) -> Bool {
        guard let original = frame(of: window) else { return false }
        for name in [kAXPositionAttribute, kAXSizeAttribute] {
            var writable = DarwinBoolean(false)
            guard AXUIElementIsAttributeSettable(window, name as CFString, &writable) == .success,
                  writable.boolValue else { return false }
        }
        func apply(_ frame: CGRect) {
            var origin = frame.origin
            var size = frame.size
            if let value = AXValueCreate(.cgPoint, &origin) {
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
            }
            if let value = AXValueCreate(.cgSize, &size) {
                AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
            }
        }
        for _ in 0..<3 {
            apply(target)
            if let actual = frame(of: window),
               abs(actual.minX - target.minX) <= 2,
               abs(actual.minY - target.minY) <= 2,
               abs(actual.width - target.width) <= 2,
               abs(actual.height - target.height) <= 2 { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        apply(original)
        return false
    }

    private static let finderSampleScript = #"""
    function run(argv) {
        const windows = Application("Finder").windows();
        const window = argv[0] ? windows.find(w => w.id() === Number(argv[0])) : windows[0];
        return window ? JSON.stringify({id: window.id(), bounds: window.bounds()}) : "null";
    }
    """#

    private static let finderPlacementScript = """
    on run argv
        set windowID to item 1 of argv as integer
        set requested to {(item 2 of argv) as integer, (item 3 of argv) as integer, ¬
            (item 4 of argv) as integer, (item 5 of argv) as integer}
        tell application id "com.apple.finder"
            set targetWindow to Finder window id windowID
            set originalBounds to bounds of targetWindow
            set bounds of targetWindow to requested
            if bounds of targetWindow is equal to requested then return true
            set bounds of targetWindow to originalBounds
            return false
        end tell
    end run
    """
}

