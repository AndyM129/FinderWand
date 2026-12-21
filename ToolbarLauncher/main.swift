import AppKit

// Finder 工具栏按钮启动器
//
// 宿主 App 为每个声明了 `entries: [toolbar]` 的插件复制一份本程序，写入插件 id 与宿主 BundleID 后重签名，
// 用户按住 ⌘ 把它拖到 Finder 工具栏。点击按钮时 Finder 启动本程序，本程序只做一件事：
// 通知宿主「工具栏按钮 <插件 id> 被点击」，随即退出。读 Finder 路径、运行插件、弹菜单都由宿主完成。
//
// 通知方式：宿主在运行时发分布式通知；宿主未运行时带启动参数拉起宿主。
// 不用 URL Scheme，避免网页通过链接触发本机插件。

let info = Bundle.main.infoDictionary ?? [:]

guard
    let hostBundleID = info["FWHostBundleID"] as? String, !hostBundleID.isEmpty,
    let pluginID = info["FWToolbarPluginID"] as? String, !pluginID.isEmpty
else {
    // 未经宿主写入配置的模板本身被直接打开时，不做任何事
    exit(1)
}

/// 宿主监听的分布式通知名，与宿主 `ToolbarActionHandler.notificationName` 保持一致
let notificationName = Notification.Name(hostBundleID + ".toolbar")
// Finder 消费鼠标事件，启动器只能读取启动瞬间仍保留的修饰键状态。
let optionKeyPressed = CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate)

if let host = NSRunningApplication.runningApplications(withBundleIdentifier: hostBundleID).first {
    // 宿主刚启动、尚未注册监听时，等它启动完成再发，避免通知丢失
    let deadline = Date().addingTimeInterval(3)
    while !host.isFinishedLaunching, Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }

    DistributedNotificationCenter.default().postNotificationName(notificationName,
                                                                 object: pluginID,
                                                                 userInfo: ["optionKey": optionKeyPressed],
                                                                 deliverImmediately: true)
    // 投递是异步的：发完立即退出，通知可能还没交给系统就随进程丢失（实测点击偶发无反应），稍等再退
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    exit(0)
}

// 宿主未运行：带启动参数拉起，宿主启动完成后处理这次点击
guard let hostURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: hostBundleID) else {
    exit(1)
}

let configuration = NSWorkspace.OpenConfiguration()
configuration.arguments = ["-FWToolbarPluginID", pluginID,
                           "-FWToolbarOptionKey", optionKeyPressed ? "YES" : "NO"]
configuration.activates = false

let launched = DispatchSemaphore(value: 0)
NSWorkspace.shared.openApplication(at: hostURL, configuration: configuration) { _, _ in
    launched.signal()
}
_ = launched.wait(timeout: .now() + 5)
exit(0)
