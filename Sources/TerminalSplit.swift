import AppKit

/// 终端驱动只负责新建窗口和应用宿主计算的坐标。
enum TerminalSplit {
    static func appleScript(for driver: TerminalDriver) -> String {
        commonScript + "\n" + driver.splitScript() + "\nend run\n"
    }

    static func boundsArguments(_ frame: CGRect) -> [String] {
        [frame.minX, frame.minY, frame.maxX, frame.maxY].map { String(Int($0.rounded())) }
    }

    private static let commonScript = """
    on nearBounds(a, b, tol)
        repeat with i from 1 to 4
            if ((item i of a) - (item i of b)) > tol then return false
            if ((item i of b) - (item i of a)) > tol then return false
        end repeat
        return true
    end nearBounds

    on run argv
        set scriptPath to item 1 of argv
        set termBounds to {}
        if (count of argv) is 5 then
            set termBounds to {(item 2 of argv) as integer, (item 3 of argv) as integer, ¬
                (item 4 of argv) as integer, (item 5 of argv) as integer}
        end if
    """
}
