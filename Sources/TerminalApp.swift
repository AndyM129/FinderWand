import AppKit

/// 终端驱动：把「在某个终端里执行一次性脚本」的投递方式收敛到各终端自己的实现中。
///
/// 新增第三方终端时只需：实现本协议 + 在 `TerminalDriverRegistry.all` 追加一行。
/// `PluginService`、`TerminalSplit`、菜单栏「终端应用」与 `terminal=<id>` 解析均无需改动；
/// 没有零回显投递能力的终端可在自己的驱动里退回键入式片段，不影响既有终端。
protocol TerminalDriver {

    /// 配置标识，也是 `settings.json` 的 `terminalApp` 取值与 `terminal=<id>` 的参数值
    var id: String { get }
    var bundleIdentifier: String { get }
    var displayName: String { get }

    /// 是否支持不经键入的投递（决定终端里会不会出现命令文本）
    var supportsSilentLaunch: Bool { get }

    /// 普通执行的完整 AppleScript；osascript argv 的 item 1 为一次性脚本路径
    func launchScript() -> String

    /// 分屏执行的终端片段；`TerminalSplit` 公共脚本已定义 scriptPath 与 termBounds
    func splitScript() -> String
}

extension TerminalDriver {
    var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) != nil
    }
}

/// 系统「终端」：`open` 可执行 .command 文件会在新窗口直接执行脚本内容，不经键入
struct SystemTerminalDriver: TerminalDriver {
    let id = "terminal"
    let bundleIdentifier = "com.apple.Terminal"
    let displayName = "终端"
    let supportsSilentLaunch = true

    func launchScript() -> String {
        """
        on run argv
            set scriptPath to item 1 of argv
            -- POSIX file 需在 tell 之外转成 alias；直接在 tell 内写会报「不能获得 POSIX file ...」(-1728)
            set scriptFile to (POSIX file scriptPath) as alias
            tell application id "com.apple.Terminal"
                -- 先 open 再 activate：否则终端未运行时 activate 会自动多开一个空窗口
                open scriptFile
                repeat 20 times
                    if (count of windows) > 0 then exit repeat
                    delay 0.1
                end repeat
                activate
            end tell
        end run
        """
    }

    func splitScript() -> String {
        """
            set scriptFile to (POSIX file scriptPath) as alias
            set previousIDs to {}
            if application id "com.apple.Terminal" is running then
                tell application id "com.apple.Terminal" to set previousIDs to get id of every window
            end if
            tell application id "com.apple.Terminal"
                open scriptFile
                set newID to missing value
                repeat 20 times
                    set newIDs to {}
                    set currentIDs to get id of every window
                    repeat with windowID in currentIDs
                        if (contents of windowID) is not in previousIDs then set end of newIDs to contents of windowID
                    end repeat
                    if (count of newIDs) > 1 then exit repeat
                    if (count of newIDs) is 1 then
                        set newID to item 1 of newIDs
                        exit repeat
                    end if
                    delay 0.1
                end repeat
                set placed to false
                if newID is not missing value then
                    set termWindow to window id newID
                    if termBounds is {} then
                        set placed to true
                    else
                        try
                            repeat 20 times
                                set bounds of termWindow to termBounds
                                delay 0.1
                                set placed to my nearBounds(bounds of termWindow, termBounds, 30)
                                if placed then exit repeat
                            end repeat
                        end try
                    end if
                end if
                activate
                return placed
            end tell
        """
    }
}

/// iTerm2：`create window/tab with default profile command` 覆盖 profile 的登录命令，
/// 作为会话启动命令直接执行，不走 `write text`（后者等价于键入，必然回显）
struct ITermDriver: TerminalDriver {
    let id = "iterm"
    let bundleIdentifier = "com.googlecode.iterm2"
    let displayName = "iTerm"
    let supportsSilentLaunch = true

    func launchScript() -> String {
        """
        on run argv
            set scriptPath to item 1 of argv
            set launchCommand to "/bin/zsh " & quoted form of scriptPath
            set wasRunning to application id "com.googlecode.iterm2" is running
            tell application id "com.googlecode.iterm2"
                -- 已有窗口时开新标签页；否则直接新建带启动命令的窗口
                if wasRunning and (count of windows) > 0 then
                    tell current window to create tab with default profile command launchCommand
                else
                    create window with default profile command launchCommand
                end if
                activate
            end tell
        end run
        """
    }

    func splitScript() -> String {
        """
            set launchCommand to "/bin/zsh " & quoted form of scriptPath
            tell application id "com.googlecode.iterm2"
                set termWindow to (create window with default profile command launchCommand)
                -- 会话初始化完成后 iTerm 会按 profile 再调整一次窗口，必须校验并重设
                set placed to termBounds is {}
                if not placed then
                    try
                        repeat 20 times
                            set bounds of termWindow to termBounds
                            delay 0.1
                            set placed to my nearBounds(bounds of termWindow, termBounds, 30)
                            if placed then exit repeat
                        end repeat
                    end try
                end if
                activate
                return placed
            end tell
        """
    }
}

/// 终端驱动注册表：终端列表、设置选中项与 `terminal=` 解析的唯一来源
enum TerminalDriverRegistry {

    /// 新增终端在此追加驱动即可；第一项为未安装 / 非法配置时的回退终端
    static let all: [TerminalDriver] = [SystemTerminalDriver(), ITermDriver()]

    static var fallback: TerminalDriver { all[0] }

    static func driver(id: String) -> TerminalDriver? {
        all.first { $0.id == id }
    }

    /// 菜单栏「终端应用」设置选中的终端；配置非法时回退系统「终端」
    static var preferred: TerminalDriver {
        driver(id: AppSettings.shared.terminalAppID) ?? fallback
    }

    static func setPreferred(id: String) {
        guard driver(id: id) != nil else { return }
        AppSettings.shared.setTerminalAppID(id)
    }

    /// 按 `terminal=` 参数选驱动；未注册的 id 返回 nil（由调用方按后台执行处理），
    /// 选中但未安装时回退系统「终端」
    static func resolve(_ choice: TerminalChoice) -> TerminalDriver? {
        let selected: TerminalDriver?
        switch choice {
        case .followSetting: selected = preferred
        case .specific(let id): selected = driver(id: id)
        }

        guard let selected else { return nil }
        return selected.isInstalled ? selected : fallback
    }
}
