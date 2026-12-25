import Foundation
import AppKit
import FinderSync

/// Finder Sync 扩展主类（M3 slice 2：xbar 风格动态多级菜单）
/// 职责（沙箱内）：
///   1. 监控根目录，使右键菜单在任意路径出现
///   2. 右键时同步向主 App 请求「菜单规格」（主 App 跑脚本、解析输出后返回），据此构建多级菜单
///   3. 点击可执行项时，携带 actionId 通知主 App 执行对应动作
/// 说明：扩展不读插件目录、不执行脚本，全部交由非沙箱主 App，规避沙箱限制。
class FinderSync: FIFinderSync {

    /// 轮询响应文件的间隔（微秒）：fileExists 开销极小，间隔越短菜单出现越快
    private let pollInterval: useconds_t = 5_000

    override init() {
        super.init()
        refreshDirectoryURLs()
        observeVolumeChanges()
    }

    // MARK: - 监控目录注册

    /// 注册当前所有已挂载卷为监控目录。
    /// Finder Sync 的目录观察不跨卷边界：`/` 只覆盖启动卷，挂载在 /Volumes 下的
    /// 独立卷（外接盘、NAS 等网络卷）必须把各自的挂载点单独加入，右键菜单才会出现。
    private func refreshDirectoryURLs() {
        // mountedVolumeURLs 返回各卷挂载点（含 `/`、/Volumes/... 等）；
        // 再并上根卷兜底，directoryURLs 为 Set，天然去重。
        let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: nil,
            options: []
        ) ?? []

        FIFinderSyncController.default().directoryURLs = Set(mounted).union([URL(fileURLWithPath: "/")])
    }

    /// 监听卷的挂载/卸载，变化时重新注册监控目录，使 NAS 等插拔即时生效。
    private func observeVolumeChanges() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ]
        for name in names {
            center.addObserver(
                self,
                selector: #selector(volumesChanged(_:)),
                name: name,
                object: nil)
        }
    }

    @objc private func volumesChanged(_ note: Notification) {
        refreshDirectoryURLs()
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    /// 右键菜单：向主 App 请求菜单规格并构建
    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")
        guard let channel = FinderMenuChannel.allCases.first(where: { $0.extensionID == Bundle.main.bundleIdentifier }) else {
            return menu
        }
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap { app in
            app.isTerminated ? nil : app.bundleIdentifier
        })
        let hosts = Set(FinderMenuChannel.allCases.filter { runningIDs.contains($0.hostID) })
        // 正在回调的扩展必然可用。对端只在系统已拉起其扩展时参与，避免把已安装但关闭的扩展选中。
        let extensions = Set(FinderMenuChannel.allCases.filter { $0 == channel || runningIDs.contains($0.extensionID) })
        switch FinderMenuRouting.resolve(channel: channel, runningHosts: hosts, availableExtensions: extensions) {
        case .hidden:
            return menu
        case .launch:
            let item = NSMenuItem(title: "启动 \(channel.displayName)", action: #selector(launchHostApp(_:)), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            return menu
        case .build:
            break
        }

        guard let items = requestMenuSpec(menuKind: Self.menuKindName(menuKind)) else {
            menu.addItem(placeholderItem(title: "\(channel.displayName)（菜单暂未响应）"))
            return menu
        }

        guard !items.isEmpty else {
            // 有响应但无菜单项：主 App 在运行，只是当前无插件输出可显示项
            menu.addItem(placeholderItem(title: "\(channel.displayName)（无可用菜单）"))
            return menu
        }

        appendItems(items, to: menu, isDark: Self.isDarkAppearance)
        return menu
    }

    /// 构造不可点击的占位菜单项
    private func placeholderItem(title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: - 请求菜单规格

    /// 采集扩展侧可见的上下文原值（DESIGN.md 6.2 / 6.4）
    /// `menu(for:)` 与该菜单的 action 中调用同一函数，保证 build / action 字段语义一致。
    /// `selectedItemURLs()` 返回 nil 表示本次读不到采集值；`targetedURL()` 为 nil 是空白右键的正常取值。
    private static func sampledRequestFields() -> [String: Any] {
        let controller = FIFinderSyncController.default()
        let selected = controller.selectedItemURLs()

        return [
            FWIPC.RequestKey.selected: (selected ?? []).map { $0.path },
            // 契约 v2：原样保留被 Control-click 的目标，不再只推断成目录
            FWIPC.RequestKey.target: controller.targetedURL()?.path ?? NSNull(),
            FWIPC.RequestKey.appearance: Self.isDarkAppearance ? "dark" : "light",
            FWIPC.RequestKey.optionKey: CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate),
            FWIPC.RequestKey.resampled: selected != nil
        ]
    }

    /// 写构建请求、通知主 App、轮询响应，返回菜单项数组
    private func requestMenuSpec(menuKind: String) -> [[String: Any]]? {
        let containerData = URL(fileURLWithPath: NSHomeDirectory())
        let requestId = UUID().uuidString

        let requestsDir = FWIPC.buildRequestsDirectory(containerDataDirectory: containerData)
        let responsesDir = FWIPC.buildResponsesDirectory(containerDataDirectory: containerData)
        let requestURL = requestsDir.appendingPathComponent("\(requestId).json")
        let responseURL = responsesDir.appendingPathComponent("\(requestId).json")

        // 契约 v2：把 menuKind 与采集原值带过 IPC，供主 App 构造 FWContext
        var request = Self.sampledRequestFields()
        request[FWIPC.RequestKey.id] = requestId
        request[FWIPC.RequestKey.menuKind] = menuKind
        request[FWIPC.RequestKey.phase] = FWIPC.Phase.build
        request[FWIPC.RequestKey.entry] = FWIPC.Entry.contextMenu

        do {
            try FileManager.default.createDirectory(at: requestsDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: responsesDir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: request, options: [])
            // 原子写入，避免主 App 读到半截请求
            try data.write(to: requestURL, options: .atomic)
        } catch {
            NSLog("FinderWand 扩展: 写构建请求失败 \(error.localizedDescription)")
            return nil
        }

        postDarwinNotification(FWIPC.darwinBuildName)

        let items = waitForResponse(at: responseURL)
        if items == nil {
            // 超时：撤回尚未被主 App 取走的请求，主 App 未运行时不留积压
            try? FileManager.default.removeItem(at: requestURL)
        }

        return items
    }

    /// 轮询等待主 App 写出的响应文件
    private func waitForResponse(at responseURL: URL) -> [[String: Any]]? {
        let deadline = Date().addingTimeInterval(FWIPC.buildTimeout)

        while Date() < deadline {
            if FileManager.default.fileExists(atPath: responseURL.path) {
                defer { try? FileManager.default.removeItem(at: responseURL) }
                guard
                    let data = try? Data(contentsOf: responseURL),
                    let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    return nil
                }

                return object["items"] as? [[String: Any]]
            }
            usleep(pollInterval)
        }

        return nil
    }

    // MARK: - 构建菜单

    /// 递归把菜单项数组添加到菜单
    private func appendItems(_ items: [[String: Any]], to menu: NSMenu, isDark: Bool) {
        for item in items {
            if item["separator"] as? Bool == true {
                // Finder Sync 右键菜单不支持原生分隔线（NSMenuItem.separator 会显示为空行），
                // 仅用受支持的 title+enabled 属性，以一行短横线模拟。
                let separator = NSMenuItem(title: "-------------------", action: nil, keyEquivalent: "")
                separator.isEnabled = false
                menu.addItem(separator)
                continue
            }

            let title = item["title"] as? String ?? ""
            let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let isEnabled = (item["enabled"] as? Bool) != false

            if let children = item["children"] as? [[String: Any]], !children.isEmpty {
                let submenu = NSMenu(title: title)
                appendItems(children, to: submenu, isDark: isDark)
                menuItem.submenu = submenu
            } else if let actionId = item["actionId"] as? Int {
                menuItem.action = #selector(runAction(_:))
                menuItem.target = self
                menuItem.tag = actionId
            }

            // disabled=true → 置灰（Finder Sync 支持 enabled 属性）
            if !isEnabled {
                menuItem.isEnabled = false
            }

            // 图标：插件图片原样显示；SF Symbol 按当前深浅色着色，禁用项图标同步变暗，与置灰标题一致
            if let imageData = (item["imageData"] as? String).flatMap({ Data(base64Encoded: $0) }),
               let image = NSImage(data: imageData) {
                image.size = NSSize(width: 16, height: 16)
                menuItem.image = image
            } else if let symbol = item["sfimage"] as? String {
                menuItem.image = Self.tintedSymbol(symbol, accessibilityDescription: title, enabled: isEnabled, isDark: isDark)
            }

            menu.addItem(menuItem)
        }
    }

    /// 当前系统是否为深色外观
    private static var isDarkAppearance: Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle")?.lowercased() == "dark"
    }

    /// 生成按当前系统深浅色着色的 SF Symbol 图标（禁用项变暗）
    private static func tintedSymbol(_ name: String, accessibilityDescription: String, enabled: Bool, isDark: Bool) -> NSImage? {
        var color: NSColor = isDark ? .white : .black
        if !enabled {
            // 与置灰标题保持一致：降低不透明度
            color = color.withAlphaComponent(0.35)
        }

        guard let tinted = MenuItemImage.symbol(named: name,
                                                accessibilityDescription: accessibilityDescription,
                                                color: color) else { return nil }
        tinted.isTemplate = false
        return tinted
    }

    // MARK: - 执行动作

    /// 点击可执行项：在该菜单的 action 中重新采集上下文，携带 actionId 通知主 App 执行
    /// Apple 文档明确 `targetedURL()` / `selectedItemURLs()` 在 `menu(for:)` 或该菜单的 action 中有效。
    @objc func runAction(_ sender: NSMenuItem) {
        let actionId = sender.tag
        guard actionId != 0 else { return }

        let containerData = URL(fileURLWithPath: NSHomeDirectory())
        let actionsDir = FWIPC.actionRequestsDirectory(containerDataDirectory: containerData)
        let requestId = UUID().uuidString

        // 契约 v2：动作期上下文以本次重采样为准，构建期快照只作 fallback（见 DESIGN.md 6.4）
        var request = Self.sampledRequestFields()
        request[FWIPC.RequestKey.id] = requestId
        request[FWIPC.RequestKey.actionId] = actionId
        request[FWIPC.RequestKey.phase] = FWIPC.Phase.action
        request[FWIPC.RequestKey.entry] = FWIPC.Entry.contextMenu

        do {
            try FileManager.default.createDirectory(at: actionsDir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: request, options: [])
            try data.write(to: actionsDir.appendingPathComponent("\(requestId).json"), options: .atomic)
        } catch {
            NSLog("FinderWand 扩展: 写动作请求失败 \(error.localizedDescription)")
            return
        }

        postDarwinNotification(FWIPC.darwinActionName)
    }

    // MARK: - 辅助

    /// 启动（或激活）宿主主 App：扩展位于 `<App>.app/Contents/PlugIns/<扩展>.appex`
    @objc func launchHostApp(_ sender: NSMenuItem) {
        let appURL = Bundle.main.bundleURL
            .deletingLastPathComponent() // PlugIns
            .deletingLastPathComponent() // Contents
            .deletingLastPathComponent() // <App>.app
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error = error {
                NSLog("FinderWand 扩展: 启动主 App 失败 \(error.localizedDescription)")
            }
        }
    }

    /// `FIMenuKind` → 契约 v2 的 `menuKind` 字符串（与 `DESIGN.md` 6.2 对齐）
    private static func menuKindName(_ kind: FIMenuKind) -> String {
        switch kind {
        case .contextualMenuForItems: return FWIPC.MenuKind.items
        case .contextualMenuForContainer: return FWIPC.MenuKind.container
        case .contextualMenuForSidebar: return FWIPC.MenuKind.sidebar
        case .toolbarItemMenu: return FWIPC.MenuKind.toolbarItemMenu
        default: return FWIPC.MenuKind.unknown
        }
    }

    /// 发送 Darwin 通知
    private func postDarwinNotification(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name as CFString),
            nil,
            nil,
            true)
    }
}
