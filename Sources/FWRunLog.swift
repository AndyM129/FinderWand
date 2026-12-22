import Foundation

/// 结构化 JSONL 运行日志（DESIGN.md 6.6）
///
/// 每行一个完整、独立的 JSON 对象；整个文件不是单个 JSON 文档，无数组包裹、行间无逗号。
/// 只限制单文件体积，不设单日上限；唯一的总体积约束是保留期。
/// 判定、切段、清理全在调用方（PluginService.logQueue）的串行队列内完成。
enum FWRunLogEvent {
    static let build = "build"
    static let action = "action"
    static let terminal = "terminal"
    static let failure = "failure"
    static let logCap = "logCap"
}

enum FWRunLogLevel {
    static let info = "info"
    static let warn = "warn"
    static let error = "error"
}

/// 一条待写日志（调用方构造，时间戳由 `FWRunLog` 在写入时统一生成）
struct FWRunLogRecord {
    var level: String
    var event: String
    var phase: String?
    var requestId: String?
    var pluginId: String?
    /// 6.2 的结构化上下文，含 menuKind / target / selected 原值
    var context: FWContext?
    var action: String?
    var status: Int32
    var output: String
    var summary: String
    var contextAgeMs: Int?
    var contextFallback: String?

    init(event: String,
         summary: String,
         status: Int32 = 0,
         output: String = "",
         level: String = FWRunLogLevel.info,
         phase: String? = nil,
         requestId: String? = nil,
         pluginId: String? = nil,
         context: FWContext? = nil,
         action: String? = nil,
         contextAgeMs: Int? = nil,
         contextFallback: String? = nil) {
        self.level = level
        self.event = event
        self.phase = phase
        self.requestId = requestId
        self.pluginId = pluginId
        self.context = context
        self.action = action
        self.status = status
        self.output = output
        self.summary = summary
        self.contextAgeMs = contextAgeMs
        self.contextFallback = contextFallback
    }
}

/// 实际落盘的一行 JSON（ts 由写入时刻生成）
private struct FWRunLogLine: Codable {
    let ts: String
    let level: String
    let event: String
    let phase: String?
    let requestId: String?
    let pluginId: String?
    let context: FWContext?
    let action: String?
    let status: Int32
    let output: String
    let truncated: Bool
    let summary: String
    let contextAgeMs: Int?
    let contextFallback: String?
}

final class FWRunLog {

    /// 默认日志目录：App 配置目录下的 `logs/`
    static let defaultDirectory: URL = AppSettings.configDirectory
        .appendingPathComponent("logs", isDirectory: true)

    static let shared = FWRunLog()

    /// 单条 `output` 的硬上限（16 KiB）；头尾各保留约 6 KiB，中间用省略标记
    static let outputLimit = 16 * 1024
    /// 单文件分段上限（1 MiB）
    static let segmentBytes = 1024 * 1024
    /// 按本地日历日保留 7 天
    static let retentionDays = 7
    /// 单日段数超过该阈值时写一条 `logCap` 并发一次通知，不丢日志
    static let segmentAlertThreshold = 100

    /// 当日首段（失败提示项与通知点击打开日志时使用）
    static var currentLogURL: URL { shared.firstSegmentURL() }

    let directory: URL
    /// 单文件上限可注入，便于单测覆盖切段
    private let fixedSegmentBytes: Int?
    private let fixedRetentionDays: Int?
    /// 段数阈值可注入，便于单测覆盖告警
    let segmentAlertThreshold: Int
    /// `logCap` 通知入口；测试注入闭包，宿主注入系统通知
    var onCap: ((String) -> Void)?

    /// 已经告警过的日期，避免同一天反复发通知
    private var alertedDays: Set<String> = []

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    init(directory: URL = FWRunLog.defaultDirectory,
         segmentBytes: Int? = nil,
         retentionDays: Int? = nil,
         segmentAlertThreshold: Int = FWRunLog.segmentAlertThreshold,
         onCap: ((String) -> Void)? = nil) {
        self.directory = directory
        fixedSegmentBytes = segmentBytes
        fixedRetentionDays = retentionDays
        self.segmentAlertThreshold = segmentAlertThreshold
        self.onCap = onCap
    }

    var segmentBytes: Int {
        fixedSegmentBytes ?? AppSettings.shared.logSegmentBytes
    }

    var retentionDays: Int {
        fixedRetentionDays ?? AppSettings.shared.logRetentionDays
    }

    // MARK: - 写入

    /// 追加一条记录；调用方保证串行（PluginService.logQueue）。
    /// 顺序：保留期清理 → 切段判定 → 写行 → 段数异常告警。
    func append(_ record: FWRunLogRecord, date: Date = Date()) {
        cleanup(date: date)
        let day = Self.dayKey(date)
        guard let data = lineData(record, date: date) else { return }

        let index = appendLine(data, day: day)
        guard index > segmentAlertThreshold, !alertedDays.contains(day) else { return }

        alertedDays.insert(day)
        onCap?(day)
        let cap = FWRunLogRecord(event: FWRunLogEvent.logCap,
                                 summary: "当日日志段数超过 \(segmentAlertThreshold)，已记录告警，日志未丢弃",
                                 level: FWRunLogLevel.warn,
                                 phase: record.phase,
                                 requestId: record.requestId)
        if let capData = lineData(cap, date: date) {
            _ = appendLine(capData, day: day)
        }
    }

    /// 写入单行并返回实际使用的段序号；「当前段 + 本条 > 1 MiB」即切下一段，不覆盖已有段
    @discardableResult
    private func appendLine(_ data: Data, day: String) -> Int {
        let segments = daySegments(day)
        var index = segments.last?.index ?? 1
        if let last = segments.last, fileSize(last.url) + data.count > segmentBytes {
            index = last.index + 1
        }

        let url = segmentURL(day: day, index: index)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path),
           let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url, options: .atomic)
        }
        return index
    }

    /// 组装 JSON 行；单条 `output` 超 16 KiB 时截断并置 `truncated=true`
    private func lineData(_ record: FWRunLogRecord, date: Date) -> Data? {
        let clipped = Self.truncate(record.output)
        let line = FWRunLogLine(ts: Self.timestampFormatter.string(from: date),
                                level: record.level,
                                event: record.event,
                                phase: record.phase,
                                requestId: record.requestId,
                                pluginId: record.pluginId,
                                context: record.context,
                                action: record.action,
                                status: record.status,
                                output: clipped.text,
                                truncated: clipped.truncated,
                                summary: record.summary,
                                contextAgeMs: record.contextAgeMs,
                                contextFallback: record.contextFallback)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard var data = try? encoder.encode(line) else { return nil }
        // JSONEncoder 会转义字符串内的换行，因此一行恰好对应一个 JSON 对象
        data.append(0x0A)
        return data
    }

    /// 头尾各约 6 KiB + 省略标记；按 UTF-8 字节裁剪，边界非法字节由 String(decoding:) 兜底
    static func truncate(_ output: String, limit: Int = FWRunLog.outputLimit) -> (text: String, truncated: Bool) {
        guard output.utf8.count > limit else { return (output, false) }

        let keep = (limit - 64) / 2
        let head = String(decoding: output.utf8.prefix(keep), as: UTF8.self)
        let tail = String(decoding: output.utf8.suffix(keep), as: UTF8.self)
        let marker = "\n…[已截断 \(output.utf8.count) 字节，保留首尾各 \(keep) 字节]…\n"
        return (head + marker + tail, true)
    }

    // MARK: - 分段与清理

    /// 段文件名：首段也带零填充序号，字典序等于时间序
    static func segmentName(day: String, index: Int) -> String {
        String(format: "run-%@.%03d.jsonl", day, index)
    }

    func segmentURL(day: String, index: Int) -> URL {
        directory.appendingPathComponent(Self.segmentName(day: day, index: index))
    }

    /// 当日首段：已存在时取序号最小的一段，否则给出 `.001` 的预期路径
    func firstSegmentURL(date: Date = Date()) -> URL {
        let day = Self.dayKey(date)
        return daySegments(day).first?.url ?? segmentURL(day: day, index: 1)
    }

    /// 删除第 8 天及更早那一整天的全部分段；不因体积大而提前删当天日志
    @discardableResult
    func cleanup(date: Date = Date()) -> Int {
        let start = Calendar.current.startOfDay(for: date)
        let earliest = Calendar.current.date(byAdding: .day,
                                             value: -(retentionDays - 1),
                                             to: start) ?? start
        let cutoff = Self.dayKey(earliest)
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory,
                                                       includingPropertiesForKeys: nil)) ?? []
        var removed = 0

        for file in files {
            guard let day = Self.dayInSegmentName(file.lastPathComponent), day < cutoff else { continue }
            try? manager.removeItem(at: file)
            removed += 1
        }
        return removed
    }

    /// 当日分段，按序号升序
    private func daySegments(_ day: String) -> [(index: Int, url: URL)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                   includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url -> (Int, URL)? in
            guard let parsed = Self.parseSegmentName(url.lastPathComponent),
                  parsed.day == day else { return nil }
            return (parsed.index, url)
        }
        .sorted { $0.index < $1.index }
    }

    /// 解析 `run-YYYY-MM-DD.NNN.jsonl`
    static func parseSegmentName(_ name: String) -> (day: String, index: Int)? {
        guard name.hasPrefix("run-"), name.hasSuffix(".jsonl") else { return nil }
        let body = name.dropFirst(4).dropLast(6) // 去掉 ".jsonl"
        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 10, let index = Int(parts[1]) else { return nil }
        return (String(parts[0]), index)
    }

    private static func dayInSegmentName(_ name: String) -> String? {
        parseSegmentName(name)?.day
    }

    private static func dayKey(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    private func fileSize(_ url: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int ?? 0
    }

    func totalSize() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                   includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { Self.parseSegmentName($0.lastPathComponent) != nil }.reduce(0) { $0 + fileSize($1) }
    }

    @discardableResult
    func removeAllSegments() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var removed = 0
        for file in files where Self.parseSegmentName(file.lastPathComponent) != nil {
            if (try? FileManager.default.removeItem(at: file)) != nil { removed += 1 }
        }
        return removed
    }
}
