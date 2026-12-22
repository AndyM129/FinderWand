import Foundation

/// 用户可见偏好的持久化（仅主 App 侧）
///
/// 文件位置：`~/.config/FinderWand/settings.json`，dev 版为 `settings-dev.json`（按 BundleID 区分）。
/// 该目录归 App 所有：偏好与运行日志放这里，插件默认放在独立的 `~/.config/FinderWandPlugins`。
/// 只存用户可见偏好；内部状态、调试开关、AppKit 托管项仍由 UserDefaults 管理。
/// 目录与文件由用户自行决定是否纳入版本管理，App 不初始化 git 仓库。
final class AppSettings {

    static let shared = AppSettings()

    /// 菜单栏「终端应用」旧偏好的 UserDefaults 键，仅在首次生成配置文件时迁移一次
    private static let legacyTerminalKey = "FWTerminalApp"

    /// 插件目录默认值（以 `~` 字面值写入 JSON，便于查看与手改）
    static let defaultPluginsDirectoryValue = "~/.config/FinderWandPlugins"
    static let defaultLogRetentionDays = 7
    static let defaultLogSegmentBytes = 1024 * 1024
    static let logRetentionDayOptions = [3, 7, 14, 30]
    static let logSegmentByteOptions = [512 * 1024, 1024 * 1024, 5 * 1024 * 1024, 10 * 1024 * 1024]
    static let updateCheckDayOptions = [1, 3, 7, 15]

    /// App 配置目录：真实 home 下的 `~/.config/FinderWand`
    static let configDirectory: URL = URL(fileURLWithPath: FWIPC.realHomeDirectory, isDirectory: true)
        .appendingPathComponent(".config/FinderWand", isDirectory: true)

    /// 配置文件：dev 版与正式版分开，避免两份设置互相覆盖
    static let fileURL: URL = {
        let identifier = Bundle.main.bundleIdentifier ?? ""
        let name = identifier.contains(".dev.") ? "settings-dev.json" : "settings.json"
        return configDirectory.appendingPathComponent(name)
    }()

    /// 默认插件目录（不随配置变化，用于非法配置回退）
    static var defaultPluginsDirectory: URL {
        resolveDirectory(defaultPluginsDirectoryValue) ?? configDirectory
    }

    /// 串行队列保护内存副本，写入为原子写，避免并发动作互相覆盖
    private let queue = DispatchQueue(label: "io.github.andym129.finder-wand.settings")
    private var values: [String: Any]
    let effectivePluginsDirectory: URL
    let effectiveToolbarDirectory: URL

    private init() {
        let existed = FileManager.default.fileExists(atPath: AppSettings.fileURL.path)
        var loaded = AppSettings.read() ?? [:]

        // 首次启动时补齐字段并迁移旧偏好；文件已存在则保留用户手改内容（含未知字段）
        if !existed {
            if loaded["terminalApp"] == nil {
                loaded["terminalApp"] = UserDefaults.standard.string(forKey: AppSettings.legacyTerminalKey) ?? "terminal"
            }
            if loaded["pluginsDirectory"] == nil {
                loaded["pluginsDirectory"] = AppSettings.defaultPluginsDirectoryValue
            }
            AppSettings.write(loaded)
        }

        values = loaded
        let plugins = Self.pluginsDirectory(in: loaded)
        effectivePluginsDirectory = plugins
        effectiveToolbarDirectory = Self.toolbarDirectory(in: loaded, pluginsDirectory: plugins)
    }

    /// 终端 App 标识（对应终端驱动注册表的 id）；字段缺失或类型异常时回退系统「终端」
    var terminalAppID: String {
        snapshot()["terminalApp"] as? String ?? "terminal"
    }

    @discardableResult
    func setTerminalAppID(_ id: String) -> Bool {
        set("terminalApp", id)
    }

    /// 当前插件目录：解析 `~` 与绝对路径，非法或缺失时回退默认目录
    var pluginsDirectory: URL {
        Self.pluginsDirectory(in: snapshot())
    }

    private static func pluginsDirectory(in values: [String: Any]) -> URL {
        guard let raw = values["pluginsDirectory"] as? String,
              let url = AppSettings.resolveDirectory(raw)
        else { return AppSettings.defaultPluginsDirectory }

        return url
    }

    /// 设置插件目录，仅接受 `~` 开头或绝对路径；返回是否被接受
    @discardableResult
    func setPluginsDirectory(_ raw: String) -> Bool {
        guard AppSettings.resolveDirectory(raw) != nil else { return false }
        return set("pluginsDirectory", raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 右键菜单中插件一级菜单的排列顺序，仅记录插件 id。
    /// 未写入配置的插件由插件列表按 id 升序追加到末尾。
    var contextMenuPluginOrder: [String] {
        let raw = snapshot()["contextMenuPluginOrder"] as? [String] ?? []
        var seen = Set<String>()
        return raw.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// 保存右键菜单插件顺序；调用方应只传入当前已安装的插件 id。
    @discardableResult
    func setContextMenuPluginOrder(_ order: [String]) -> Bool {
        var seen = Set<String>()
        let normalized = order.filter { !$0.isEmpty && seen.insert($0).inserted }
        return set("contextMenuPluginOrder", normalized)
    }

    var toolbarDirectory: URL {
        let values = snapshot()
        return Self.toolbarDirectory(in: values, pluginsDirectory: Self.pluginsDirectory(in: values))
    }

    static func toolbarDirectory(in values: [String: Any], pluginsDirectory: URL) -> URL {
        if let raw = values["toolbarAppsDirectory"] as? String, let url = resolveDirectory(raw) {
            return url
        }
        return pluginsDirectory.appendingPathComponent(".ToolbarApps", isDirectory: true)
    }

    @discardableResult
    func setToolbarDirectory(_ directory: URL?) -> Bool {
        set("toolbarAppsDirectory", directory.map { $0.path as Any } ?? NSNull())
    }

    var logRetentionDays: Int {
        AppSettings.allowed(snapshot()["logRetentionDays"] as? Int,
                            options: AppSettings.logRetentionDayOptions,
                            fallback: AppSettings.defaultLogRetentionDays)
    }

    @discardableResult
    func setLogRetentionDays(_ days: Int) -> Bool {
        guard AppSettings.logRetentionDayOptions.contains(days) else { return false }
        return set("logRetentionDays", days)
    }

    var logSegmentBytes: Int {
        AppSettings.allowed(snapshot()["logSegmentBytes"] as? Int,
                            options: AppSettings.logSegmentByteOptions,
                            fallback: AppSettings.defaultLogSegmentBytes)
    }

    @discardableResult
    func setLogSegmentBytes(_ bytes: Int) -> Bool {
        guard AppSettings.logSegmentByteOptions.contains(bytes) else { return false }
        return set("logSegmentBytes", bytes)
    }

    var automaticUpdateChecks: Bool {
        snapshot()["automaticUpdateChecks"] as? Bool ?? true
    }

    @discardableResult
    func setAutomaticUpdateChecks(_ enabled: Bool) -> Bool {
        set("automaticUpdateChecks", enabled)
    }

    var updateCheckIntervalDays: Int {
        AppSettings.allowed(snapshot()["updateCheckIntervalDays"] as? Int,
                            options: AppSettings.updateCheckDayOptions,
                            fallback: 1)
    }

    @discardableResult
    func setUpdateCheckIntervalDays(_ days: Int) -> Bool {
        guard AppSettings.updateCheckDayOptions.contains(days) else { return false }
        return set("updateCheckIntervalDays", days)
    }

    var receivePreviewUpdates: Bool {
        snapshot()["receivePreviewUpdates"] as? Bool ?? false
    }

    @discardableResult
    func setReceivePreviewUpdates(_ enabled: Bool) -> Bool {
        set("receivePreviewUpdates", enabled)
    }

    /// 发现更新后自动下载并安装；默认开启
    var autoInstallUpdates: Bool {
        snapshot()["autoInstallUpdates"] as? Bool ?? true
    }

    @discardableResult
    func setAutoInstallUpdates(_ enabled: Bool) -> Bool {
        set("autoInstallUpdates", enabled)
    }

    /// 用户选择「跳过这个版本」的版本号；自动检查时不再提醒该版本
    var skippedUpdateVersion: String? {
        snapshot()["skippedUpdateVersion"] as? String
    }

    @discardableResult
    func setSkippedUpdateVersion(_ version: String?) -> Bool {
        set("skippedUpdateVersion", version.map { $0 as Any } ?? NSNull())
    }

    @discardableResult
    func resetUserSettings() -> Bool {
        let defaults: [String: Any] = [
            "terminalApp": "terminal",
            "pluginsDirectory": AppSettings.defaultPluginsDirectoryValue,
            "toolbarAppsDirectory": NSNull(),
            "contextMenuPluginOrder": NSNull(),
            "logRetentionDays": AppSettings.defaultLogRetentionDays,
            "logSegmentBytes": AppSettings.defaultLogSegmentBytes,
            "automaticUpdateChecks": true,
            "updateCheckIntervalDays": 1,
            "receivePreviewUpdates": false,
            "autoInstallUpdates": true,
            "skippedUpdateVersion": NSNull()
        ]
        return update(defaults)
    }

    private static func allowed(_ value: Int?, options: [Int], fallback: Int) -> Int {
        guard let value, options.contains(value) else { return fallback }
        return value
    }

    /// 把配置中的路径展开为绝对 URL；只接受 `~`、`~/...` 与绝对路径，相对路径视为非法
    static func resolveDirectory(_ raw: String) -> URL? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let expanded: String
        if value == "~" {
            expanded = FWIPC.realHomeDirectory
        } else if value.hasPrefix("~/") {
            expanded = FWIPC.realHomeDirectory + "/" + value.dropFirst(2)
        } else if value.hasPrefix("/") {
            expanded = value
        } else {
            return nil
        }

        return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
    }

    // MARK: - 读写

    private func snapshot() -> [String: Any] {
        queue.sync { values }
    }

    @discardableResult
    private func set(_ key: String, _ value: Any?) -> Bool {
        update([key: value as Any])
    }

    @discardableResult
    private func update(_ changes: [String: Any]) -> Bool {
        queue.sync {
            var copy = values
            for (key, value) in changes {
                if value is NSNull {
                    copy.removeValue(forKey: key)
                } else {
                    copy[key] = value
                }
            }
            guard AppSettings.write(copy) else { return false }
            values = copy
            return true
        }
    }

    /// 读取失败（缺文件、损坏、根节点非对象）一律返回 nil，回退默认值，不阻塞启动
    private static func read() -> [String: Any]? {
        guard let data = try? Data(contentsOf: fileURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        return object
    }

    /// 原子写；保留 JSON 中的未知字段，便于用户手动扩展设置
    @discardableResult
    private static func write(_ values: [String: Any]) -> Bool {
        guard JSONSerialization.isValidJSONObject(values),
              let data = try? JSONSerialization.data(withJSONObject: values,
                                                    options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return false }

        do {
            try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            NSLog("写入偏好设置失败: \(error.localizedDescription)")
            return false
        }
    }
}
