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

    /// 串行写 run.log，避免并发动作的日志交错
    private let logQueue = DispatchQueue(label: "io.github.andym129.finder-wand.plugin.log")

    private static let logDateFormatter = ISO8601DateFormatter()

    /// 运行日志文件名（位于插件目录）
    static let logFileName = "run.log"

    /// 运行日志超过该大小时轮转为 run.log.1（只保留 1 份旧日志）
    private let logRotationSize = 1024 * 1024

    /// 构建期默认的单脚本超时（秒）；插件可用元信息 `timeout` 覆盖
    let scriptTimeout: TimeInterval = 1.5

    /// 构建响应相对扩展等待上限的余量（秒）：到点仍未返回的插件按超时处理
    private let responseMargin: TimeInterval = 0.2

    /// 超时后发 SIGTERM 到强杀之间的宽限时间（秒）
    private let terminateGrace: TimeInterval = 0.2

    /// 脚本退出后等待输出读完的最长时间（秒）
    /// 脚本在后台派生的子进程会继承输出管道，管道迟迟不关闭时不再等待，避免卡住调用方。
    private let outputDrainTimeout: TimeInterval = 0.2

    /// actionId 计数与动作表（含点击时的上下文）
    private var nextActionId = 1
    private var actions: [Int: StoredAction] = [:]

    struct StoredAction {
        let action: PluginAction
        let currentDir: String
        let selected: [String]
        /// 触发方式（右键菜单 / 工具栏），执行时以 `FW_ENTRY` 传给脚本
        var entry: PluginEntry = .contextMenu
        /// 菜单项标题与所属插件名，用于失败通知
        let title: String
        let pluginName: String?
    }

    /// 开始监听扩展的 Darwin 通知
    func start() {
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
                let requestId = object["id"] as? String
            else { continue }

            let currentDir = object["currentDir"] as? String ?? ""
            let selected = object["selected"] as? [String] ?? []

            // 响应须在扩展放弃等待前写出，留出序列化与 IPC 的余量
            let deadline = created.addingTimeInterval(FWIPC.buildTimeout - responseMargin)
            let nodes = buildNodes(currentDir: currentDir, selected: selected, deadline: deadline)
            let items = serialize(nodes, currentDir: currentDir, selected: selected)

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

    /// 枚举已安装插件：列插件目录下含 main.sh 的子文件夹，按文件夹名排序，读元信息（含禁用者）
    func installedPlugins() -> [InstalledPlugin] {
        let directory = FWIPC.pluginDirectory

        let folders = ((try? FileManager.default.contentsOfDirectory(at: directory,
                                                                     includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        return folders.compactMap { folder in
            let entry = folder.appendingPathComponent("main.sh")
            guard FileManager.default.fileExists(atPath: entry.path) else { return nil }

            return InstalledPlugin(id: folder.lastPathComponent,
                                   entryURL: entry,
                                   metadata: PluginMetadataStore.metadata(forEntry: entry))
        }
    }

    // MARK: - 构建菜单

    /// 遍历插件目录构建菜单（目录化插件）
    /// 说明：一个插件 = 一个文件夹，文件夹名即插件 id，入口固定 `main.sh`。
    /// 只加载「含 main.sh 的插件文件夹」，顶层散放的 `.sh` 忽略；`enabled=false` 的插件跳过。
    /// 各插件相互独立，改为并行执行以降低 `menu(for:)` 的同步等待时延，结果按文件夹名顺序回填保序。
    /// 到 deadline 仍未返回的插件按超时处理，保证扩展在等待上限内拿到其余插件的菜单。
    private func buildNodes(currentDir: String, selected: [String], deadline: Date) -> [MenuNode] {
        // 仅加载启用、且声明用于右键菜单的插件
        let plugins = installedPlugins().filter { $0.metadata.enabled && $0.metadata.entries.contains(.contextMenu) }

        guard !plugins.isEmpty else { return [] }

        // 每个插件对应一段节点，按下标回填以保序；nil 表示尚未返回
        var perPluginNodes = [[MenuNode]?](repeating: nil, count: plugins.count)
        let lock = NSLock()
        let group = DispatchGroup()

        for (index, plugin) in plugins.enumerated() {
            group.enter()
            buildRunQueue.async { [weak self] in
                defer { group.leave() }
                guard let self = self else { return }

                let result = self.run(executable: plugin.entryURL.path,
                                      args: [currentDir] + selected,
                                      currentDir: currentDir,
                                      selected: selected,
                                      timeout: plugin.metadata.timeout ?? self.scriptTimeout)

                var nodes = PluginOutputParser.parse(result.output)
                self.prepare(nodes,
                             pluginFolder: plugin.entryURL.deletingLastPathComponent(),
                             pluginName: plugin.metadata.title ?? plugin.id)

                // 构建期脚本失败/超时：写日志，并注入一个点击可查看日志的提示项（以插件 id 标识）
                if result.timedOut {
                    nodes.append(self.failureNode(title: "⚠️ \(plugin.id)（执行超时）"))
                    self.appendRunLog(summary: "build plugin=\(plugin.id) 超时", status: result.status, output: result.output)
                } else if result.status != 0 {
                    nodes.append(self.failureNode(title: "⚠️ \(plugin.id)（执行失败，退出码 \(result.status)）"))
                    self.appendRunLog(summary: "build plugin=\(plugin.id)", status: result.status, output: result.output)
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

    /// 构建期失败提示项：点击打开 run.log
    func failureNode(title: String) -> MenuNode {
        let logURL = FWIPC.pluginDirectory.appendingPathComponent(Self.logFileName)
        return MenuNode(title: title, action: .href(logURL.absoluteString))
    }

    /// 补齐节点树的主 App 侧信息：把 `image=` 解析为菜单图片数据（扩展读不到插件目录），并记下所属插件名
    func prepare(_ nodes: [MenuNode], pluginFolder: URL, pluginName: String) {
        for node in nodes {
            node.pluginName = pluginName
            if let image = node.image {
                node.imageData = MenuImageEncoder.encode(image, pluginFolder: pluginFolder)
            }
            prepare(node.children, pluginFolder: pluginFolder, pluginName: pluginName)
        }
    }

    /// 把节点树序列化为 JSON，并为可执行叶子登记 actionId
    private func serialize(_ nodes: [MenuNode], currentDir: String, selected: [String]) -> [[String: Any]] {
        nodes.map { node in
            if node.isSeparator { return ["separator": true] }

            var dict: [String: Any] = ["title": node.title, "enabled": node.enabled]

            if let imageData = node.imageData {
                dict["imageData"] = imageData
            } else if let sfimage = node.sfimage {
                dict["sfimage"] = sfimage
            }

            if !node.children.isEmpty {
                dict["children"] = serialize(node.children, currentDir: currentDir, selected: selected)
            } else if let action = node.action, node.enabled {
                dict["actionId"] = registerAction(StoredAction(action: action,
                                                               currentDir: currentDir,
                                                               selected: selected,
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
                let actionId = object["actionId"] as? Int,
                let stored = actions[actionId]
            else { continue }

            // 动作表只在串行队列上读写；执行放到独立队列，避免耗时动作阻塞右键菜单构建
            actionQueue.async { [weak self] in
                self?.execute(stored)
            }
        }
    }

    func execute(_ stored: StoredAction) {
        switch stored.action {
        case .href(let urlString):
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
            appendRunLog(summary: "href=\(urlString)", status: 0, output: "")

        case .bash(let command):
            let summary = "bash=\(command.path) args=\(command.args.joined(separator: " ")) entry=\(stored.entry.rawValue)"
            if let choice = command.terminal {
                let app = TerminalApp.resolve(choice)
                let commandLine = terminalCommandLine(path: command.path,
                                                      args: command.args,
                                                      currentDir: stored.currentDir,
                                                      selected: stored.selected,
                                                      entry: stored.entry)
                let result: RunResult
                if let direction = command.split {
                    result = runInTerminalSplit(app: app,
                                                commandLine: commandLine,
                                                currentDir: stored.currentDir,
                                                direction: direction)
                } else {
                    result = runInTerminal(app: app, commandLine: commandLine)
                }
                let splitNote = command.split.map { " split=\($0.rawValue)" } ?? ""
                appendRunLog(summary: "terminal(\(app.rawValue))\(splitNote) \(summary)",
                             status: result.status,
                             output: result.status == 0 ? "已在\(app.displayName)中打开" : result.output)

                // 分屏要控制 Finder 与终端两个 App，最常见的失败是自动化授权被拒，没有提示时用户只会看到「点了没反应」
                if result.status != 0, command.split != nil, command.notifyOnFailure {
                    notifyActionFailure(stored, status: result.status, output: result.output)
                }
            } else {
                // 后台动作不在右键热路径上，不设超时，运行到脚本自行结束（耗时的 AppleScript 等不会被中途杀掉）
                let result = run(executable: command.path,
                                 args: command.args,
                                 currentDir: stored.currentDir,
                                 selected: stored.selected,
                                 entry: stored.entry,
                                 timeout: nil)
                appendRunLog(summary: summary, status: result.status, output: result.output)

                if result.status != 0, command.notifyOnFailure {
                    notifyActionFailure(stored, status: result.status, output: result.output)
                }
            }
        }
    }

    /// 后台动作失败：发系统通知，点击打开 run.log
    func notifyActionFailure(_ stored: StoredAction, status: Int32, output: String) {
        let name = stored.pluginName.map { "「\($0)」" } ?? ""
        let firstLine = output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        let detail = firstLine.map { String($0.prefix(120)) } ?? "点击查看 run.log"
        let logURL = FWIPC.pluginDirectory.appendingPathComponent(Self.logFileName)

        UserNotifier.notify(title: "⚠️ 插件\(name)「\(stored.title)」执行失败（退出码 \(status)）",
                            body: detail,
                            openURL: logURL)
    }

    /// 在终端中运行命令：用独立的 /usr/bin/osascript 进程让终端执行真实命令行
    /// （系统「终端」用 `do script`，iTerm 用 `write text`，见 `TerminalApp.appleScript`）。
    ///
    /// 相比临时 .command 包装脚本的优点：
    /// - 终端里显示并执行的就是真实命令行（含环境变量与脚本调用），而非一个临时脚本路径；
    /// - 执行完命令后 shell 仍是交互式，用户可继续输入，无需再 `exec` 顶替；
    /// - 用独立 osascript 二进制而非进程内 NSAppleScript，规避 ad-hoc 签名下自动化静默失败。
    ///
    /// 等 osascript 结束再返回，便于把「没有自动化权限」等失败写进 run.log。
    private func runInTerminal(app: TerminalApp, commandLine: String) -> RunResult {
        // 命令行经 osascript 的参数传入（脚本里 `item 1 of argv`），不必转义成 AppleScript 字符串字面量
        run(executable: "/usr/bin/osascript",
            args: ["-e", app.appleScript(), commandLine],
            currentDir: "",
            selected: [],
            timeout: nil)
    }

    /// 在终端新窗口运行命令，并与当前目录所在的 Finder 窗口按方向等分该窗口所在屏幕
    private func runInTerminalSplit(app: TerminalApp,
                                    commandLine: String,
                                    currentDir: String,
                                    direction: SplitDirection) -> RunResult {
        let directory = currentDir.isEmpty ? FWIPC.realHomeDirectory : currentDir
        let geometry = TerminalSplit.screenGeometry()

        return run(executable: "/usr/bin/osascript",
                   args: ["-e", TerminalSplit.appleScript(for: app),
                          directory, geometry, direction.rawValue, commandLine],
                   currentDir: "",
                   selected: [],
                   timeout: nil)
    }

    /// 组装发给终端的命令行
    /// - 有命令：先 cd 到目标目录，再以「环境变量前缀 + 脚本调用」形式执行；
    ///   各段用 " \\\n"（空格 + 反斜杠 + 换行）连接成 shell 续行，便于在终端里分行展示。
    /// - 无命令（只写了 `terminal=`）：只 cd 到目标目录。
    /// 清屏（clear 清可见区，printf \e[3J 清回滚缓冲）与命令放在同一段脚本里，避免两次发送异步返回导致清屏时机错乱。
    private func terminalCommandLine(path: String,
                                     args: [String],
                                     currentDir: String,
                                     selected: [String],
                                     entry: PluginEntry) -> String {
        let clear = "clear && printf '\\e[3J'"

        guard !path.isEmpty else {
            // cd 放在清屏之前，终端里不留下这行命令
            return currentDir.isEmpty ? clear : "cd \(shellQuote(currentDir)) && \(clear)"
        }

        var segments: [String] = []
        if !currentDir.isEmpty {
            segments.append("cd \(shellQuote(currentDir)) &&")
        }
        segments.append("FW_CURRENT_DIR=\(shellQuote(currentDir))")
        segments.append("FW_SELECTED_PATHS=\(shellQuote(selected.joined(separator: "\n")))")
        segments.append("FW_PLUGIN_DIR=\(shellQuote(URL(fileURLWithPath: path).deletingLastPathComponent().path))")
        segments.append("FW_ENTRY=\(entry.rawValue)")
        segments.append(([path] + args).map(shellQuote).joined(separator: " "))

        return clear + "\n" + segments.joined(separator: " \\\n")
    }

    /// shell 单引号安全转义
    func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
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
    /// - Parameter timeout: 超时秒数，超时先 SIGTERM、宽限后 SIGKILL；为 nil 时等待脚本自行结束
    func run(executable: String,
             args: [String],
             currentDir: String,
             selected: [String],
             entry: PluginEntry = .contextMenu,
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
        environment["FW_CURRENT_DIR"] = currentDir
        environment["FW_SELECTED_PATHS"] = selected.joined(separator: "\n")
        // 插件所在目录，便于目录化插件引用自身携带的资源（如相对图片、辅助脚本）
        environment["FW_PLUGIN_DIR"] = URL(fileURLWithPath: executable).deletingLastPathComponent().path
        // 触发方式：contextMenu（右键菜单）/ toolbar（工具栏按钮），插件可据此输出不同菜单
        environment["FW_ENTRY"] = entry.rawValue
        process.environment = environment

        if !currentDir.isEmpty {
            process.currentDirectoryURL = URL(fileURLWithPath: currentDir)
        }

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

    func appendRunLog(summary: String, status: Int32, output: String) {
        let timestamp = Self.logDateFormatter.string(from: Date())
        let snippet = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = "[\(timestamp)] \(summary) exit=\(status)\n  output=\(snippet)\n\n"
        guard let data = line.data(using: .utf8) else { return }

        logQueue.async { [logRotationSize] in
            let directory = FWIPC.pluginDirectory
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let logURL = directory.appendingPathComponent(Self.logFileName)

            // 超过上限时整体轮转：旧日志改名为 run.log.1（覆盖更早的那份），新日志从空文件开始
            let size = (try? FileManager.default.attributesOfItem(atPath: logURL.path)[.size]) as? Int ?? 0
            if size > logRotationSize {
                let rotatedURL = directory.appendingPathComponent(Self.logFileName + ".1")
                try? FileManager.default.removeItem(at: rotatedURL)
                try? FileManager.default.moveItem(at: logURL, to: rotatedURL)
            }

            if let handle = try? FileHandle(forWritingTo: logURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: logURL)
            }
        }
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
