import AppKit
import Sparkle

/// 配置了更新清单和公钥的宿主使用 Sparkle。
@MainActor
final class SparkleUpdater: NSObject, SPUUpdaterDelegate {
    static let shared = SparkleUpdater()

    private var controller: SPUStandardUpdaterController?
    private var canInstall: (() -> Bool)?

    static var isConfigured: Bool {
        guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: feed), let host = url.host, !host.isEmpty,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              Data(base64Encoded: key)?.count == 32 else { return false }
        #if DEBUG
        if url.scheme == "http", host == "localhost" { return true }
        #endif
        return url.scheme == "https"
    }

    func start(canInstall: @escaping () -> Bool) {
        guard Self.isConfigured, controller == nil else { return }
        self.canInstall = canInstall
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        controller.startUpdater()
        updateSchedule()
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    func updateSchedule() {
        guard let updater = controller?.updater else { return }
        updater.automaticallyChecksForUpdates = AppInfo.channel != "dev" && AppSettings.shared.automaticUpdateChecks
        updater.updateCheckInterval = TimeInterval(AppSettings.shared.updateCheckIntervalDays * 86_400)
        updater.resetUpdateCycleAfterShortDelay()
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        AppInfo.channel == "beta" || AppSettings.shared.receivePreviewUpdates ? ["beta"] : []
    }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        canInstall?() == true
    }
}
