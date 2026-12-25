import AppKit
import Sparkle

/// 配置了更新清单和公钥的宿主使用 Sparkle。
@MainActor
final class SparkleUpdater: NSObject, SPUUpdaterDelegate {
    static let shared = SparkleUpdater()

    private var controller: SPUStandardUpdaterController?
    private var canInstall: (() -> Bool)?
    private var configurationError: NSError?

    private static var isConfigured: Bool {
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
        guard controller == nil else { return }
        self.canInstall = canInstall
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        guard Self.isConfigured else {
            configurationError = NSError(domain: "FinderWand.Update", code: 1, userInfo: [
                NSLocalizedDescriptionKey: NSLocalizedString("update.configuration.missing", comment: "缺少更新配置时的提示"),
                NSLocalizedRecoverySuggestionErrorKey: NSLocalizedString("update.configuration.recovery", comment: "缺少更新配置时的下载指引")
            ])
            return
        }
        do {
            try controller.updater.start()
            updateSchedule()
        } catch {
            configurationError = error as NSError
        }
    }

    func checkForUpdates() {
        guard let controller else { return }
        if let configurationError {
            controller.userDriver.showUpdaterError(configurationError, acknowledgement: {})
        } else {
            controller.checkForUpdates(nil)
        }
    }

    func updateSchedule() {
        guard configurationError == nil, let updater = controller?.updater else { return }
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
