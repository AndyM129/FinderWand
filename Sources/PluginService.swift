import Foundation
import AppKit

/// 插件服务（主 App 侧，非沙箱）
/// 两大职责：
///   1. 构建菜单：收到扩展的 build 通知后，遍历插件目录执行每个 `.sh`，解析输出为菜单规格返回给扩展。
///   2. 执行动作：收到扩展的 action 通知后，按 actionId 执行对应命令或打开链接。
final class PluginService {

    static let shared = PluginService()

    let queue = DispatchQueue(label: "io.github.andym129.finder-wand.plugin")

    /// 构建期并行执行各插件的队列
    private let buildRunQueue = DispatchQueue(label: "io.github.andym129.finder-wand.plugin.run",
                                              attributes: .concurrent)

    /// 执行菜单动作的队列：与构建分开，耗时动作不阻塞后续右键菜单的构建
    let actionQueue = DispatchQueue(label: "io.github.andym129.finder-wand.plugin.action",
                                            attributes: .concurrent)

    // 避免 FinderWand 同时打开多个窗口，干扰新窗口识别。
    private let windowActionLock = NSLock()

    /// 串行写 JSONL 日志：切段判定、单条截断、保留期清理都在此队列内完成，避免并发竞态
    private let logQueue = DispatchQueue(label: "io.github.andym129.finder-wand.plugin.log")

    /// 构建期默认的单脚本超时（秒）；插件可用元信息 `timeout` 覆盖
    let scriptTimeout: TimeInterval = 1.5

    /// 构建响应相对扩展等待上限的余量（秒）：到点仍未返回的插件按超时处理
    private let responseMargin: TimeInterval = 0.2

    /// 超时后发 SIGTERM 到强杀之间的宽限时间（秒）
    private let terminateGrace: TimeInterval = 0.2

    /// 脚本退出后等待输出读完的最长时间（秒）
    /// 脚本在后台派生的子进程会继承输出管道，管道迟迟不关闭时不再等待，避免卡住调用方。
    private let outputDrainTimeout: TimeInterval = 0.2

    /// actionId 计数与动作表（只存菜单项规格，不存构建期上下文快照）
    private var nextActionId = 1
    private var actions: [Int: StoredAction] = [:]

    /// 构建期菜单来源表：按 buildRequestId 有界保存，仅在 `contextFallback=snapshot` 分支取用
    private var buildOrigins: [String: FWActionContext.Origin] = [:]

    /// 单个构建期来源表的上限与裁剪后保留数（与动作表同在串行 queue 上读写）
    private let buildOriginLimit = 64
    private let buildOriginKeep = 32

    struct StoredAction {
        let action: PluginAction
        /// 该菜单项所属的构建请求；工具栏入口没有扩展构建请求，为 nil
        let buildRequestId: String?
        /// 构建期插件元信息（含 `FW_PLUGIN_DIR` 的正确来源），不随 `bash=` 命令路径漂移
        let plugin: FWContext.PluginInfo?
        /// 菜单项标题与所属插件名，用于失败通知
        let title: String
        let pluginName: String?
    }

    /// 一次动作执行的完整输入：菜单项规格 + 已解析的动作期上下文（可跨并发队列传递）
    struct ActionInvocation {
        let stored: StoredAction
        let context: FWContext
    }

    /// 开始监听扩展的 Darwin 通知
    func start() {
        // 上次运行残留的上下文文件（终端脚本被中断等）在启动时回收
        FWContextFile.cleanupStale()
        // 启动时执行保留期清理；单日段数异常时只发一次告警，不丢日志
        FWRunLog.shared.onCap = { day in
            UserNotifier.notify(title: "⚠️ FinderWand 日志分段异常",
                                body: "\(day) 日志段数超过 \(FWRunLog.segmentAlertThreshold)，已记录 logCap 事件；日志未丢弃")
        }
        logQueue.async { FWRunLog.shared.cleanup() }

        DarwinObserverRegistry.shared.register(name: FWIPC.darwinBuildName) {
            PluginService.shared.handleBuildNotification()
        }
        DarwinObserverRegistry.shared.register(name: FWIPC.darwinActionName) {
            PluginService.shared.handleActionNotification()
        }
    }

    // MARK: - 容器路径

    /// 扩展容器 Data 目录：由主 App BundleID 推导扩展 BundleID（主 BundleID + ".FinderSync"）
    private var containerData: URL? {
        guard let mainID = Bundle.main.bundleIdentifier else { return nil }

        let extensionID = "\(mainID).FinderSync"
        return URL(fileURLWithPath: FWIPC.realHomeDirectory, isDirectory: true)
            .appendingPathComponent("Library/Containers/\(extensionID)/Data", isDirectory: true)
    }

    // MARK: - 构建菜单

    private func handleBuildNotification() {
        queue.async { [weak self] in
            self?.processBuildRequests()
        }
    }

    private func processBuildRequests() {
        guard let base = containerData else { return }

        let requestsDir = FWIPC.buildRequestsDirectory(containerDataDirectory: base)
        let responsesDir = FWIPC.buildResponsesDirectory(containerDataDirectory: base)
        try? FileManager.default.createDirectory(at: responsesDir, withIntermediateDirectories: true)

        // 新请求优先：连续右键时，Finder 只在等最新的那次
        let files = jsonFiles(in: requestsDir).sorted { $0.created > $1.created }
        for (file, created) in files {
            defer { try? FileManager.default.removeItem(at: file) }

            // 扩展已超时放弃等待的请求，跑插件也无人接收，直接丢弃
            guard Date().timeIntervalSince(created) < FWIPC.buildTimeout else { continue }

            guard
                let data = try? Data(contentsOf: file),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let requestId = object[FWIPC.RequestKey.id] as? String,
                let context = FWContext(request: object)
            else { continue }

            // 记录本次菜单的构建期来源：只在扩展 action 中读不到采集值时作快照兜底，
            // 并据构建时刻计算动作期 contextAgeMs。
            rememberBuildOrigin(FWActionContext.Origin(buildRequestId: requestId,
                                                       context: context,
                                                       builtAt: created))

            // 每次 build 请求写一条请求级日志，把 menuKind / target / selected 原值长期留存，
            // 供 DESIGN.md 6.5 的分栏三 case 实证按 requestId 判读；不依赖插件是否失败。
            // 与插件失败日志的区别：本条 summary 为 "build request"、level 为 info、无 pluginId。
            appendRunLog(FWRunLogRecord(event: FWRunLogEvent.build,
                                        summary: "build request",
                                        phase: FWIPC.Phase.build,
                                        requestId: requestId,
                                        context: context))

            // 契约 v2：结构化上下文由 FWContext 统一承载；脚本读 FW_CONTEXT_FILE，
            // 不再使用位置参数或有损的换行拼接环境变量。
            // 响应须在扩展放弃等待前写出，留出序列化与 IPC 的余量
            let deadline = created.addingTimeInterval(FWIPC.buildTimeout - responseMargin)
            let nodes = buildNodes(context: context, deadline: deadline)
            let items = serialize(nodes, context: context)

            let response: [String: Any] = ["items": items]
            if let data = try? JSONSerialization.data(withJSONObject: response, options: []) {
                // 原子写入：扩展轮询到文件存在即读取，非原子写可能读到半截 JSON 而误判为无响应
                try? data.write(to: responsesDir.appendingPathComponent("\(requestId).json"), options: .atomic)
            }
        }

        removeExpiredResponses(in: responsesDir)
    }

    /// 列出目录下的 .json 文件及其创建时间
    private func jsonFiles(in directory: URL) -> [(url: URL, created: Date)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                 includingPropertiesForKeys: [.creationDateKey])) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .map { url in
                let created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
                return (url, created)
            }
    }

    /// 有界保存构建期来源；只在串行 queue 上调用
    private func rememberBuildOrigin(_ origin: FWActionContext.Origin) {
        buildOrigins[origin.buildRequestId] = origin
        if buildOrigins.count > buildOriginLimit {
            let recent = buildOrigins.values
                .sorted { $0.builtAt > $1.builtAt }
                .prefix(buildOriginKeep)
            buildOrigins = Dictionary(uniqueKeysWithValues: recent.map { ($0.buildRequestId, $0) })
        }
    }

    /// 清理扩展超时后未被取走的响应文件，避免在扩展容器内堆积
    private func removeExpiredResponses(in directory: URL) {
        for (file, created) in jsonFiles(in: directory)
        where Date().timeIntervalSince(created) > FWIPC.buildTimeout * 2 {
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: - 插件枚举

    /// 已安装插件（目录化）
    struct InstalledPlugin {
        /// 插件 id（即文件夹名）
        let id: String
        /// 入口脚本 main.sh
        let entryURL: URL
        /// 插件元信息
        let metadata: PluginMetadata
    }

    /// 枚举已安装插件：列插件目录下含 main.sh 的子文件夹，按 settings.json 中的顺序排序，读元信息（含禁用者）。
    /// 配置中未出现的插件按插件 id 升序追加到末尾，保持旧配置行为稳定。
    func installedPlugins() -> [InstalledPlugin] {
        let directory = AppInfo.pluginDirectory

        let folders = ((try? FileManager.default.contentsOfDirectory(at: directory,
                                                                     includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        let plugins = folders.compactMap { folder -> InstalledPlugin? in
            let entry = folder.appendingPathComponent("main.sh")
            guard FileManager.default.fileExists(atPath: entry.path) else { return nil }

            return InstalledPlugin(id: folder.lastPathComponent,
                                   entryURL: entry,
                                   metadata: PluginMetadataStore.metadata(forEntry: entry))
        }

        return Self.orderedPlugins(plugins, preferredIDs: AppSettings.shared.contextMenuPluginOrder)
    }

    /// 按配置顺序排列插件；配置外插件保持 id 升序并追加到末尾。
    static func orderedPlugins(_ plugins: [InstalledPlugin], preferredIDs: [String]) -> [InstalledPlugin] {
        let byID = Dictionary(uniqueKeysWithValues: plugins.map { ($0.id, $0) })
        let orderedIDs = PluginReorderSession.orderedPluginIDs(Array(byID.keys), preferredIDs: preferredIDs)
        return orderedIDs.compactMap { byID[$0] }
    }

    // MARK: - 构建菜单

    /// 遍历插件目录构建菜单（目录化插件）
    /// 说明：一个插件 = 一个文件夹，文件夹名即插件 id，入口固定 `main.sh`。
    /// 只加载「含 main.sh 的插件文件夹」，顶层散放的 `.sh` 忽略；`enabled=false` 的插件跳过。
    /// 各插件相互独立，改为并行执行以降低 `menu(for:)` 的同步等待时延，结果按配置顺序回填保序。
    /// 到 deadline 仍未返回的插件按超时处理，保证扩展在等待上限内拿到其余插件的菜单。
    private func buildNodes(context: FWContext, deadline: Date) -> [MenuNode] {
        // 仅加载启用、且声明用于右键菜单的插件
        let plugins = installedPlugins().filter { $0.metadata.enabled && $0.metadata.entries.contains(.contextMenu) }

        guard !plugins.isEmpty else { return [] }

        // 每个插件对应一段节点，按下标回填以保序；nil 表示尚未返回
        var perPluginNodes = [[MenuNode]?](repeating: nil, count: plugins.count)
        let lock = NSLock()
        let group = DispatchGroup()

        for (index, plugin) in plugins.enumerated() {
            // 契约 v2：schema ≠ 2 的插件不执行、不静默失效，给出可操作的升级提示项
            if let rejection = plugin.metadata.schemaRejection(pluginID: plugin.id) {
                perPluginNodes[index] = [failureNode(title: "⚠️ \(plugin.id)（需升级到 v2 契约）")]
                appendRunLog(FWRunLogRecord(event: FWRunLogEvent.failure,
                                            summary: "build plugin=\(plugin.id) 契约版本不受支持",
                                            status: -1,
                                            output: rejection,
                                            level: FWRunLogLevel.error,
                                            phase: FWIPC.Phase.build,
                                            requestId: context.requestId,
                                            pluginId: plugin.id,
                                            context: context))
                continue
            }

            group.enter()
            buildRunQueue.async { [weak self] in
                defer { group.leave() }
                guard let self = self else { return }

                let pluginInfo = FWContext.PluginInfo(
                    id: plugin.id,
                    version: plugin.metadata.version,
                    dir: plugin.entryURL.deletingLastPathComponent().path
                )
                var pluginContext = context
                pluginContext.plugin = pluginInfo

                // 每个插件一份上下文文件：元信息层（id / version / dir）因插件而异
                let scriptContext: FWScriptEnvironment
                do {
                    scriptContext = try FWContextFile.make(pluginContext)
                } catch {
                    let nodes = [self.failureNode(title: "⚠️ \(plugin.id)（上下文生成失败）")]
                    self.appendRunLog(FWRunLogRecord(event: FWRunLogEvent.failure,
                                                    summary: "build plugin=\(plugin.id) 上下文生成失败",
                                                    status: -1,
                                                    output: error.localizedDescription,
                                                    level: FWRunLogLevel.error,
                                                    phase: FWIPC.Phase.build,
                                                    requestId: context.requestId,
                                                    pluginId: plugin.id,
                                                    context: pluginContext))
                    lock.lock()
                    perPluginNodes[index] = nodes
                    lock.unlock()
                    return
                }
                defer { FWContextFile.remove(scriptContext.fileURL) }

                // 契约 v2：宿主不注入位置参数，位置参数留给插件自定义用途
                let result = self.run(executable: plugin.entryURL.path,
                                      args: [],
                                      context: scriptContext,
                                      timeout: plugin.metadata.timeout ?? self.scriptTimeout)

                var nodes = PluginOutputParser.parse(result.output)
                self.prepare(nodes,
                             pluginFolder: plugin.entryURL.deletingLastPathComponent(),
                             pluginName: plugin.metadata.title ?? plugin.id,
                             pluginInfo: pluginInfo)

                // 构建期脚本失败/超时：写日志，并注入一个点击可查看日志的提示项（以插件 id 标识）
                if result.timedOut {
                    nodes.append(self.failureNode(title: "⚠️ \(plugin.id)（执行超时）"))
                    self.appendBuildLog(plugin: plugin, pluginContext: pluginContext,
                                        summary: "build plugin=\(plugin.id) 超时",
                                        status: result.status, output: result.output)
                } else if result.status != 0 {
                    nodes.append(self.failureNode(title: "⚠️ \(plugin.id)（执行失败，退出码 \(result.status)）"))
                    self.appendBuildLog(plugin: plugin, pluginContext: pluginContext,
                                        summary: "build plugin=\(plugin.id)",
                                        status: result.status, output: result.output)
                }

                lock.lock()
                perPluginNodes[index] = nodes
                lock.unlock()
            }
        }

        _ = group.wait(wallTimeout: .now() + max(0, deadline.timeIntervalSinceNow))

        lock.lock()
        let snapshot = perPluginNodes
        lock.unlock()

        return snapshot.enumerated().flatMap { index, nodes in
            nodes ?? [failureNode(title: "⚠️ \(plugins[index].id)（执行超时）")]
        }
    }

    /// 构建期失败提示项：点击打开当日日志首段
    func failureNode(title: String) -> MenuNode {
        let logURL = AppInfo.logFileURL
        return MenuNode(title: title, action: .href(logURL.absoluteString))
    }

    /// 补齐节点树的主 App 侧信息：把 `image=` 解析为菜单图片数据（扩展读不到插件目录），
    /// 并记下所属插件名与元信息（动作执行时据此注入 `FW_PLUGIN_*`）
    func prepare(_ nodes: [MenuNode],
                 pluginFolder: URL,
                 pluginName: String,
                 pluginInfo: FWContext.PluginInfo? = nil) {
        for node in nodes {
            node.pluginName = pluginName
            node.pluginInfo = pluginInfo
            if let image = node.image {
                node.imageData = MenuImageEncoder.encode(image, pluginFolder: pluginFolder)
            }
            prepare(node.children, pluginFolder: pluginFolder, pluginName: pluginName, pluginInfo: pluginInfo)
        }
    }

    /// 把节点树序列化为 JSON，并为可执行叶子登记 actionId
    private func serialize(_ nodes: [MenuNode], context: FWContext) -> [[String: Any]] {
        nodes.map { node in
            if node.isSeparator { return ["separator": true] }

            var dict: [String: Any] = ["title": node.title, "enabled": node.enabled]

            if let imageData = node.imageData {
                dict["imageData"] = imageData
            } else if let sfimage = node.sfimage {
                dict["sfimage"] = sfimage
            }

            if !node.children.isEmpty {
                dict["children"] = serialize(node.children, context: context)
            } else if let action = node.action, node.enabled {
                dict["actionId"] = registerAction(StoredAction(action: action,
                                                               buildRequestId: context.requestId,
                                                               plugin: node.pluginInfo,
                                                               title: node.title,
                                                               pluginName: node.pluginName))
            }

            return dict
        }
    }

    private func registerAction(_ stored: StoredAction) -> Int {
        let id = nextActionId
        nextActionId += 1
        actions[id] = stored

        // 简单裁剪，避免无限增长
        if actions.count > 500 {
            let cutoff = id - 500
            actions = actions.filter { $0.key > cutoff }
        }

        return id
    }

    // MARK: - 执行动作

    private func handleActionNotification() {
        queue.async { [weak self] in
            self?.processActionRequests()
        }
    }

    private func processActionRequests() {
        guard let base = containerData else { return }

        let actionsDir = FWIPC.actionRequestsDirectory(containerDataDirectory: base)
        for (file, _) in jsonFiles(in: actionsDir).sorted(by: { $0.created < $1.created }) {
            defer { try? FileManager.default.removeItem(at: file) }

            guard
                let data = try? Data(contentsOf: file),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let actionId = object[FWIPC.RequestKey.actionId] as? Int,
                let stored = actions[actionId]
            else { continue }

            // 动作期上下文：以扩展在 action 中重采样的值为准；读不到时才退回构建期快照
            let origin = stored.buildRequestId.flatMap { buildOrigins[$0] }
            guard var actionContext = FWActionContext.resolve(actionRequest: object, origin: origin) else {
                appendRunLog(FWRunLogRecord(event: FWRunLogEvent.failure,
                                            summary: "action=\(actionId) 上下文重采样失败且无构建期上下文",
                                            status: -1,
                                            output: "contextFallback=snapshot 无可用快照",
                                            level: FWRunLogLevel.error,
                                            phase: FWIPC.Phase.action,
                                            requestId: object[FWIPC.RequestKey.id] as? String))
                continue
            }
            actionContext.plugin = stored.plugin
            let invocation = ActionInvocation(stored: stored, context: actionContext)

            if actionContext.contextFallback == FWActionContext.Fallback.snapshot {
                appendActionLog(invocation,
                                summary: "上下文重采样失败，已退回构建期快照",
                                status: 0, output: "",
                                level: FWRunLogLevel.warn)
            }

            // 动作表只在串行队列上读写；执行放到独立队列，避免耗时动作阻塞右键菜单构建
            actionQueue.async { [weak self] in
                self?.execute(invocation)
            }
        }
    }

    func execute(_ invocation: ActionInvocation) {
        let stored = invocation.stored
        switch stored.action {
        case .href(let urlString):
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
            appendActionLog(invocation, summary: "href=\(urlString)", status: 0, output: "",
                            action: "href")

        case .openApp(let command):
            windowActionLock.lock()
            defer { windowActionLock.unlock() }
            let prepared = prepareLayout(command.layout, context: invocation.context)
            let summary = "openApp=\(command.bundleID)"
            do {
                let warning = try WindowLayoutEngine.open(command, prepared: prepared, run: runAppleScript)
                appendActionLog(invocation, summary: summary, status: 0, output: warning ?? "已打开应用",
                                level: warning == nil ? FWRunLogLevel.info : FWRunLogLevel.warn, action: "openApp")
                if let warning, command.notifyOnFailure {
                    UserNotifier.notify(title: "⚠️ 窗口布局未完成", body: warning, openURL: AppInfo.logFileURL)
                }
            } catch {
                appendActionLog(invocation, summary: summary, status: -1, output: error.localizedDescription,
                                event: FWRunLogEvent.failure, level: FWRunLogLevel.error, action: "openApp")
                if command.notifyOnFailure {
                    notifyActionFailure(stored, status: -1, output: error.localizedDescription)
                }
            }

        case .bash(let command):
            let summary = "bash=\(command.path) args=\(command.args.joined(separator: " ")) entry=\(invocation.context.entry)"

            // 动作期上下文在 processActionRequests 中已由扩展重采样值构造完毕，
            // 这里只为本次动作生成新的上下文文件，生命周期跟随脚本执行。
            let scriptContext: FWScriptEnvironment
            do {
                scriptContext = try FWContextFile.make(invocation.context)
            } catch {
                appendActionLog(invocation, summary: "上下文生成失败 \(summary)",
                                status: -1, output: error.localizedDescription,
                                event: FWRunLogEvent.failure,
                                level: FWRunLogLevel.error,
                                action: "bash=\(command.path)")
                if command.notifyOnFailure {
                    notifyActionFailure(stored, status: -1, output: error.localizedDescription)
                }
                return
            }
            // 终端脚本异步执行，由脚本自删上下文文件；其余路径由 defer 立即回收
            var handedOffToTerminal = false
            defer { if !handedOffToTerminal { FWContextFile.remove(scriptContext.fileURL) } }

            if let choice = command.terminal, let driver = TerminalDriverRegistry.resolve(choice) {
                do {
                    // cd、FW_* 赋值与真实命令都写进一次性脚本，终端只执行该脚本，不显示命令文本
                    let script = try TerminalLaunchScript.make(path: command.path,
                                                               args: command.args,
                                                               environment: scriptContext.environment,
                                                               currentDir: scriptContext.cwd,
                                                               contextFile: scriptContext.fileURL.path)
                    let result: RunResult
                    var layoutWarning: String?
                    if let layout = command.layout {
                        windowActionLock.lock()
                        defer { windowActionLock.unlock() }
                        let prepared = prepareLayout(layout, context: invocation.context)
                        layoutWarning = prepared.warning
                        if let placement = prepared.placement {
                            let bounds = placement.opened.map(TerminalSplit.boundsArguments) ?? []
                            if placement.opened == nil, placement.finder != nil {
                                layoutWarning = WindowLayoutEngine.placeFinder(prepared, run: runAppleScript)
                            }
                            if bounds.isEmpty {
                                result = runInTerminal(driver: driver, scriptPath: script.path)
                            } else {
                                result = runAppleScript(TerminalSplit.appleScript(for: driver), [script.path] + bounds)
                                if result.status == 0 {
                                    if result.output.trimmingCharacters(in: .whitespacesAndNewlines) == "true" {
                                        layoutWarning = WindowLayoutEngine.placeFinder(prepared, run: runAppleScript)
                                    } else {
                                        layoutWarning = "终端已打开，未能识别或摆放新窗口"
                                    }
                                }
                            }
                        } else {
                            result = runInTerminal(driver: driver, scriptPath: script.path)
                        }
                    } else {
                        result = runInTerminal(driver: driver, scriptPath: script.path)
                    }
                    // osascript 失败时脚本尚未执行，立即回收；成功时由脚本自删，超时残留由下次生成时清理
                    if result.status == 0 {
                        handedOffToTerminal = true
                    } else {
                        try? FileManager.default.removeItem(at: script)
                    }

                    appendActionLog(invocation,
                                    summary: "terminal(\(driver.id)) \(summary)",
                                    status: result.status,
                                    output: result.status == 0 ? (layoutWarning ?? "已在\(driver.displayName)中打开") : result.output,
                                    event: FWRunLogEvent.terminal,
                                    level: result.status == 0 && layoutWarning == nil ? FWRunLogLevel.info : FWRunLogLevel.warn,
                                    action: "terminal(\(driver.id))")

                    // 分屏要控制 Finder 与终端两个 App，最常见的失败是自动化授权被拒，没有提示时用户只会看到「点了没反应」
                    if result.status != 0, command.layout != nil, command.notifyOnFailure {
                        notifyActionFailure(stored, status: result.status, output: result.output)
                    }
                } catch {
                    appendActionLog(invocation, summary: "terminal 一次性脚本生成失败 \(summary)",
                                    status: -1, output: error.localizedDescription,
                                    event: FWRunLogEvent.failure,
                                    level: FWRunLogLevel.error,
                                    action: "terminal(\(driver.id))")
                    if command.notifyOnFailure {
                        notifyActionFailure(stored, status: -1, output: error.localizedDescription)
                    }
                }
            } else {
                // 后台动作不在右键热路径上，不设超时，运行到脚本自行结束（耗时的 AppleScript 等不会被中途杀掉）
                let result = run(executable: command.path,
                                 args: command.args,
                                 context: scriptContext,
                                 timeout: nil)
                if result.status == 0, command.finderRename {
                    do {
                        try FinderRenameService.begin(output: result.output) { [weak self] error in
                            guard let self else { return }
                            if let error {
                                self.appendActionLog(invocation, summary: "Finder 重命名失败 \(summary)",
                                                     status: -1, output: error.localizedDescription,
                                                     event: FWRunLogEvent.failure, level: FWRunLogLevel.error,
                                                     action: "finderRename")
                                if command.notifyOnFailure {
                                    self.notifyActionFailure(stored, status: -1, output: error.localizedDescription)
                                }
                            } else {
                                self.appendActionLog(invocation, summary: "Finder 重命名 \(summary)",
                                                     status: 0, output: "已选中并进入重命名模式",
                                                     action: "finderRename")
                            }
                        }
                    } catch {
                        appendActionLog(invocation, summary: "Finder 重命名失败 \(summary)",
                                        status: -1, output: error.localizedDescription,
                                        event: FWRunLogEvent.failure, level: FWRunLogLevel.error,
                                        action: "finderRename")
                        if command.notifyOnFailure {
                            notifyActionFailure(stored, status: -1, output: error.localizedDescription)
                        }
                    }
                } else {
                    appendActionLog(invocation, summary: summary, status: result.status, output: result.output,
                                    level: result.status == 0 ? FWRunLogLevel.info : FWRunLogLevel.warn,
                                    action: "bash=\(command.path)")
                }

                if result.status != 0, command.notifyOnFailure {
                    notifyActionFailure(stored, status: result.status, output: result.output)
                }
            }
        }
    }

    /// 构建期日志：把当次请求的 menuKind / target / selected 原值写入 `context`，
    /// 作为 6.5 三 case 的正式实证数据，不写临时诊断代码
    private func appendBuildLog(plugin: InstalledPlugin,
                                pluginContext: FWContext,
                                summary: String,
                                status: Int32,
                                output: String) {
        appendRunLog(FWRunLogRecord(event: FWRunLogEvent.build,
                                    summary: summary,
                                    status: status,
                                    output: output,
                                    level: FWRunLogLevel.warn,
                                    phase: FWIPC.Phase.build,
                                    requestId: pluginContext.requestId,
                                    pluginId: plugin.id,
                                    context: pluginContext))
    }

    /// 动作期日志统一携带结构化上下文与新鲜度字段，供 6.5 的分栏实证与排障使用
    private func appendActionLog(_ invocation: ActionInvocation,
                                 summary: String,
                                 status: Int32,
                                 output: String,
                                 event: String = FWRunLogEvent.action,
                                 level: String = FWRunLogLevel.info,
                                 action: String? = nil) {
        let context = invocation.context
        appendRunLog(FWRunLogRecord(event: event,
                                    summary: summary,
                                    status: status,
                                    output: output,
                                    level: level,
                                    phase: context.phase,
                                    requestId: context.requestId,
                                    pluginId: invocation.stored.plugin?.id,
                                    context: context,
                                    action: action,
                                    contextAgeMs: context.contextAgeMs,
                                    contextFallback: context.contextFallback))
    }

    /// 后台动作失败：发系统通知，点击打开当日日志首段
    func notifyActionFailure(_ stored: StoredAction, status: Int32, output: String) {
        let name = stored.pluginName.map { "「\($0)」" } ?? ""
        let firstLine = output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        let detail = firstLine.map { String($0.prefix(120)) } ?? "点击查看运行日志"
        let logURL = AppInfo.logFileURL

        UserNotifier.notify(title: "⚠️ 插件\(name)「\(stored.title)」执行失败（退出码 \(status)）",
                            body: detail,
                            openURL: logURL)
    }

    /// 在终端中执行一次性脚本：脚本路径经 osascript 的参数传入，不必转义成 AppleScript 字面量。
    /// 投递方式由终端驱动决定（系统「终端」用 `open .command`，iTerm 用 `create … command`），
    /// 都绕开「模拟键入」，因此 `cd`、`FW_*` 与真实命令不会出现在屏幕上。
    ///
    /// 用独立 osascript 二进制而非进程内 NSAppleScript，规避 ad-hoc 签名下自动化静默失败；
    /// 等 osascript 结束再返回，便于把「没有自动化权限」等失败写进结构化日志。
    private func runInTerminal(driver: TerminalDriver, scriptPath: String) -> RunResult {
        run(executable: "/usr/bin/osascript",
            args: ["-e", driver.launchScript(), scriptPath],
            context: nil,
            timeout: nil)
    }

    private func prepareLayout(_ layout: WindowLayout?, context: FWContext) -> WindowLayoutEngine.Prepared {
        WindowLayoutEngine.prepare(layout, finderID: context.finderWindowID) { script, arguments in
            self.run(executable: "/usr/bin/osascript", args: ["-l", "JavaScript", "-e", script] + arguments,
                     timeout: 10)
        }
    }

    private func runAppleScript(_ script: String, _ arguments: [String]) -> RunResult {
        run(executable: "/usr/bin/osascript", args: ["-e", script] + arguments, timeout: 15)
    }

    // MARK: - 执行脚本

    /// 脚本执行结果
    struct RunResult {
        /// 退出码；启动失败或超时为 -1
        let status: Int32
        /// 标准输出与标准错误的合并内容
        let output: String
        /// 是否因超时被终止
        let timedOut: Bool
    }

    /// 执行可执行文件，返回退出码与合并输出
    /// - Parameter context: 契约 v2 的脚本环境；传入时注入 `FW_*` 便利视图与 `FW_CONTEXT_FILE`，
    ///   并以 `context.cwd` 作为工作目录。nil 用于宿主内部的 osascript 调用（不注入插件上下文）。
    /// - Parameter timeout: 超时秒数，超时先 SIGTERM、宽限后 SIGKILL；为 nil 时等待脚本自行结束
    func run(executable: String,
             args: [String],
             context: FWScriptEnvironment? = nil,
             timeout: TimeInterval?) -> RunResult {
        ensureExecutable(executable)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args

        var environment = ProcessInfo.processInfo.environment
        // 兜底 UTF-8 locale：LaunchServices 启动的 GUI 应用通常不带 LANG/LC_*，
        // 子进程继承后，pbcopy 等依赖 locale 的工具会按 C/POSIX 处理输入，
        // 遇到中文等非 ASCII 字节会被丢弃（如复制含中文的路径会得到空剪贴板）。
        // 仅在调用方未显式设置时补默认值，不覆盖用户既有配置。
        if environment["LC_ALL"] == nil, environment["LC_CTYPE"] == nil, environment["LANG"] == nil {
            environment["LC_CTYPE"] = "UTF-8"
        }
        // 不默认注入用户 PATH：插件需要 Homebrew 等工具时在自身脚本里显式设定
        if let context {
            environment.merge(context.environment) { _, injected in injected }
            process.currentDirectoryURL = URL(fileURLWithPath: context.cwd)
        }
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        // 边执行边读取输出：输出超过管道缓冲（约 64KB）时脚本不会因写阻塞而被误判超时。
        // 读取一直持续到管道关闭（含脚本派生的后台子进程），闭包持有 pipe 保证读端不被提前释放，
        // 子进程写输出不会收到 SIGPIPE；读到 EOF 后解除闭包，释放 pipe。
        let collector = OutputCollector()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                pipe.fileHandleForReading.readabilityHandler = nil
                collector.finish()
            } else {
                collector.append(chunk)
            }
        }

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return RunResult(status: -1, output: "执行失败: \(error.localizedDescription)", timedOut: false)
        }

        var timedOut = false
        if let timeout = timeout {
            if exited.wait(timeout: .now() + timeout) == .timedOut {
                timedOut = true
                process.terminate()
                if exited.wait(timeout: .now() + terminateGrace) == .timedOut {
                    kill(process.processIdentifier, SIGKILL)
                    exited.wait()
                }
            }
        } else {
            exited.wait()
        }

        collector.waitUntilFinished(timeout: outputDrainTimeout)

        return RunResult(status: timedOut ? -1 : process.terminationStatus,
                         output: collector.text,
                         timedOut: timedOut)
    }

    /// 确保脚本有可执行权限；已可执行时不改动，避免每次右键都写文件属性
    private func ensureExecutable(_ path: String) {
        guard !FileManager.default.isExecutableFile(atPath: path) else { return }

        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
    }

    // MARK: - 日志

    /// 统一日志入口：写入在串行 logQueue 上完成，保持 append-only JSONL 语义
    func appendRunLog(_ record: FWRunLogRecord) {
        logQueue.async {
            FWRunLog.shared.append(record)
        }
    }

    func logStorageSize(completion: @escaping (Int) -> Void) {
        logQueue.async {
            let size = FWRunLog.shared.totalSize()
            DispatchQueue.main.async { completion(size) }
        }
    }

    func clearRunLogs(completion: @escaping (Int) -> Void) {
        logQueue.async {
            let removed = FWRunLog.shared.removeAllSegments()
            DispatchQueue.main.async { completion(removed) }
        }
    }

    func applyLogRetention() {
        logQueue.async { FWRunLog.shared.cleanup() }
    }
}

/// 线程安全的脚本输出收集器
private final class OutputCollector {

    private let lock = NSLock()
    private var data = Data()
    private let finished = DispatchSemaphore(value: 0)

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    /// 管道读到 EOF 时调用
    func finish() {
        finished.signal()
    }

    /// 等待输出读完，最多等待 timeout 秒
    func waitUntilFinished(timeout: TimeInterval) {
        if finished.wait(timeout: .now() + timeout) == .success {
            // 归还信号，重复等待时立即返回
            finished.signal()
        }
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }

        return String(decoding: data, as: UTF8.self)
    }
}
