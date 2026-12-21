import Foundation

/// 插件元信息（解析自 `main.sh` 头部紧跟 shebang 的 `# --- ... # ---` 注释块）
/// 用于分享、安装、管理时的信息显示与校验。因为是注释，脚本执行时会被 shell 跳过，不影响执行效率。
struct PluginMetadata {

    /// 当前宿主支持的元信息契约版本（DESIGN.md 6.7）
    /// v2 是破坏性重构：未声明或声明为 1 的插件一律明确拒绝，不静默失效
    static let currentSchema = 2

    /// 元信息格式版本；未声明视为 v1
    var schema: Int?

    var isSchemaSupported: Bool { schema == PluginMetadata.currentSchema }

    /// schema ≠ 2 时给出可操作的拒绝提示；支持时返回 nil
    func schemaRejection(pluginID: String) -> String? {
        guard !isSchemaSupported else { return nil }

        let name = title ?? pluginID
        if schema == nil || schema == 1 {
            return "插件「\(name)」使用 v1 契约（schema: 1 或未声明），需升级到 v2：在 main.sh 头部写 schema: 2，并改从 FW_CONTEXT_FILE 读取上下文"
        }
        return "插件「\(name)」声明 schema: \(schema!)，高于当前 FinderWand 支持的 \(PluginMetadata.currentSchema)，请升级 FinderWand 后重试"
    }

    /// 插件唯一标识（安装后即文件夹名）
    var id: String?

    /// 插件标题
    var title: String?

    /// 插件简介
    var pluginDescription: String?

    /// 图标地址（网络图或插件文件夹内相对图）
    var iconUrl: String?

    /// 预览效果图地址（网络图或插件文件夹内相对图）
    var previewUrl: String?

    /// 标签
    var tags: [String] = []

    /// 插件版本
    var version: String?

    /// 作者
    var author: String?

    /// 作者主页
    var authorUrl: String?

    /// 安装该插件所需的最低 App 版本
    var minAppVersion: String?

    /// 启用开关：缺省视为 true，仅显式为 false 时禁用
    var enabled: Bool = true

    /// 构建右键菜单时该插件的超时（秒），缺省用宿主默认值；取值会被限制在 `allowedTimeout` 内
    var timeout: TimeInterval?

    /// 插件可声明的超时范围（秒）
    /// 上限受右键菜单的整体等待时间约束：扩展最多等 `FWIPC.buildTimeout`（2.5s），需留出进程与 IPC 的余量。
    static let allowedTimeout: ClosedRange<TimeInterval> = 0.1 ... 2.0

    /// 使用方式（`entries`），缺省只用于 Finder 右键菜单
    var entries: Set<PluginEntry> = [.contextMenu]

    /// 工具栏按钮图标（`toolbarIcon`）：插件文件夹内的相对图片路径，或 `sf:<SF Symbol 名>`；
    /// 按模板图片渲染（只取形状，按明暗模式着色），缺省用默认图标
    var toolbarIcon: String?

    /// 插件声明需要的系统权限（`permissions`），如 `accessibility`、`automation:finder`。
    /// 仅为插件自述，不能证明脚本实际访问范围；宿主展示时须提示这一点。
    var permissions: [String] = []
}

/// 插件可声明的权限及其展示文案；未识别的取值按原文展示
enum PluginPermission {
    static func displayName(_ raw: String) -> String {
        let key = raw.lowercased()
        switch key {
        case "accessibility": return "辅助功能"
        case "inputmonitoring": return "输入监控"
        case "fulldiskaccess": return "完全磁盘访问"
        case "notifications": return "通知"
        default:
            if key.hasPrefix("automation:") {
                let target = raw.dropFirst("automation:".count)
                let names = ["finder": "访达", "terminal": "终端", "iterm": "iTerm"]
                return "自动化（\(names[target.lowercased()] ?? String(target))）"
            }
            return raw
        }
    }
}

/// 插件的使用方式（元信息 `entries`），可多选
enum PluginEntry: String, CaseIterable {
    /// Finder 右键菜单
    case contextMenu
    /// Finder 工具栏按钮
    case toolbar
}

/// 插件元信息解析与缓存
/// 解析策略：只读文件头文本、受限 `key: value` 子集、读到闭合 `# ---` 即停，绝不执行脚本。
/// 缓存策略：按「路径 + mtime」缓存，文件未变直接命中，避免每次右键重复解析。
enum PluginMetadataStore {

    private struct CacheEntry {
        let modificationDate: Date
        let metadata: PluginMetadata
    }

    private static var cache: [String: CacheEntry] = [:]
    private static let lock = NSLock()

    /// 获取入口脚本（main.sh）的元信息，按 mtime 命中缓存
    static func metadata(forEntry entryURL: URL) -> PluginMetadata {
        let path = entryURL.path
        let modificationDate = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date

        lock.lock()
        if let cached = cache[path], let mtime = modificationDate, cached.modificationDate == mtime {
            lock.unlock()
            return cached.metadata
        }
        lock.unlock()

        let parsed = parse(entryURL: entryURL)

        if let mtime = modificationDate {
            lock.lock()
            cache[path] = CacheEntry(modificationDate: mtime, metadata: parsed)
            lock.unlock()
        }

        return parsed
    }

    /// 从文件头解析元信息（无块或无法读取时返回默认值）
    static func parse(entryURL: URL) -> PluginMetadata {
        var metadata = PluginMetadata()

        guard let content = try? String(contentsOf: entryURL, encoding: .utf8) else {
            return metadata
        }

        var insideBlock = false
        for rawLine in content.components(separatedBy: "\n") {
            // 跳过 shebang
            if rawLine.hasPrefix("#!") { continue }

            // 只认注释行；块内遇到非注释行视为块结束（容错）
            guard let comment = strippedCommentLine(rawLine) else {
                if insideBlock { break }

                continue
            }

            // 边界标记 `# ---`
            if comment == "---" {
                if insideBlock { break }

                insideBlock = true
                continue
            }

            guard insideBlock else { continue }

            apply(commentLine: comment, to: &metadata)
        }

        return metadata
    }

    /// 去掉行首 `#` 与随后的空白，非注释行返回 nil
    private static func strippedCommentLine(_ line: String) -> String? {
        let trimmedLeading = line.drop { $0 == " " || $0 == "\t" }
        guard trimmedLeading.first == "#" else { return nil }

        var rest = trimmedLeading.dropFirst()
        while rest.first == " " || rest.first == "\t" { rest = rest.dropFirst() }

        return String(rest).trimmingCharacters(in: .whitespaces)
    }

    /// 写入插件的 `enabled` 开关（仅改动元信息块内的 `enabled` 行，尽量保留文件其余内容）
    /// 处理三种情形：块内已有 enabled 行则改值；块内无该行则在闭合 `# ---` 前插入；无块则在 shebang 后插入最小块。
    /// 返回是否写入成功。
    @discardableResult
    static func setEnabled(_ enabled: Bool, forEntry entryURL: URL) -> Bool {
        guard let content = try? String(contentsOf: entryURL, encoding: .utf8) else { return false }

        var lines = content.components(separatedBy: "\n")
        let value = enabled ? "true" : "false"

        var blockStart: Int?
        var blockEnd: Int?
        var enabledLineIndex: Int?
        var insideBlock = false

        for (index, rawLine) in lines.enumerated() {
            if rawLine.hasPrefix("#!") { continue }

            guard let comment = strippedCommentLine(rawLine) else {
                if insideBlock { break }

                continue
            }

            if comment == "---" {
                if insideBlock {
                    blockEnd = index
                    break
                }

                insideBlock = true
                blockStart = index
                continue
            }

            if insideBlock, let colon = comment.firstIndex(of: ":") {
                let key = String(comment[..<colon]).trimmingCharacters(in: .whitespaces)
                if key == "enabled" { enabledLineIndex = index }
            }
        }

        if let line = enabledLineIndex {
            lines[line] = "# enabled: \(value)"
        } else if let end = blockEnd {
            lines.insert("# enabled: \(value)", at: end)
        } else if blockStart == nil {
            let insertAt = (lines.first?.hasPrefix("#!") ?? false) ? 1 : 0
            lines.insert(contentsOf: ["# ---", "# enabled: \(value)", "# ---"], at: insertAt)
        } else {
            // 块已开始但未找到闭合（异常文件），不冒险改写
            return false
        }

        do {
            try lines.joined(separator: "\n").write(to: entryURL, atomically: true, encoding: .utf8)
        } catch {
            NSLog("写入插件 enabled 失败: \(error.localizedDescription)")
            return false
        }

        invalidateCache(path: entryURL.path)
        return true
    }

    /// 使某个入口脚本的元信息缓存失效
    static func invalidateCache(path: String) {
        lock.lock()
        cache.removeValue(forKey: path)
        lock.unlock()
    }

    /// 按原文顺序读取元信息块中的全部 `key: value`，包括宿主未识别的键。只读文本，不执行脚本。
    static func rawEntries(forEntry entryURL: URL) -> [(key: String, value: String)] {
        guard let content = try? String(contentsOf: entryURL, encoding: .utf8) else { return [] }

        var entries: [(key: String, value: String)] = []
        var insideBlock = false
        for rawLine in content.components(separatedBy: "\n") {
            if rawLine.hasPrefix("#!") { continue }
            guard let comment = strippedCommentLine(rawLine) else {
                if insideBlock { break }
                continue
            }
            if comment == "---" {
                if insideBlock { break }
                insideBlock = true
                continue
            }
            guard insideBlock, let colon = comment.firstIndex(of: ":") else { continue }
            let key = String(comment[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(comment[comment.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { entries.append((key, value)) }
        }
        return entries
    }

    /// 内联数组值（`[a, b]`）拆分为元素，供详情页以标签展示
    static func arrayItems(_ value: String) -> [String]? {
        guard value.hasPrefix("["), value.hasSuffix("]") else { return nil }
        return parseTags(value)
    }

    /// 解析一行 `key: value` 并写入元信息
    private static func apply(commentLine: String, to metadata: inout PluginMetadata) {
        guard let colon = commentLine.firstIndex(of: ":") else { return }

        let key = String(commentLine[..<colon]).trimmingCharacters(in: .whitespaces)
        let value = String(commentLine[commentLine.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        if key.isEmpty || value.isEmpty { return }

        switch key {
        case "schema": metadata.schema = Int(value)
        case "id": metadata.id = value
        case "title": metadata.title = value
        case "description": metadata.pluginDescription = value
        case "iconUrl": metadata.iconUrl = value
        case "previewUrl": metadata.previewUrl = value
        case "tags": metadata.tags = parseTags(value)
        case "version": metadata.version = value
        case "author": metadata.author = value
        case "authorUrl": metadata.authorUrl = value
        case "minAppVersion": metadata.minAppVersion = value
        case "enabled": metadata.enabled = (value.lowercased() != "false")
        case "timeout":
            if let seconds = TimeInterval(value), seconds > 0 {
                metadata.timeout = min(max(seconds, PluginMetadata.allowedTimeout.lowerBound),
                                       PluginMetadata.allowedTimeout.upperBound)
            }
        case "entries":
            // 只认已知取值（不区分大小写）；一个都不认识时保持缺省，避免插件因笔误从右键菜单消失
            let known = parseTags(value).compactMap { raw in
                PluginEntry.allCases.first { $0.rawValue.lowercased() == raw.lowercased() }
            }
            if !known.isEmpty { metadata.entries = Set(known) }
        case "toolbarIcon": metadata.toolbarIcon = value
        case "permissions": metadata.permissions = parseTags(value)
        default: break // 未知 key 忽略，保证向后兼容
        }
    }

    /// 解析内联数组 `[a, b, c]`，逗号切分去空格；不支持嵌套与带逗号的引号值
    private static func parseTags(_ value: String) -> [String] {
        var inner = value
        if inner.hasPrefix("[") { inner = String(inner.dropFirst()) }
        if inner.hasSuffix("]") { inner = String(inner.dropLast()) }

        return inner
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
