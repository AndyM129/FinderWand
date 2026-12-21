import Foundation

/// 终端一次性执行脚本的生成与回收
///
/// 终端会话不再接收「模拟键入」的命令行，而是直接执行这个文件：
/// `cd`、`FW_*` 赋值与真实命令都写在脚本内部，屏幕上不会出现这些文本。
/// 脚本末尾自删并 `exec` 一个交互式登录 shell，命令结束后窗口不关闭、用户可继续输入。
enum TerminalLaunchScript {

    /// 专用临时子目录（主 App 与终端都是非沙箱进程，可正常读写）
    static let directory: URL = FileManager.default.temporaryDirectory
        .appendingPathComponent("FinderWandTerminal", isDirectory: true)

    /// 残留超过该时长的脚本在下次生成时清理（终端没起来、崩溃等极端情况）
    private static let staleInterval: TimeInterval = 600

    /// 组装脚本内容（纯函数，便于断言测试）
    ///
    /// 契约 v2：把 `FWContextFile.environment(...)` 的全部便利视图 export 给命令进程，
    /// 与后台执行路径完全一致；上下文文件由脚本在结束时删除（主 App 的 stale 清理兜底）；
    /// 交互式 shell 启动前 unset 这些键，避免污染用户终端环境。
    static func contents(path: String,
                         args: [String],
                         environment: [String: String],
                         currentDir: String,
                         contextFile: String?) -> String {
        var lines = ["#!/bin/zsh"]

        if !currentDir.isEmpty {
            lines.append("cd \(shellQuote(currentDir)) || true")
        }

        for key in environment.keys.sorted() {
            lines.append("export \(key)=\(shellQuote(environment[key] ?? ""))")
        }

        if !path.isEmpty {
            lines.append(([path] + args).map(shellQuote).joined(separator: " "))
        }

        lines.append("rm -f -- \"$0\"")
        if let contextFile, !contextFile.isEmpty {
            lines.append("rm -f -- \(shellQuote(contextFile))")
        }
        if !environment.isEmpty {
            lines.append("unset \(FWContextFile.EnvKey.all.joined(separator: " "))")
        }
        lines.append("exec \"${SHELL:-/bin/zsh}\" -l")
        return lines.joined(separator: "\n") + "\n"
    }

    /// 写入一次性脚本并返回 URL；文件名随机，权限 0700
    static func make(path: String,
                     args: [String],
                     environment: [String: String],
                     currentDir: String,
                     contextFile: String?) throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        cleanupStale()

        let url = directory.appendingPathComponent("fw-\(UUID().uuidString).command")
        try contents(path: path, args: args, environment: environment,
                     currentDir: currentDir, contextFile: contextFile)
            .write(to: url, atomically: true, encoding: .utf8)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    /// 清理超时残留；其余由系统临时目录周期性回收
    static func cleanupStale() {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory,
                                                       includingPropertiesForKeys: [.creationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-staleInterval)

        for file in files where file.pathExtension == "command" {
            let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if created < cutoff { try? manager.removeItem(at: file) }
        }
    }

    /// shell 单引号安全转义
    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
