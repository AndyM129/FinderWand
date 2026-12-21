import AppKit

/// 终端窗口布局（`split=`）：新开终端窗口，与当前目录所在的 Finder 窗口分屏或在该窗口所在屏幕居中显示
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

    /// 生成终端窗口布局 AppleScript：公共部分 + 终端驱动自己的片段
    /// 参数（osascript argv）：1 目标目录、2 屏幕区域（见 `screenGeometry`）、3 布局、4 一次性脚本路径
    /// 新增终端只需实现 `TerminalDriver.splitScript()`，本文件不感知具体终端
    static func appleScript(for driver: TerminalDriver) -> String {
        commonScript + "\n" + driver.splitScript() + "\nend run\n"
    }

    /// 公共部分：解析参数、定位 Finder 窗口、计算窗口区域；分屏时摆放 Finder 窗口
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
        set scriptPath to item 4 of argv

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
            -- 居中终端不应触碰 Finder；找不到目标窗口时只借前台窗口定位当前屏幕。
            if finderId is missing value and direction is "center" then
                set finderId to id of front Finder window
            else if finderId is missing value then
                set finderId to id of (make new Finder window to (POSIX file targetDir as alias))
            end if
            -- 用窗口 id 引用：按序号引用在调整层级后会指向别的窗口
            set finderWindow to Finder window id finderId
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
        -- center：终端在当前屏幕居中，优先取可用高度的 80%，保持 3:2 宽高比
        if direction is "center" then
            set termH to (H * 4) div 5
            set termW to (termH * 3) div 2
            if termW > W then
                set termW to W
                set termH to (termW * 2) div 3
            end if
            set termLeft to L + ((W - termW) div 2)
            set termTop to T + ((H - termH) div 2)
            set termBounds to {termLeft, termTop, termLeft + termW, termTop + termH}
        else if direction is "horizontal" then
            set halfW to W div 2
            set finderBounds to {L, T, L + halfW, T + H}
            set termBounds to {L + halfW, T, L + W, T + H}
        else
            set halfH to H div 2
            set finderBounds to {L, T, L + W, T + halfH}
            set termBounds to {L, T + halfH, L + W, T + H}
        end if

        if direction is not "center" then
            tell application id "com.apple.finder"
                set bounds of finderWindow to finderBounds
            end tell
        end if
    """

}
