import Foundation

/// 契约 v2：结构化上下文的落盘与脚本可见的 `FW_*` 便利视图（DESIGN.md 6.2 / 6.3）
///
/// 结构化信息以 `FW_CONTEXT_FILE` 指向的 JSON 为准；环境变量只是高频标量的便利视图，
/// 不承载数组、可空对象或富化属性。多选一律读 JSON 的 `selected` 数组。
enum FWContextFile {

    /// 当前宿主进程仍在使用的上下文文件。长任务可以超过 staleInterval，
    /// 清理残留时必须排除这些文件，直到调用方明确 remove。
    private static let activeLock = NSLock()
    private static var activePaths: Set<String> = []

    /// 环境变量键（宿主与插件的唯一约定面）
    enum EnvKey {
        static let contextFile = "FW_CONTEXT_FILE"
        static let phase = "FW_PHASE"
        static let entry = "FW_ENTRY"
        static let menuKind = "FW_MENU_KIND"
        static let targetPath = "FW_TARGET_PATH"
        static let targetDir = "FW_TARGET_DIR"
        static let selectedCount = "FW_SELECTED_COUNT"
        static let firstPath = "FW_FIRST_PATH"
        static let requestId = "FW_REQUEST_ID"
        static let pluginID = "FW_PLUGIN_ID"
        static let pluginVersion = "FW_PLUGIN_VERSION"
        static let pluginDir = "FW_PLUGIN_DIR"
        static let appVersion = "FW_APP_VERSION"
        static let appChannel = "FW_APP_CHANNEL"
        static let pluginsDir = "FW_PLUGINS_DIR"
        static let configDir = "FW_CONFIG_DIR"
        static let logPath = "FW_LOG_PATH"
        static let appearance = "FW_APPEARANCE"
        static let optionKey = "FW_OPTION_KEY"
        static let windowDir = "FW_WINDOW_DIR"

        /// 全部键；终端脚本在结束时据此逐个 unset，避免污染交互式 shell
        static let all: [String] = [
            contextFile, phase, entry, menuKind, targetPath, targetDir, selectedCount, firstPath,
            requestId, pluginID, pluginVersion, pluginDir, appVersion, appChannel, pluginsDir,
            configDir, logPath, appearance, optionKey, windowDir
        ]
    }

    /// 上下文文件临时目录（App 配置目录下，0700）
    static let directory: URL = AppSettings.configDirectory
        .appendingPathComponent("contexts", isDirectory: true)

    /// 残留超过该时长的上下文文件在下次生成时清理
    /// 终端脚本被中断、osascript 失败等情况下文件可能来不及自删，由这里兜底
    static let staleInterval: TimeInterval = 600

    /// 便利视图环境变量（纯函数）：可空或缺失字段一律给空串，不省略键
    static func environment(for context: FWContext, file: URL) -> [String: String] {
        let plugin = context.plugin
        let app = context.app
        return [
            EnvKey.contextFile: file.path,
            EnvKey.phase: context.phase,
            EnvKey.entry: context.entry,
            EnvKey.menuKind: context.menuKind,
            EnvKey.targetPath: context.target ?? "",
            EnvKey.targetDir: context.targetDir ?? "",
            EnvKey.selectedCount: String(context.selectedCount),
            EnvKey.firstPath: context.firstPath ?? "",
            EnvKey.requestId: context.requestId,
            EnvKey.pluginID: plugin?.id ?? "",
            EnvKey.pluginVersion: plugin?.version ?? "",
            EnvKey.pluginDir: plugin?.dir ?? "",
            EnvKey.appVersion: app?.version ?? "",
            EnvKey.appChannel: app?.channel ?? "",
            EnvKey.pluginsDir: app?.pluginsDir ?? "",
            EnvKey.configDir: app?.configDir ?? "",
            EnvKey.logPath: app?.logPath ?? "",
            EnvKey.appearance: context.appearance,
            EnvKey.optionKey: context.optionKey ? "true" : "false",
            EnvKey.windowDir: context.windowDir ?? ""
        ]
    }

    /// 写入上下文文件（自动补齐 app 元信息）并返回脚本执行所需的环境载体
    /// - Parameter directory: 仅测试注入；正常调用使用 App 配置目录下的 `contexts/`
    @discardableResult
    static func make(_ context: FWContext, directory: URL? = nil) throws -> FWScriptEnvironment {
        let targetDirectory = directory ?? Self.directory
        let manager = FileManager.default
        try manager.createDirectory(at: targetDirectory,
                                    withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        // createDirectory 对已存在目录不会重新应用 attributes，显式修复权限漂移。
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: targetDirectory.path)
        cleanupStale(in: targetDirectory)

        var enriched = context
        if enriched.app == nil { enriched.app = hostInfo() }

        // requestId 只用于文件名可读性；实际唯一性由 UUID 保证（同一请求会有多个插件上下文）
        let readableID = enriched.requestId
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
        let url = targetDirectory
            .appendingPathComponent("ctx-\(readableID)-\(UUID().uuidString).json")
        do {
            try enriched.jsonData().write(to: url, options: .atomic)
            // 脚本以同一用户运行，只读即可；不写、不执行。目录已先收紧到 0700，
            // 因此原子写入到 chmod 之间也不会被其他本机用户读取。
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            try? manager.removeItem(at: url)
            throw error
        }
        markActive(url)

        return FWScriptEnvironment(context: enriched, fileURL: url)
    }

    static func remove(_ url: URL) {
        markInactive(url)
        try? FileManager.default.removeItem(at: url)
    }

    /// App 启动与每次生成时清一遍残留；正常情况由调用方或终端脚本主动删除
    @discardableResult
    static func cleanupStale(in directory: URL? = nil) -> Int {
        let targetDirectory = directory ?? Self.directory
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: targetDirectory,
                                                       includingPropertiesForKeys: [.creationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-staleInterval)
        let active = activePathSnapshot(fileManager: manager)
        var removed = 0

        for file in files where file.pathExtension == "json" && !active.contains(activeKey(file)) {
            let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if created < cutoff {
                try? manager.removeItem(at: file)
                removed += 1
            }
        }
        return removed
    }

    private static func markActive(_ url: URL) {
        activeLock.lock()
        activePaths.insert(activeKey(url))
        activeLock.unlock()
    }

    private static func markInactive(_ url: URL) {
        activeLock.lock()
        activePaths.remove(activeKey(url))
        activeLock.unlock()
    }

    /// 同时清掉已被终端脚本自行删除的登记项，避免进程内集合长期增长。
    private static func activePathSnapshot(fileManager: FileManager) -> Set<String> {
        activeLock.lock()
        activePaths = activePaths.filter { fileManager.fileExists(atPath: $0) }
        let snapshot = activePaths
        activeLock.unlock()
        return snapshot
    }

    /// `/var` 与 `/private/var` 等同一路径可能有不同文本形式，登记与扫描统一规范化。
    private static func activeKey(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// app 元信息层：来自 Info.plist 与用户偏好，零采集成本
    private static func hostInfo() -> FWContext.HostInfo {
        FWContext.HostInfo(
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0",
            channel: Bundle.main.object(forInfoDictionaryKey: "FWBuildChannel") as? String ?? "dev",
            configDir: AppSettings.configDirectory.path,
            pluginsDir: AppSettings.shared.effectivePluginsDirectory.path,
            logPath: AppSettings.configDirectory.appendingPathComponent("logs", isDirectory: true).path
        )
    }
}

/// 一次脚本执行的上下文载体：结构化 JSON 文件 + 环境变量便利视图
struct FWScriptEnvironment {
    let context: FWContext
    let fileURL: URL

    /// 注入给脚本进程的 `FW_*` 变量
    var environment: [String: String] {
        FWContextFile.environment(for: context, file: fileURL)
    }

    /// 工作目录，绝不为空串
    var cwd: String { context.cwd }
}
