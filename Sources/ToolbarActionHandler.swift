import AppKit

/// 处理 Finder 工具栏按钮的点击（主 App 侧）
///
/// 启动器（见 `ToolbarLauncher/main.swift`）被点击后发分布式通知，宿主未运行时改为带启动参数拉起宿主。
/// 收到后：读 Finder 最前窗口的目录与选中项 → 以 `FW_ENTRY=toolbar` 运行插件 →
/// 只有一个可执行的一级菜单项时直接执行，否则在鼠标处弹出菜单（支持多级子菜单）。
final class ToolbarActionHandler: NSObject {

    static let shared = ToolbarActionHandler()

    /// 启动器发出的分布式通知名，object 为插件 id；与 `ToolbarLauncher/main.swift` 保持一致
    static var notificationName: Notification.Name {
        Notification.Name((Bundle.main.bundleIdentifier ?? "") + ".toolbar")
    }

    /// 宿主未运行时，启动器拉起宿主所带的启动参数名（`-FWToolbarPluginID <id>`）
    static let launchArgumentKey = "FWToolbarPluginID"

    /// 工具栏场景运行插件的超时（秒）：不在右键菜单的 2.5s 等待链路上，放宽到 5s
    private let buildTimeout: TimeInterval = 5

    /// 读取 Finder 当前窗口目录与选中项：第一行是目录，其余每行一个选中项
    /// 最前窗口没有对应目录（如「最近使用」、搜索结果）时取桌面。
    private static let finderContextScript = """
    tell application id "com.apple.finder"
        set out to ""
        try
            if (count of Finder windows) > 0 then
                set out to POSIX path of (target of Finder window 1 as alias)
            end if
        end try
        if out is "" then set out to POSIX path of (desktop as alias)
        try
            repeat with x in (selection as alias list)
                set out to out & linefeed & POSIX path of x
            end repeat
        end try
        return out
    end tell
    """

    /// 一次工具栏点击的来源信息：上下文、插件信息与插件运行起点（菜单构建时刻）
    private struct ToolbarOrigin {
        let context: FWContext
        let plugin: FWContext.PluginInfo?
        let pluginName: String
        let builtAt: Date
    }

    /// 当前弹出菜单对应的上下文（菜单项点击时取用）
    private var popupContext: ToolbarOrigin?

    /// 开始监听启动器通知，并处理「宿主由启动器拉起」时带来的那次点击
    func start() {
        DistributedNotificationCenter.default().addObserver(self,
                                                            selector: #selector(handleNotification(_:)),
                                                            name: Self.notificationName,
                                                            object: nil,
                                                            suspensionBehavior: .deliverImmediately)

        if let pluginID = UserDefaults.standard.string(forKey: Self.launchArgumentKey), !pluginID.isEmpty {
            handleClick(pluginID: pluginID)
        }
    }

    @objc private func handleNotification(_ notification: Notification) {
        guard let pluginID = notification.object as? String, !pluginID.isEmpty else { return }

        handleClick(pluginID: pluginID)
    }

    // MARK: - 点击处理

    private func handleClick(pluginID: String) {
        guard let plugin = PluginService.shared.installedPlugins().first(where: { $0.id == pluginID }) else {
            UserNotifier.notify(title: "FinderWand", body: "⚠️ 未找到插件「\(pluginID)」，可在菜单栏「Finder 工具栏」中移除该按钮")
            return
        }

        let name = plugin.metadata.title ?? plugin.id
        // 契约 v2：旧契约插件点击时明确告知升级方式，不静默无反应
        if let rejection = plugin.metadata.schemaRejection(pluginID: plugin.id) {
            PluginService.shared.appendRunLog(FWRunLogRecord(event: FWRunLogEvent.failure,
                                                            summary: "toolbar plugin=\(plugin.id) 契约版本不受支持",
                                                            status: -1,
                                                            output: rejection,
                                                            level: FWRunLogLevel.error,
                                                            phase: FWIPC.Phase.action,
                                                            pluginId: plugin.id))
            UserNotifier.notify(title: "⚠️ 插件「\(name)」契约不兼容", body: rejection)
            return
        }
        guard plugin.metadata.enabled else {
            UserNotifier.notify(title: "FinderWand", body: "插件「\(name)」已停用，可在菜单栏「已安装插件」中启用")
            return
        }
        guard plugin.metadata.entries.contains(.toolbar) else {
            UserNotifier.notify(title: "FinderWand", body: "插件「\(name)」未声明用于工具栏（元信息 entries 不含 toolbar）")
            return
        }

        // 读 Finder、跑插件都是阻塞调用，放到后台；弹菜单回主线程
        PluginService.shared.actionQueue.async {
            self.buildAndRun(plugin: plugin, name: name)
        }
    }

    private func buildAndRun(plugin: PluginService.InstalledPlugin, name: String) {
        let service = PluginService.shared
        let builtAt = Date()
        let context = readFinderContext()
        if let error = context.error {
            service.appendRunLog(FWRunLogRecord(event: FWRunLogEvent.failure,
                                                summary: "toolbar plugin=\(plugin.id) 读取 Finder 当前窗口失败",
                                                status: -1, output: error,
                                                level: FWRunLogLevel.error,
                                                phase: FWIPC.Phase.build,
                                                pluginId: plugin.id))
            UserNotifier.notify(title: "⚠️ 读取 Finder 当前窗口失败",
                                body: "请在「系统设置 › 隐私与安全性 › 自动化」中允许 FinderWand 控制「访达」",
                                openURL: AppInfo.logFileURL)
            return
        }

        // 契约 v2：工具栏入口与右键不同源，上下文来自 AppleScript 读取的最前 Finder 窗口，
        // 记为 menuKind=toolbar 并置 windowDir；结构化信息由 FW_CONTEXT_FILE 传递
        guard let baseContext = toolbarContext(currentDir: context.currentDir,
                                               selected: context.selected) else { return }
        let pluginInfo = FWContext.PluginInfo(
            id: plugin.id,
            version: plugin.metadata.version,
            dir: plugin.entryURL.deletingLastPathComponent().path
        )
        var pluginContext = baseContext
        pluginContext.plugin = pluginInfo

        let scriptContext: FWScriptEnvironment
        do {
            scriptContext = try FWContextFile.make(pluginContext)
        } catch {
            service.appendRunLog(FWRunLogRecord(event: FWRunLogEvent.failure,
                                                summary: "toolbar plugin=\(plugin.id) 上下文生成失败",
                                                status: -1, output: error.localizedDescription,
                                                level: FWRunLogLevel.error,
                                                phase: FWIPC.Phase.build,
                                                requestId: baseContext.requestId,
                                                pluginId: plugin.id,
                                                context: pluginContext))
            UserNotifier.notify(title: "⚠️ 插件「\(name)」上下文生成失败",
                                body: "点击查看运行日志", openURL: AppInfo.logFileURL)
            return
        }
        defer { FWContextFile.remove(scriptContext.fileURL) }

        let result = service.run(executable: plugin.entryURL.path,
                                 args: [],
                                 context: scriptContext,
                                 timeout: buildTimeout)
        let logURL = AppInfo.logFileURL
        if result.timedOut || result.status != 0 {
            let reason = result.timedOut ? "执行超时" : "执行失败，退出码 \(result.status)"
            service.appendRunLog(FWRunLogRecord(event: FWRunLogEvent.build,
                                                summary: "toolbar plugin=\(plugin.id) \(reason)",
                                                status: result.status, output: result.output,
                                                level: FWRunLogLevel.warn,
                                                phase: FWIPC.Phase.build,
                                                requestId: baseContext.requestId,
                                                pluginId: plugin.id,
                                                context: pluginContext))
            UserNotifier.notify(title: "⚠️ 插件「\(name)」\(reason)", body: "点击查看运行日志", openURL: logURL)
            return
        }

        let nodes = PluginOutputParser.parse(result.output)
        service.prepare(nodes,
                        pluginFolder: plugin.entryURL.deletingLastPathComponent(),
                        pluginName: name,
                        pluginInfo: pluginInfo)

        let origin = ToolbarOrigin(context: baseContext, plugin: pluginInfo, pluginName: name, builtAt: builtAt)

        switch ToolbarResolution(nodes) {
        case .none:
            UserNotifier.notify(title: "FinderWand", body: "插件「\(name)」当前没有可用的操作")

        case .execute(let node):
            run(node, origin: origin)

        case .menu(let items):
            DispatchQueue.main.async {
                self.popUpMenu(items, origin: origin)
            }
        }
    }

    /// 工具栏入口的上下文：windowDir 来自 AppleScript 读到的最前 Finder 窗口
    private func toolbarContext(currentDir: String, selected: [String]) -> FWContext? {
        let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle")?.lowercased() == "dark"
        let request: [String: Any] = [
            FWIPC.RequestKey.id: UUID().uuidString,
            FWIPC.RequestKey.selected: selected,
            FWIPC.RequestKey.menuKind: FWIPC.MenuKind.toolbar,
            FWIPC.RequestKey.target: NSNull(),
            FWIPC.RequestKey.windowDir: currentDir,
            FWIPC.RequestKey.phase: FWIPC.Phase.build,
            FWIPC.RequestKey.entry: FWIPC.Entry.toolbar,
            FWIPC.RequestKey.appearance: isDark ? "dark" : "light"
        ]
        return FWContext(request: request)
    }

    /// 以工具栏触发方式执行菜单项：点击时已读过 Finder 上下文，直接标 `phase=action`
    private func run(_ node: MenuNode, origin: ToolbarOrigin) {
        guard let action = node.action else { return }

        var actionContext = origin.context
        actionContext.plugin = origin.plugin
        actionContext = FWActionContext.toolbar(context: actionContext, builtAt: origin.builtAt)

        let stored = PluginService.StoredAction(action: action,
                                               buildRequestId: nil,
                                               plugin: origin.plugin,
                                               title: node.title,
                                               pluginName: origin.pluginName)
        let invocation = PluginService.ActionInvocation(stored: stored, context: actionContext)
        PluginService.shared.actionQueue.async {
            PluginService.shared.execute(invocation)
        }
    }

    // MARK: - 读取 Finder 上下文

    private func readFinderContext() -> (currentDir: String, selected: [String], error: String?) {
        let result = PluginService.shared.run(executable: "/usr/bin/osascript",
                                              args: ["-e", Self.finderContextScript],
                                              context: nil,
                                              timeout: 10)
        guard result.status == 0 else {
            return ("", [], result.output.isEmpty ? "osascript 退出码 \(result.status)" : result.output)
        }

        let lines = result.output
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            // 目录统一去掉尾部斜杠（根目录除外），与右键菜单传入的格式一致
            .map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }

        guard let currentDir = lines.first else {
            return ("", [], "未读到 Finder 当前目录")
        }

        return (currentDir, Array(lines.dropFirst()), nil)
    }

    // MARK: - 弹出菜单

    private func popUpMenu(_ nodes: [MenuNode], origin: ToolbarOrigin) {
        popupContext = origin
        let menu = NSMenu()
        menu.autoenablesItems = false
        append(nodes, to: menu)

        // 菜单栏 App 没有窗口，直接 popUp(in: nil) 时菜单会被立即关闭（实测 1s 内返回 false）。
        // 做法：在鼠标处放一个透明的小窗口，激活本 App 并让它成为 key 窗口，再以它为宿主弹出菜单。
        let location = NSEvent.mouseLocation
        let anchor = NSPanel(contentRect: NSRect(x: location.x, y: location.y, width: 1, height: 1),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered,
                             defer: false)
        anchor.isOpaque = false
        anchor.backgroundColor = .clear
        anchor.level = .popUpMenu
        anchor.hasShadow = false
        anchor.ignoresMouseEvents = true

        // 先等启动器退出：启动器退出时系统可能把焦点交还 Finder，菜单会随之关闭
        whenLaunchersExited {
            NSApp.activate(ignoringOtherApps: true)
            anchor.makeKeyAndOrderFront(nil)

            // 等激活完成再弹：激活是异步的，未完成时弹出的菜单会随激活过程关闭
            self.whenActive {
                let chosen = menu.popUp(positioning: nil, at: .zero, in: anchor.contentView)
                anchor.orderOut(nil)
                if !chosen {
                    // 未选择任何项时把焦点还给 Finder
                    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
                }
            }
        }
    }

    /// 本 App 的工具栏启动器都已退出（或最多等 1s）后在主线程执行
    private func whenLaunchersExited(_ body: @escaping () -> Void) {
        let prefix = (Bundle.main.bundleIdentifier ?? "") + ".toolbar."
        let deadline = Date().addingTimeInterval(1)
        func check() {
            let running = NSWorkspace.shared.runningApplications.contains {
                $0.bundleIdentifier?.hasPrefix(prefix) == true
            }
            if !running || Date() > deadline {
                body()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: check)
            }
        }
        check()
    }

    /// 本 App 激活完成（或最多等 1s）后在主线程执行
    private func whenActive(_ body: @escaping () -> Void) {
        let deadline = Date().addingTimeInterval(1)
        func check() {
            if NSApp.isActive || Date() > deadline {
                body()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: check)
            }
        }
        check()
    }

    private func append(_ nodes: [MenuNode], to menu: NSMenu) {
        for node in nodes {
            if node.isSeparator {
                menu.addItem(.separator())
                continue
            }

            let item = NSMenuItem(title: node.title, action: nil, keyEquivalent: "")
            item.isEnabled = node.enabled
            item.image = image(for: node)

            if !node.children.isEmpty {
                let submenu = NSMenu()
                submenu.autoenablesItems = false
                append(node.children, to: submenu)
                item.submenu = submenu
            } else if node.action != nil, node.enabled {
                item.target = self
                item.action = #selector(menuItemClicked(_:))
                item.representedObject = node
            }

            menu.addItem(item)
        }
    }

    /// 菜单项图标：`image=` 原样显示，`sfimage=` 按模板图随明暗模式着色
    private func image(for node: MenuNode) -> NSImage? {
        if let base64 = node.imageData,
           let data = Data(base64Encoded: base64),
           let image = NSImage(data: data) {
            image.size = NSSize(width: 16, height: 16)
            return image
        }

        if let name = node.sfimage, let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
            image.isTemplate = true
            return image
        }

        return nil
    }

    @objc private func menuItemClicked(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? MenuNode, let origin = popupContext else { return }

        run(node, origin: origin)
    }
}
