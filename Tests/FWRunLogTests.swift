import XCTest

/// 契约 v2 结构化 JSONL 日志的断言（DESIGN.md 6.6）
final class FWRunLogTests: XCTestCase {

    private var directory: URL!
    private var log: FWRunLog!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fw-log-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        log = FWRunLog(directory: directory)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// 每行一个完整独立 JSON 对象；可用逐行 JSON 解析（等价于 jq -c）
    private func lines(_ file: URL) throws -> [[String: Any]] {
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertFalse(text.contains("\n\n"), "行间不得有空行")
        return try text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.isEmpty }
            .map { line in
                let data = Data(line.utf8)
                return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            }
    }

    private func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func context(_ extra: [String: Any] = [:]) -> FWContext {
        var base: [String: Any] = [
            FWIPC.RequestKey.id: "req-1",
            FWIPC.RequestKey.menuKind: FWIPC.MenuKind.container,
            FWIPC.RequestKey.target: NSNull(),
            FWIPC.RequestKey.selected: ["/Users/a/A/B.txt", "/Users/a/A/中文.txt"],
            FWIPC.RequestKey.phase: FWIPC.Phase.action,
            FWIPC.RequestKey.entry: FWIPC.Entry.contextMenu,
            FWIPC.RequestKey.appearance: "dark"
        ]
        base.merge(extra) { _, new in new }
        var value = FWContext(request: base)!
        value.contextAgeMs = 1234
        return value
    }

    func testSegmentNameAndFirstSegmentURL() {
        XCTAssertEqual(FWRunLog.segmentName(day: "2026-12-16", index: 1), "run-2026-12-16.001.jsonl")
        XCTAssertEqual(FWRunLog.segmentName(day: "2026-12-16", index: 12), "run-2026-12-16.012.jsonl")
        XCTAssertEqual(FWRunLog.parseSegmentName("run-2026-12-16.012.jsonl")?.day, "2026-12-16")
        XCTAssertEqual(FWRunLog.parseSegmentName("run-2026-12-16.012.jsonl")?.index, 12)
        XCTAssertNil(FWRunLog.parseSegmentName("run.log.1"))
        XCTAssertTrue(log.firstSegmentURL().lastPathComponent.hasSuffix(".001.jsonl"))
    }

    func testEachLineIsAnIndependentJSONObject() throws {
        let date = Date()
        log.append(FWRunLogRecord(event: FWRunLogEvent.build, summary: "第一条", context: context()), date: date)
        log.append(FWRunLogRecord(event: FWRunLogEvent.action, summary: "第二条\n含换行", output: "行1\n行2",
                                  context: context()), date: date)

        let first = try XCTUnwrap(files().first)
        XCTAssertEqual(first.lastPathComponent, log.firstSegmentURL().lastPathComponent)
        XCTAssertTrue(first.lastPathComponent.hasSuffix(".001.jsonl"))
        XCTAssertEqual(FWRunLog.parseSegmentName(first.lastPathComponent)?.index, 1)
        let entries = try lines(first)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0]["event"] as? String, "build")
        XCTAssertEqual(entries[1]["summary"] as? String, "第二条\n含换行", "字符串内换行须由 JSON 转义")
        XCTAssertEqual(entries[1]["output"] as? String, "行1\n行2")
        XCTAssertEqual(entries[0]["ts"] as? String, ISO8601DateFormatter().string(from: date))
        XCTAssertEqual(entries[0]["status"] as? Int, 0)
        XCTAssertEqual(entries[0]["truncated"] as? Bool, false)
        XCTAssertEqual(entries[0]["level"] as? String, "info")
    }

    func testContextCarriesOriginalValuesAndFreshness() throws {
        log.append(FWRunLogRecord(event: FWRunLogEvent.action,
                                  summary: "动作",
                                  phase: FWIPC.Phase.action,
                                  requestId: "action-9",
                                  pluginId: "OpenIn",
                                  context: context(),
                                  action: "bash=/bin/ls",
                                  contextAgeMs: 1234,
                                  contextFallback: "snapshot"))

        let entry = try XCTUnwrap(try lines(try XCTUnwrap(files().first)).first)
        let ctx = try XCTUnwrap(entry["context"] as? [String: Any])
        XCTAssertEqual(ctx["menuKind"] as? String, "container")
        // Codable 对可空字段用 encodeIfPresent：target 为 null 时以「字段缺失」表达，jq 取值同为 null
        XCTAssertTrue(ctx["target"] == nil || ctx["target"] is NSNull)
        XCTAssertEqual(ctx["selected"] as? [String], ["/Users/a/A/B.txt", "/Users/a/A/中文.txt"])
        XCTAssertEqual(ctx["contextAgeMs"] as? Int, 1234)
        XCTAssertEqual(entry["contextAgeMs"] as? Int, 1234)
        XCTAssertEqual(entry["contextFallback"] as? String, "snapshot")
        XCTAssertEqual(entry["action"] as? String, "bash=/bin/ls")
        XCTAssertEqual(entry["requestId"] as? String, "action-9")
    }

    /// 单条 output 截断到 16 KiB（头尾各约 6 KiB + 省略标记），且仍是一行
    func testSingleOutputTruncationKeepsOneLine() throws {
        let long = String(repeating: "首", count: 4000) + String(repeating: "尾", count: 4000)
        log.append(FWRunLogRecord(event: FWRunLogEvent.failure, summary: "超长输出", output: long))

        let entry = try XCTUnwrap(try lines(try XCTUnwrap(files().first)).first)
        let output = try XCTUnwrap(entry["output"] as? String)
        XCTAssertEqual(entry["truncated"] as? Bool, true)
        XCTAssertLessThanOrEqual(output.utf8.count, FWRunLog.outputLimit)
        XCTAssertTrue(output.contains("已截断"))
        XCTAssertTrue(output.hasPrefix(String(repeating: "首", count: 1)))
        XCTAssertTrue(output.hasSuffix("尾"))

        let clipped = FWRunLog.truncate("短输出")
        XCTAssertFalse(clipped.truncated)
        XCTAssertEqual(clipped.text, "短输出")
    }

    /// 写入前判断「当前段 + 本条 > 上限」即切下一段，不覆盖已有段
    func testSegmentRollingAppendsNewNumberedSegment() throws {
        let small = FWRunLog(directory: directory, segmentBytes: 512)
        for index in 1...6 {
            small.append(FWRunLogRecord(event: FWRunLogEvent.build,
                                        summary: "第 \(index) 条",
                                        output: String(repeating: "数", count: 60)),
                         date: Date())
        }

        let segments = files()
        XCTAssertGreaterThan(segments.count, 1, "应按单文件大小切段")
        for (index, file) in segments.enumerated() {
            XCTAssertEqual(FWRunLog.parseSegmentName(file.lastPathComponent)?.index, index + 1)
        }
        XCTAssertEqual(segments.first?.lastPathComponent, small.firstSegmentURL().lastPathComponent)
        XCTAssertEqual(try segments.flatMap { try lines($0) }.count, 6, "切段不丢日志")
        XCTAssertTrue(segments.allSatisfy { file in
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? Int ?? 0
            return size <= 512 + 256
        }, "单文件不显著超出上限")
    }

    /// 单日段数超阈值：写一条 logCap 并发一次通知，不丢日志
    func testSegmentCapWritesLogCapAndNotifiesOnce() throws {
        var notified: [String] = []
        let log = FWRunLog(directory: directory, segmentBytes: 1, segmentAlertThreshold: 2) { day in
            notified.append(day)
        }
        for _ in 0..<5 {
            log.append(FWRunLogRecord(event: FWRunLogEvent.build, summary: "刷屏"))
        }

        let entries = try files().flatMap { try lines($0) }
        XCTAssertEqual(entries.filter { $0["event"] as? String == FWRunLogEvent.logCap }.count, 1)
        XCTAssertEqual(notified.count, 1)
        XCTAssertEqual(notified.first?.count, 10)
        XCTAssertEqual(entries.filter { $0["event"] as? String == FWRunLogEvent.build }.count, 5,
                       "超限告警不丢日志")
    }

    /// 保留 7 天：删除第 8 天及更早那一整天的全部分段，且不提前删当天日志
    func testRetentionDeletesWholeOlderDays() throws {
        let manager = FileManager.default
        for day in ["2026-12-01", "2026-12-09", "2026-12-10", "2026-12-16"] {
            for index in 1...2 {
                try Data("{}\n".utf8).write(to: log.segmentURL(day: day, index: index))
            }
        }
        try Data("其它文件".utf8).write(to: directory.appendingPathComponent("notes.txt"))

        let date = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16)))
        XCTAssertEqual(log.cleanup(date: date), 4, "12-09 及之前的 2 天 × 2 段全部删除")

        let remaining = Set(files().map(\.lastPathComponent))
        XCTAssertEqual(remaining, ["run-2026-12-10.001.jsonl", "run-2026-12-10.002.jsonl",
                                   "run-2026-12-16.001.jsonl", "run-2026-12-16.002.jsonl", "notes.txt"])
        XCTAssertEqual(manager.fileExists(atPath: directory.appendingPathComponent("notes.txt").path), true)
    }

    /// 写入时也执行保留期清理
    func testAppendAlsoCleansExpiredSegments() throws {
        try Data("{}\n".utf8).write(to: log.segmentURL(day: "2020-01-01", index: 1))
        log.append(FWRunLogRecord(event: FWRunLogEvent.build, summary: "今日"))
        XCTAssertFalse(files().contains { $0.lastPathComponent.contains("2020-01-01") })
        XCTAssertEqual(try lines(try XCTUnwrap(files().first)).count, 1)
    }
}
