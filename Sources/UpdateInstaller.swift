import AppKit
import CryptoKit

/// 应用内一键更新：下载新版 dmg、校验、替换当前 App 并重新打开
///
/// 为什么能避开「已阻止打开」：浏览器下载的文件会被加上隔离属性 `com.apple.quarantine`，
/// App 只有 ad-hoc 签名、未公证，带这个属性打开就会被 Gatekeeper 拦截。
/// App 自己用 URLSession 下载的文件不带该属性（Info.plist 未开 `LSFileQuarantineEnabled`），
/// 替换后打开不会弹窗。保险起见，替换前仍对新 App 移除一次隔离属性。
///
/// 流程：下载 dmg → 按 Release 附带的 .sha256 校验 → 挂载 → 核对 BundleID、版本、签名完整性
/// → 复制到目标所在目录的临时位置 → 退出当前 App → 辅助脚本把新旧 App 换位并重新打开。
final class UpdateInstaller {

    static let shared = UpdateInstaller()

    /// 是否正在下载或准备安装（只在主线程读写）
    private(set) var isInstalling = false

    private let queue = DispatchQueue(label: "io.github.andym129.finder-wand.update")

    /// 记录发起更新的 Release 身份；RC 与正式版营销版本相同时仍可区分。
    private let updatedFromKey = "FWUpdatedFromVersion"

    /// 更新日志：辅助脚本在 App 退出后运行，输出写到这里便于排查
    private var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/FinderWand/update.log")
    }

    // MARK: - 对外接口

    /// 已下载并校验完成、等待替换的新版本
    struct PreparedUpdate {
        let target: URL
        let staged: URL
        let isSeparateInstall: Bool
    }

    enum DownloadProgress {
        case receiving(received: Int64, total: Int64?)
        case verifying
    }

    private var installTarget: URL {
        if AppInfo.isDevelopmentBuild {
            return URL(fileURLWithPath: "/Applications/FinderWand.app", isDirectory: true)
        }
        return Bundle.main.bundleURL.standardizedFileURL
    }

    /// 当前下载任务与取消标记
    private var activeTask: URLSessionDownloadTask?
    private var isCancelled = false

    /// 安装目标不可用时，调用方可直接打开发布页。
    func preflightProblem() -> String? {
        Self.targetProblem(installTarget, isSeparateInstall: AppInfo.isDevelopmentBuild)
    }

    /// 阶段一：下载、校验、挂载、核对并复制到临时位置。在主线程报告进度，可用 `cancel()` 中止。
    func prepare(_ update: UpdateInfo,
                 progress: @escaping (DownloadProgress) -> Void,
                 completion: @escaping (Result<PreparedUpdate, Error>) -> Void) {
        guard !isInstalling else { return }
        guard let dmgURL = update.downloadURL else {
            completion(.failure(InstallError.message("该版本没有提供安装包。")))
            return
        }
        let target = installTarget
        let isSeparateInstall = AppInfo.isDevelopmentBuild
        if let problem = Self.targetProblem(target, isSeparateInstall: isSeparateInstall) {
            completion(.failure(InstallError.message(problem)))
            return
        }

        isInstalling = true
        isCancelled = false
        queue.async {
            do {
                let staged = try self.prepare(update, dmgURL: dmgURL, target: target, progress: progress)
                DispatchQueue.main.async {
                    self.isInstalling = false
                    completion(.success(PreparedUpdate(target: target, staged: staged, isSeparateInstall: isSeparateInstall)))
                }
            } catch {
                DispatchQueue.main.async {
                    self.isInstalling = false
                    completion(.failure(error))
                }
            }
        }
    }

    /// 取消正在进行的下载
    func cancel() {
        isCancelled = true
        activeTask?.cancel()
    }

    /// 放弃已准备好的新版本，清理临时文件
    func discard(_ prepared: PreparedUpdate) {
        try? FileManager.default.removeItem(at: prepared.staged)
    }

    /// 阶段二：退出当前 App，由辅助脚本换位并重新打开新版本
    func installAndRelaunch(_ prepared: PreparedUpdate) throws {
        if prepared.isSeparateInstall {
            try installDistribution(prepared)
        } else {
            try relaunch(replacing: prepared.target, with: prepared.staged)
        }
    }

    /// 一步完成下载与替换（自动下载并安装时使用）。失败时在主线程回调原因。
    func install(_ update: UpdateInfo, failure: @escaping (String) -> Void) {
        prepare(update, progress: { _ in }) { result in
            switch result {
            case .success(let prepared):
                do { try self.installAndRelaunch(prepared) }
                catch {
                    self.discard(prepared)
                    failure(error.localizedDescription)
                }
            case .failure(let error): failure(error.localizedDescription)
            }
        }
    }

    /// App 启动时调用：刚由一键更新换上的新版本，发一条「已更新」通知
    func announceIfUpdated() {
        guard let from = UserDefaults.standard.string(forKey: updatedFromKey) else { return }

        UserDefaults.standard.removeObject(forKey: updatedFromKey)
        let currentIdentity = AppInfo.releaseTag ?? AppInfo.shortVersion
        guard from != currentIdentity else { return }
        let fromDisplay = from.hasPrefix("v") ? from : "v\(from)"

        UserNotifier.notify(title: "FinderWand 已更新到 v\(AppInfo.shortVersion)",
                            body: "由 \(fromDisplay) 升级完成。")
    }

    // MARK: - 前置检查

    /// 当前 App 所在位置能否被替换；不能时返回给用户看的原因
    private static func targetProblem(_ target: URL, isSeparateInstall: Bool) -> String? {
        if isSeparateInstall, let problem = distributionTargetProblem(target) {
            return problem
        }

        // 带隔离属性直接从下载目录打开时，系统会把 App 放到只读的随机路径里运行（App Translocation）
        if target.path.contains("/AppTranslocation/") {
            return "FinderWand 正运行在系统的临时隔离位置，无法替换。请先把 FinderWand.app 拖到「应用程序」文件夹，再从那里打开。"
        }

        let parent = target.deletingLastPathComponent().path
        if !FileManager.default.isWritableFile(atPath: parent) {
            return "没有写入「\(parent)」的权限，无法替换 App。"
        }

        return nil
    }

    private static func distributionTargetProblem(_ target: URL) -> String? {
        if let values = try? target.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
            return "「应用程序」中的 FinderWand 是符号链接，无法安全替换。"
        }
        if FileManager.default.fileExists(atPath: target.path),
           Bundle(url: target)?.bundleIdentifier != AppInfo.distributionBundleIdentifier {
            return "「应用程序」中已有同名项目，无法安装 FinderWand。"
        }
        return nil
    }

    // MARK: - 下载与校验（后台队列）

    enum InstallError: LocalizedError {
        case message(String)
        case cancelled
        var errorDescription: String? {
            switch self {
            case .message(let text): return text
            case .cancelled: return "已取消更新。"
            }
        }
    }

    private func throwIfCancelled() throws {
        if isCancelled { throw InstallError.cancelled }
    }

    /// 下载、校验、挂载 dmg，把新 App 复制到目标所在目录的临时位置，返回该位置
    private func prepare(_ update: UpdateInfo, dmgURL: URL, target: URL,
                         progress: @escaping (DownloadProgress) -> Void) throws -> URL {
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderWand-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let dmg = work.appendingPathComponent(dmgURL.lastPathComponent)
        try download(dmgURL, to: dmg) { received, total in
            DispatchQueue.main.async { progress(.receiving(received: received, total: total)) }
        }
        try throwIfCancelled()
        DispatchQueue.main.async { progress(.verifying) }

        // Release 附带 .sha256 时必须一致；没有时跳过（旧版本发布可能没有）
        if let checksumURL = update.checksumURL {
            let checksumFile = work.appendingPathComponent("checksum.sha256")
            try download(checksumURL, to: checksumFile)
            let expected = (try? String(contentsOf: checksumFile, encoding: .utf8))?
                .split(whereSeparator: \.isWhitespace).first.map(String.init)?.lowercased()
            let actual = try Self.sha256(of: dmg)
            guard let expected, expected == actual else {
                throw InstallError.message("安装包校验失败（SHA-256 不一致），已取消更新。")
            }
        }

        let mount = work.appendingPathComponent("mnt", isDirectory: true)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try Self.runTool("/usr/bin/hdiutil",
                         ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path],
                         failure: "挂载安装包失败")
        defer {
            _ = try? Self.runTool("/usr/bin/hdiutil", ["detach", mount.path, "-force"], failure: "")
        }

        try throwIfCancelled()
        let expectedID = AppInfo.isDevelopmentBuild ? AppInfo.distributionBundleIdentifier : Bundle.main.bundleIdentifier
        let newApp = try Self.findApp(in: mount, version: update.version, bundleIdentifier: expectedID)

        // 复制到目标同一目录下（同一卷，后面换位用 rename，不会半途失败留下残缺 App）
        let staged = target.deletingLastPathComponent()
            .appendingPathComponent(".FinderWand-update-\(UUID().uuidString).app", isDirectory: true)
        do {
            try Self.runTool("/usr/bin/ditto", [newApp.path, staged.path], failure: "复制新版本失败")
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
        _ = try? Self.runTool("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path], failure: "")
        if isCancelled {
            try? FileManager.default.removeItem(at: staged)
            throw InstallError.cancelled
        }
        return staged
    }

    /// 同步下载到指定位置，在后台报告下载字节数及已知的总大小。
    private func download(_ url: URL, to destination: URL, onProgress: ((Int64, Int64?) -> Void)? = nil) throws {
        var request = URLRequest(url: url)
        request.setValue("FinderWand", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 60

        let done = DispatchSemaphore(value: 0)
        var failure: String?
        let task = URLSession.shared.downloadTask(with: request) { location, response, error in
            defer { done.signal() }

            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let urlError = error as? URLError, urlError.code == .cancelled {
                failure = nil
            } else if let error {
                failure = "下载失败：\(error.localizedDescription)"
            } else if !(200 ... 299).contains(status) {
                failure = "下载失败：HTTP \(status)"
            } else if let location {
                do {
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: location, to: destination)
                } catch {
                    failure = "保存安装包失败：\(error.localizedDescription)"
                }
            }
        }
        let observation = onProgress.map { report in
            task.progress.observe(\.completedUnitCount) { [weak task] _, _ in
                guard let task else { return }
                let expected = task.countOfBytesExpectedToReceive
                report(task.countOfBytesReceived, expected > 0 ? expected : nil)
            }
        }
        activeTask = task
        task.resume()
        done.wait()
        observation?.invalidate()
        activeTask = nil

        try throwIfCancelled()
        if let failure { throw InstallError.message(failure) }
    }

    /// 在挂载目录里找到与安装目标身份、版本一致的已签名 App。
    private static func findApp(in mount: URL, version: String, bundleIdentifier: String?) throws -> URL {
        let items = (try? FileManager.default.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil)) ?? []
        guard let bundleIdentifier, let app = items.first(where: {
            $0.pathExtension == "app" && Bundle(url: $0)?.bundleIdentifier == bundleIdentifier
        }) else {
            throw InstallError.message("安装包里没有找到 FinderWand.app。")
        }

        let newVersion = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard newVersion == version else {
            throw InstallError.message("安装包版本（\(newVersion ?? "未知")）与预期的 v\(version) 不一致。")
        }

        try verifySignature(of: app, requireDistributionIdentity: AppInfo.isDevelopmentBuild)
        return app
    }

    private static func verifySignature(of app: URL, requireDistributionIdentity: Bool) throws {
        var arguments = ["--verify", "--deep", "--strict"]
        if requireDistributionIdentity {
            // 开发版跨 Bundle ID 安装时，只信任分发版的签名团队和 Bundle ID。
            arguments += ["-R", "=identifier \"\(AppInfo.distributionBundleIdentifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"9X349G8KD4\""]
        }
        try runTool("/usr/bin/codesign", arguments + [app.path], failure: "FinderWand 的签名校验失败")
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }

        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 运行系统工具，非 0 退出码时抛出带输出的错误
    @discardableResult
    private static func runTool(_ path: String, _ args: [String], failure: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
            throw InstallError.message(detail.isEmpty ? "\(failure)。" : "\(failure)：\(detail)")
        }
        return output
    }

    // MARK: - 替换并重启（主线程）

    /// 开发版从独立位置安装分发版，不退出开发进程，也不覆盖开发构建。
    private func installDistribution(_ prepared: PreparedUpdate) throws {
        let target = prepared.target
        if let problem = Self.targetProblem(target, isSeparateInstall: true) {
            throw InstallError.message(problem)
        }
        let manager = FileManager.default
        if manager.fileExists(atPath: target.path) {
            // 直接读磁盘元信息，避免用 Bundle 缓存判断刚被换过的安装包。
            let installed = try Self.appInfo(at: target)
            let incoming = try Self.appInfo(at: prepared.staged)
            if let tag = incoming["FWReleaseTag"] as? String, installed["FWReleaseTag"] as? String == tag {
                try Self.verifySignature(of: target, requireDistributionIdentity: true)
                discard(prepared)
                openDistribution(at: target)
                return
            }
            let installedVersion = installed["CFBundleShortVersionString"] as? String ?? ""
            let stagedVersion = incoming["CFBundleShortVersionString"] as? String ?? ""
            if UpdateReleaseSelector.isVersion(installedVersion, newerThan: stagedVersion)
                || (installedVersion == stagedVersion && installed["FWBuildChannel"] as? String == "stable"
                    && incoming["FWBuildChannel"] as? String == "beta") {
                throw InstallError.message("「应用程序」中已安装更高版本的 FinderWand。")
            }
            if !NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.distributionBundleIdentifier).isEmpty {
                throw InstallError.message("请先退出正在运行的 FinderWand，再安装更新。")
            }
            _ = try manager.replaceItemAt(target, withItemAt: prepared.staged, options: .usingNewMetadataOnly)
        } else {
            try manager.moveItem(at: prepared.staged, to: target)
        }
        openDistribution(at: target)
    }

    private static func appInfo(at app: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw InstallError.message("无法读取 FinderWand 版本信息。")
        }
        return info
    }

    private func openDistribution(at target: URL) {
        NSWorkspace.shared.openApplication(at: target, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                UserNotifier.notify(title: "FinderWand 已安装", body: "无法自动打开：\(error.localizedDescription)")
            }
        }
    }

    /// 写辅助脚本并在后台启动，然后退出当前 App；脚本等本进程退出后换位、重新打开
    private func relaunch(replacing target: URL, with staged: URL) throws {
        let script = """
        #!/bin/zsh
        # FinderWand 一键更新：等旧进程退出后，用新版本替换旧版本并重新打开
        PID="$1"; TARGET="$2"; STAGED="$3"; LOG="$4"
        exec >>"$LOG" 2>&1
        echo "[$(date '+%F %T')] 开始替换 $TARGET"
        for i in {1..100}; do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done
        if kill -0 "$PID" 2>/dev/null; then
          echo "旧进程仍在运行，取消替换"; rm -rf "$STAGED"; exit 1
        fi
        BACKUP="${TARGET%.app}.old-$$.app"
        if ! mv "$TARGET" "$BACKUP"; then
          echo "移走旧版本失败，放弃更新"; rm -rf "$STAGED"; open "$TARGET"; exit 1
        fi
        if ! mv "$STAGED" "$TARGET"; then
          echo "放入新版本失败，恢复旧版本"; mv "$BACKUP" "$TARGET"; open "$TARGET"; exit 1
        fi
        rm -rf "$BACKUP"
        /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null
        open "$TARGET"
        echo "[$(date '+%F %T')] 替换完成"
        """

        do {
            try FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let scriptURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("FinderWand-relaunch-\(UUID().uuidString).sh")
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = [scriptURL.path,
                                 String(ProcessInfo.processInfo.processIdentifier),
                                 target.path,
                                 staged.path,
                                 logURL.path]
            try process.run()
        } catch {
            throw InstallError.message("无法启动替换脚本：\(error.localizedDescription)")
        }

        UserDefaults.standard.set(AppInfo.releaseTag ?? AppInfo.shortVersion, forKey: updatedFromKey)
        UserDefaults.standard.synchronize()
        NSApp.terminate(nil)
    }
}
