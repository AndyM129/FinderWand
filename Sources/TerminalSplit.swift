import AppKit

/// 终端分屏（`split=`）：新开终端窗口，与当前目录所在的 Finder 窗口按方向等分该窗口所在屏幕
///
/// 做法沿用 OpenIn 插件 `split_with_iterm` 已验证的思路：
/// - 按目录找出触发本次操作的 Finder 窗口（它必然在当前桌面），找不到再新开一个；
/// - 按 Finder 窗口中心点所在的屏幕计算区域，多显示器下不会算到主屏上；
/// - 终端窗口建好后再 activate：此时它在当前桌面已有窗口，系统不会跳到别的桌面；
/// - 终端会按字符网格取整并在会话初始化后调整一次窗口，因此反复设置尺寸直到接近目标。
enum TerminalSplit {

    /// 各屏幕可用区域（已排除菜单栏与 Dock），每行一个「left top width height」
    /// AppleScript 的窗口坐标原点在主屏左上，Cocoa 原点在主屏左下，这里换算 y。
    static func screenGeometry() -> String {
        let compute = { () -> String in
            let screens = NSScreen.screens
            guard let mainHeight = screens.first?.frame.height else { return "" }

            return screens.map { screen in
                let frame = screen.visibleFrame
                return [frame.minX, mainHeight - frame.maxY, frame.width, frame.height]
                    .map { String(Int($0.rounded())) }
                    .joined(separator: " ")
            }
            .joined(separator: "\n")
        }

        return Thread.isMainThread ? compute() : DispatchQueue.main.sync(execute: compute)
    }

    /// 生成分屏 AppleScript
    /// 参数（osascript argv）：1 目标目录、2 屏幕区域（见 `screenGeometry`）、3 方向（vertical / horizontal）、4 终端命令行
    static func appleScript(for app: TerminalApp) -> String {
        commonScript + "\n" + terminalScript(for: app) + "\nend run\n"
    }

    /// 公共部分：解析参数、定位 Finder 窗口、计算两块区域、摆放 Finder 窗口
    private static let commonScript = """
    -- 两组 bounds 是否足够接近：终端按字符网格取整，宽高会有几像素误差，需要容差
    on nearBounds(a, b, tol)
        repeat with i from 1 to 4
            if ((item i of a) - (item i of b)) > tol then return false
            if ((item i of b) - (item i of a)) > tol then return false
        end repeat
        return true
    end nearBounds

    on run argv
        set targetDir to item 1 of argv
        set geoText to item 2 of argv
        set direction to item 3 of argv
        set commandLine to item 4 of argv

        -- 解析各屏可用区域；用 text items 而非 words，否则负坐标的减号会被吃掉
        set oldDelims to AppleScript's text item delimiters
        set AppleScript's text item delimiters to " "
        set screenList to {}
        repeat with para in paragraphs of geoText
            set fields to text items of (para as text)
            if (count of fields) is 4 then
                set end of screenList to {(item 1 of fields) as integer, (item 2 of fields) as integer, ¬
                    (item 3 of fields) as integer, (item 4 of fields) as integer}
            end if
        end repeat
        set AppleScript's text item delimiters to oldDelims
        if (count of screenList) is 0 then error "取不到屏幕可用区域"

        tell application id "com.apple.finder"
            -- 按目录找出触发本次操作的窗口；POSIX path 带尾部斜杠，两种写法都比一遍
            set finderId to missing value
            repeat with i from 1 to (count of Finder windows)
                try
                    set p to POSIX path of (target of Finder window i as alias)
                    if p is targetDir or p is (targetDir & "/") then
                        set finderId to id of Finder window i
                        exit repeat
                    end if
                end try
            end repeat
            if finderId is missing value then
                set finderId to id of (make new Finder window to (POSIX file targetDir as alias))
            end if
            -- 用窗口 id 引用：按序号引用在调整层级后会指向别的窗口
            set finderWindow to Finder window id finderId
            set index of finderWindow to 1
            set fb to bounds of finderWindow
        end tell

        set cx to ((item 1 of fb) + (item 3 of fb)) / 2
        set cy to ((item 2 of fb) + (item 4 of fb)) / 2
        set scr to item 1 of screenList
        repeat with s in screenList
            set scrLeft to item 1 of s
            set scrTop to item 2 of s
            if cx >= scrLeft and cx < (scrLeft + (item 3 of s)) and cy >= scrTop and cy < (scrTop + (item 4 of s)) then
                set scr to contents of s
                exit repeat
            end if
        end repeat
        set L to item 1 of scr
        set T to item 2 of scr
        set W to item 3 of scr
        set H to item 4 of scr

        -- vertical：上下分屏，Finder 在上；horizontal：左右分屏，Finder 在左
        if direction is "horizontal" then
            set halfW to W div 2
            set finderBounds to {L, T, L + halfW, T + H}
            set termBounds to {L + halfW, T, L + W, T + H}
        else
            set halfH to H div 2
            set finderBounds to {L, T, L + W, T + halfH}
            set termBounds to {L, T + halfH, L + W, T + H}
        end if

        tell application id "com.apple.finder"
            set bounds of finderWindow to finderBounds
        end tell
    """

    /// 终端部分：新开窗口执行命令行、摆到另一半、再激活
    private static func terminalScript(for app: TerminalApp) -> String {
        switch app {
        case .terminal:
            // 终端未运行时启动会自动开一个窗口，直接在该窗口执行，避免多出一个空窗口
            return """
                set wasRunning to application id "com.apple.Terminal" is running
                tell application id "com.apple.Terminal"
                    if not wasRunning then
                        repeat 20 times
                            if (count of windows) > 0 then exit repeat
                            delay 0.1
                        end repeat
                    end if
                    if (not wasRunning) and (count of windows) > 0 then
                        do script commandLine in window 1
                    else
                        do script commandLine
                    end if
                    set termWindow to window id (id of front window)
                    repeat 20 times
                        set bounds of termWindow to termBounds
                        delay 0.1
                        if my nearBounds(bounds of termWindow, termBounds, 30) then exit repeat
                    end repeat
                    activate
                end tell
            """

        case .iterm:
            // iTerm 刚启动时等它自动开出的窗口并复用，没有再新建
            return """
                set wasRunning to application id "com.googlecode.iterm2" is running
                tell application id "com.googlecode.iterm2"
                    set termWindow to missing value
                    if not wasRunning then
                        repeat 20 times
                            if (count of windows) > 0 then exit repeat
                            delay 0.1
                        end repeat
                        if (count of windows) > 0 then set termWindow to current window
                    end if
                    if termWindow is missing value then set termWindow to (create window with default profile)
                    tell current session of termWindow to write text commandLine
                    -- 会话初始化完成后 iTerm 会按 profile 再调整一次窗口，必须校验并重设
                    repeat 20 times
                        set bounds of termWindow to termBounds
                        delay 0.1
                        if my nearBounds(bounds of termWindow, termBounds, 30) then exit repeat
                    end repeat
                    activate
                end tell
            """
        }
    }
}
