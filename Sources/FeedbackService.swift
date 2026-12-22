import AppKit

/// 意见与问题反馈：通过系统邮件客户端发送，问题反馈附带本机的崩溃与卡顿记录压缩包。
/// 系统邮件服务只能请求打开草稿，无法确认邮件已发送。
enum FeedbackService {
    static let address = "andym129_hello@163.com"

    private static let reportedUntilKey = "FWFeedbackReportedUntil"

    /// 系统崩溃与卡顿报告目录（`.ips`）中属于本 App 的记录
    struct Report {
        let url: URL
        let date: Date
        var isHang: Bool { url.lastPathComponent.contains(".hang") || url.lastPathComponent.contains("spin") }
    }

    static func reports() -> [Report] {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
        let executable = (Bundle.main.object(forInfoDictionaryKey: "CFBundleExecutable") as? String) ?? "FinderWand"
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                  includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.compactMap { url in
            let name = url.lastPathComponent
            guard name.hasPrefix(executable + "-") || name.hasPrefix(executable + "_") else { return nil }
            guard ["ips", "crash", "hang", "spin", "diag"].contains(url.pathExtension) else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return Report(url: url, date: date)
        }
        .sorted { $0.date > $1.date }
    }

    /// 兼容此前记录的反馈时间。打开新草稿不推进该标记。
    static func unreportedReports() -> [Report] {
        let until = UserDefaults.standard.object(forKey: reportedUntilKey) as? Date ?? .distantPast
        return reports().filter { $0.date > until }
    }

    /// 意见反馈：只带默认内容框架
    static func sendSuggestion() {
        compose(subject: "FinderWand 意见反馈", body: template(kind: "意见反馈", attachmentNote: nil), attachments: [])
    }

    /// 问题反馈：把未反馈的崩溃与卡顿记录压缩为 zip 一并附上；失败时只发正文
    static func sendIssue() {
        let pending = unreportedReports()
        var attachments: [URL] = []
        var note: String?
        if !pending.isEmpty, let archive = makeArchive(pending) {
            attachments.append(archive)
            note = "已附带 \(pending.count) 条未反馈的崩溃与卡顿记录。"
        }
        if let archive = attachments.first {
            if compose(subject: "FinderWand 问题反馈", body: template(kind: "问题反馈", attachmentNote: note),
                       attachments: attachments) { return }
            NSWorkspace.shared.activateFileViewerSelecting([archive])
            note = "请从 Finder 手动附加诊断记录压缩包。"
        } else if !pending.isEmpty {
            note = "本次未能生成诊断记录压缩包。"
        }
        compose(subject: "FinderWand 问题反馈", body: template(kind: "问题反馈", attachmentNote: note), attachments: [])
    }

    private static func template(kind: String, attachmentNote: String?) -> String {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #else
        let architecture = "未知"
        #endif
        let revision = AppInfo.gitRevision ?? "未知"
        let buildChanges = AppInfo.hasUncommittedBuildChanges ? "（含未提交改动）" : ""
        var lines = [
            "【\(kind)】",
            "",
            "1. 描述：",
            "",
            "2. 复现步骤（问题反馈时填写）：",
            "",
            "3. 期望结果：",
            "",
            "——",
            "应用版本：FinderWand v\(AppInfo.shortVersion)",
            "构建号：\(AppInfo.buildNumber ?? "未知")",
            "构建渠道：\(AppInfo.channel)",
            "Git SHA：\(revision)\(buildChanges)"
        ]
        if !AppInfo.buildTimestamp.isEmpty { lines.append("构建时间：\(AppInfo.buildTimestamp)") }
        if let tag = AppInfo.releaseTag { lines.append("发布标签：\(tag)") }
        lines.append("macOS：\(os)")
        lines.append("应用进程架构：\(architecture)")
        if let attachmentNote { lines.append(attachmentNote) }
        return lines.joined(separator: "\n")
    }

    /// 用系统分享服务调起默认邮件客户端；没有可用邮件客户端时退回 mailto 链接（不含附件）
    @discardableResult
    private static func compose(subject: String, body: String, attachments: [URL]) -> Bool {
        if let service = NSSharingService(named: .composeEmail) {
            service.recipients = [address]
            service.subject = subject
            let items: [Any] = [body] + attachments
            if service.canPerform(withItems: items) {
                service.perform(withItems: items)
                return true
            }
        }
        guard attachments.isEmpty else { return false }
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        guard let url = components.url else { return false }
        return NSWorkspace.shared.open(url)
    }

    private static func makeArchive(_ reports: [Report]) -> URL? {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderWand-feedback-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("FinderWand-reports", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for report in reports {
                try FileManager.default.copyItem(at: report.url, to: folder.appendingPathComponent(report.url.lastPathComponent))
            }
        } catch {
            return nil
        }
        let archive = root.appendingPathComponent("FinderWand-reports.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--keepParent", folder.path, archive.path]
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        return process.terminationStatus == 0 ? archive : nil
    }
}

/// 完全磁盘访问无公开查询接口：尝试读取受保护目录，读到即视为已授权
enum FullDiskAccess {
    static var isGranted: Bool {
        let probe = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.apple.stocks", isDirectory: true)
        let mail = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mail", isDirectory: true)
        return (try? FileManager.default.contentsOfDirectory(atPath: probe.path)) != nil
            || (try? FileManager.default.contentsOfDirectory(atPath: mail.path)) != nil
    }
}

/// 项目使用的开源组件及许可证
enum OpenSourceLicenses {
    struct Item {
        let name: String
        let license: String
        let url: URL
    }

    static let items: [Item] = [
        Item(name: "swift-markdown", license: "Apache License 2.0",
             url: URL(string: "https://github.com/swiftlang/swift-markdown")!),
        Item(name: "swift-cmark (cmark-gfm)", license: "BSD 2-Clause",
             url: URL(string: "https://github.com/swiftlang/swift-cmark")!)
    ]
}
