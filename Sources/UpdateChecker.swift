import Foundation

/// 新版本信息
struct UpdateInfo {
    /// 版本号，如 1.4.0
    let version: String
    /// 更新说明（Markdown）
    let notes: String
    /// dmg 安装包下载地址
    let downloadURL: URL?
    /// dmg 对应的 .sha256 校验文件地址
    let checksumURL: URL?
    /// Release 页地址
    let pageURL: URL
}

/// 检查更新结果
enum UpdateCheckResult {
    /// 已是最新
    case upToDate
    /// 有新版本
    case updateAvailable(UpdateInfo)
    /// 检查失败
    case failed(String)
}

/// 更新检查：正式版只查询最新正式 Release；测试版查询 Release 列表，以便升级到后续 RC 或同版本正式版。
/// 有新版本时可交给 `UpdateInstaller` 一键下载安装。
final class UpdateChecker {

    static let shared = UpdateChecker()

    /// 启动后首次自动检查的延迟（秒），避开开机时网络尚未就绪
    private let initialCheckDelay: TimeInterval = 30

    /// 已提醒过的最新版本（UserDefaults 键），同一版本只提醒一次
    private let notifiedVersionKey = "FWLastNotifiedUpdateVersion"

    private var timer: Timer?
    private var initialWork: DispatchWorkItem?

    /// 自动检查发现更新时的处理方；由菜单栏控制器注入，统一进入「软件更新」窗口
    var onAutomaticCheck: (() -> Void)?

    /// 开始自动静默检查：发现新版本时发一条系统通知（点击后弹出更新窗口），已是最新或失败时不打扰
    /// 本地开发构建（channel 为 dev）版本号不代表发布版本，不做自动检查。
    func startAutomaticChecks() {
        restartAutomaticChecks()
    }

    func restartAutomaticChecks() {
        initialWork?.cancel()
        timer?.invalidate()
        timer = nil
        guard AppInfo.channel != "dev", AppSettings.shared.automaticUpdateChecks else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.checkSilently()
            let interval = TimeInterval(AppSettings.shared.updateCheckIntervalDays * 24 * 60 * 60)
            self.timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.checkSilently()
            }
        }
        initialWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + initialCheckDelay, execute: work)
    }

    /// 自动检查：交给菜单栏控制器处理（发现可用版本才打开窗口，跳过的版本不再提醒）；
    /// 未注入处理方时退回系统通知。
    private func checkSilently() {
        if let onAutomaticCheck {
            onAutomaticCheck()
            return
        }
        check { [weak self] result in
            guard let self = self, case let .updateAvailable(update) = result else { return }
            guard AppSettings.shared.skippedUpdateVersion != update.version else { return }
            let releaseIdentifier = update.pageURL.absoluteString
            guard UserDefaults.standard.string(forKey: self.notifiedVersionKey) != releaseIdentifier else { return }

            UserDefaults.standard.set(releaseIdentifier, forKey: self.notifiedVersionKey)
            UserNotifier.notify(title: "FinderWand 有新版本 v\(update.version)",
                                body: "点击查看更新说明，可一键安装。",
                                action: Self.showUpdateAction)
        }
    }

    /// 检查更新，结果回调在主线程
    func check(completion: @escaping (UpdateCheckResult) -> Void) {
        let includesPreviews = AppInfo.channel == "beta" || AppSettings.shared.receivePreviewUpdates
        let api = includesPreviews ? AppInfo.releasesAPI : AppInfo.latestReleaseAPI
        var request = URLRequest(url: api)
        request.setValue("FinderWand", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        URLSession.shared.dataTask(with: request) { data, response, error in
            let result = Self.makeResult(data: data, response: response, error: error, includesPreviews: includesPreviews)
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    /// 解析 API 响应得出结果
    private static func makeResult(data: Data?, response: URLResponse?, error: Error?, includesPreviews: Bool) -> UpdateCheckResult {
        if let error = error {
            return .failed(error.localizedDescription)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let errorJSON = object as? [String: Any]

        if status == 404 {
            return .failed("未找到可用发布。")
        }

        guard (200 ... 299).contains(status) else {
            let message = (errorJSON?["message"] as? String) ?? "HTTP \(status)"
            if status == 403, message.localizedCaseInsensitiveContains("rate limit") {
                return .failed("暂时无法检查更新，请稍后重试。")
            }
            return .failed("检查更新失败：\(message)")
        }

        guard let object = object else {
            return .failed("无法解析更新信息")
        }
        guard let json = UpdateReleaseSelector.select(
            from: object,
            currentVersion: AppInfo.shortVersion,
            currentChannel: AppInfo.channel,
            currentTag: AppInfo.releaseTag,
            includesPreviews: includesPreviews
        ), let tag = json["tag_name"] as? String else {
            return .upToDate
        }
        let latestVersion = UpdateReleaseSelector.normalizeVersion(tag)

        var notes = (json["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        #if DEBUG
        // 调试：`defaults write <开发版 BundleID> FWDebugReleaseNotes -string "<Markdown>"` 覆盖更新说明，便于看排版
        if let debugNotes = UserDefaults.standard.string(forKey: "FWDebugReleaseNotes") { notes = debugNotes }
        #endif
        let pageURL = (json["html_url"] as? String).flatMap { URL(string: $0) } ?? AppInfo.repositoryURL
        let assets = assetURLs(from: json)
        let dmgName = assets.keys.first { $0.hasSuffix(".dmg") }

        return .updateAvailable(UpdateInfo(version: latestVersion,
                                           notes: notes,
                                           downloadURL: dmgName.flatMap { assets[$0] },
                                           checksumURL: dmgName.flatMap { assets[$0 + ".sha256"] },
                                           pageURL: pageURL))
    }

    /// 通知点击动作：弹出检查更新窗口（由菜单栏控制器注册处理）
    static let showUpdateAction = "showUpdate"

    /// assets 的「文件名 → 下载地址」
    private static func assetURLs(from json: [String: Any]) -> [String: URL] {
        let assets = json["assets"] as? [[String: Any]] ?? []
        var result: [String: URL] = [:]
        for asset in assets {
            if let name = asset["name"] as? String,
               let urlString = asset["browser_download_url"] as? String,
               let url = URL(string: urlString) {
                result[name] = url
            }
        }

        return result
    }

}
