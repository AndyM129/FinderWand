import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Finder 工具栏按钮（启动器 App）的生成与管理（主 App 侧）
///
/// 每个声明了 `entries: [toolbar]` 的插件对应一个启动器：
/// 新按钮写入当前生效的工具栏 App 目录。
/// 由宿主内置的启动器模板复制而来，写入插件 id、宿主 BundleID、独立 BundleID 与按钮图标后 ad-hoc 重签名。
/// 本机生成的文件不带隔离属性，不会触发「已阻止打开」。
///
/// 图标按模板图片处理：只取图片形状，按当前明暗模式着色；系统切换明暗模式时重绘所有按钮图标。
/// 图标另设为 Finder 自定义图标，避免 macOS 26 给不合规的 App 图标自动补上灰色圆角底板。
final class ToolbarButtonManager {

    static let shared = ToolbarButtonManager()

    /// 已生成的按钮
    struct Button {
        let pluginID: String
        let url: URL
        /// 生成时记下的签名（标题、图标、明暗模式、启动器版本），不一致时需重新生成
        let signature: String
    }

    /// 启动器模板在宿主 Resources 中的名称
    private static let templateName = "FinderWandToolbarLauncher.app"

    /// 启动器内图标文件名（Contents/Resources/<名>.icns）
    private static let iconName = "ToolbarIcon"

    /// 缺省按钮图标（SF Symbol）
    private static let defaultSymbol = "wand.and.stars"

    /// 图标方案标识（含图形占比与 SF Symbol 字重）：变更后会触发已生成按钮原地重新生成
    private static let iconStyle = "custom-icon-4"

    /// 串行处理生成、重绘，避免并发改写同一个 App
    private let queue = DispatchQueue(label: "io.github.andym129.finder-wand.toolbar")

    /// 本次启动生效的生成目录
    var directory: URL {
        AppSettings.shared.effectiveToolbarDirectory
    }

    private var legacyDirectory: URL {
        let hostName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "FinderWand"
        return URL(fileURLWithPath: FWIPC.realHomeDirectory, isDirectory: true)
            .appendingPathComponent("Applications/\(hostName) Toolbar", isDirectory: true)
    }

    /// 记录已生效的生成目录，以便后续切换目录时仍可管理原处的按钮。
    private static let directoriesKey = "FWToolbarLauncherDirectories"
    private var knownDirectories: [URL] = []

    /// 开始工作：启动时同步一次，并在系统切换明暗模式时重绘按钮图标
    func start() {
        guard knownDirectories.isEmpty else { return }
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: Self.directoriesKey) ?? []
        knownDirectories = ([directory, legacyDirectory] + saved.compactMap(AppSettings.resolveDirectory))
            .reduce(into: []) { directories, url in
                if !directories.contains(where: { $0.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() }) {
                    directories.append(url)
                }
            }
        defaults.set(knownDirectories.map(\.path), forKey: Self.directoriesKey)
        DistributedNotificationCenter.default().addObserver(self,
                                                            selector: #selector(appearanceChanged),
                                                            name: Notification.Name("AppleInterfaceThemeChangedNotification"),
                                                            object: nil)
        syncInBackground()
    }

    @objc private func appearanceChanged() {
        // 系统通知早于 App 外观更新，稍等再读当前明暗模式
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.syncInBackground()
        }
    }

    // MARK: - 查询

    /// 列出已生成的按钮（按 Info.plist 里记录的插件 id 识别，不依赖文件名）
    func buttons() -> [Button] {
        return knownDirectories.flatMap(buttons(in:))
    }

    private func buttons(in directory: URL) -> [Button] {
        guard let hostID = Bundle.main.bundleIdentifier else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? []
        return urls
            .filter { $0.pathExtension == "app" && (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                guard
                    let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
                    info["FWHostBundleID"] as? String == hostID,
                    let pluginID = info["FWToolbarPluginID"] as? String,
                    info["CFBundleIdentifier"] as? String == "\(hostID).toolbar.\(Self.bundleIDComponent(pluginID))"
                else { return nil }

                return Button(pluginID: pluginID, url: url, signature: info["FWToolbarSignature"] as? String ?? "")
            }
    }

    func button(for pluginID: String) -> Button? {
        let matches = buttons().filter { $0.pluginID == pluginID }
        let current = directory.resolvingSymlinksInPath().path
        return matches.first {
            $0.url.deletingLastPathComponent().resolvingSymlinksInPath().path == current
                && usesPluginIDName($0.url, pluginID: pluginID)
        } ?? matches.first
    }

    // MARK: - 同步

    /// 在后台原地更新签名不一致的按钮
    func syncInBackground(completion: (() -> Void)? = nil) {
        let isDark = Self.isDarkMode()
        queue.async {
            self.sync(isDark: isDark)
            if let completion = completion { DispatchQueue.main.async(execute: completion) }
        }
    }

    private func sync(isDark: Bool) {
        let plugins = Dictionary(PluginService.shared.installedPlugins().map { ($0.id, $0) },
                                 uniquingKeysWith: { first, _ in first })

        for button in buttons() {
            // 切换目录或磁盘离线时，插件可能暂时无法枚举。
            guard let plugin = plugins[button.pluginID], plugin.metadata.entries.contains(.toolbar) else { continue }

            if button.signature != signature(for: plugin, isDark: isDark) {
                _ = generate(plugin: plugin, isDark: isDark, existing: button)
            }
        }
    }

    // MARK: - 生成与移除

    /// 生成结果
    enum GenerateResult {
        case success(URL, created: Bool)
        case failure(String)
    }

    /// 生成（或重新生成）某插件的按钮，回主线程返回结果
    func generateInBackground(plugin: PluginService.InstalledPlugin,
                              completion: @escaping (GenerateResult) -> Void) {
        let isDark = Self.isDarkMode()
        queue.async {
            // 已固定的旧名称按钮留在原处，新命名的按钮在当前目录内替换。
            let existing = self.buttons(in: self.directory).first {
                $0.pluginID == plugin.id && self.usesPluginIDName($0.url, pluginID: plugin.id)
            }
            let result = self.generate(plugin: plugin, isDark: isDark, existing: existing)
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// 移除某插件的按钮（移到废纸篓）
    func remove(pluginID: String, completion: @escaping (Bool) -> Void) {
        queue.async {
            let removed = self.button(for: pluginID).map {
                (try? FileManager.default.trashItem(at: $0.url, resultingItemURL: nil)) != nil
            } ?? false
            DispatchQueue.main.async { completion(removed) }
        }
    }

    func removeUninstalledButtons(pluginID: String) {
        queue.async {
            for button in self.buttons() where button.pluginID == pluginID {
                try? FileManager.default.trashItem(at: button.url, resultingItemURL: nil)
            }
        }
    }

    private func generate(plugin: PluginService.InstalledPlugin, isDark: Bool, existing: Button?) -> GenerateResult {
        if let reason = plugin.metadata.schemaRejection(pluginID: plugin.id) { return .failure(reason) }
        guard plugin.metadata.enabled, plugin.metadata.entries.contains(.toolbar) else {
            return .failure("当前插件未启用或未声明工具栏入口")
        }
        guard let template = Bundle.main.resourceURL?.appendingPathComponent(Self.templateName),
              FileManager.default.fileExists(atPath: template.path) else {
            return .failure("未找到内置的工具栏按钮模板")
        }

        let fileManager = FileManager.default
        let destination = existing?.url ?? directory.appendingPathComponent(appFileName(for: plugin))
        let parent = destination.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        } catch {
            return .failure("创建目录失败：\(error.localizedDescription)")
        }

        // 先在临时目录组装好再替换，失败时不破坏已有按钮
        let staging = parent.appendingPathComponent(".FinderWandToolbar-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: staging) }

        let stagedApp = staging.appendingPathComponent(destination.lastPathComponent)
        do {
            try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
            try fileManager.copyItem(at: template, to: stagedApp)
        } catch {
            return .failure("复制按钮模板失败：\(error.localizedDescription)")
        }

        let displayName = usesPluginIDName(destination, pluginID: plugin.id) ? plugin.id : (plugin.metadata.title ?? plugin.id)
        if let message = configure(app: stagedApp, plugin: plugin, displayName: displayName, isDark: isDark) {
            return .failure(message)
        }

        do {
            if existing != nil {
                guard buttons(in: parent).contains(where: { $0.url.path == destination.path && $0.pluginID == plugin.id }) else {
                    return .failure("原有按钮已移动或被替换，请刷新后重试")
                }
                // 原地替换：路径不变，已拖到工具栏的按钮继续有效
                _ = try fileManager.replaceItemAt(destination, withItemAt: stagedApp)
            } else {
                try fileManager.moveItem(at: stagedApp, to: destination)
            }
        } catch {
            return .failure("写入按钮失败：\(error.localizedDescription)")
        }

        // 通知 Finder 刷新图标，并登记到 LaunchServices
        NSWorkspace.shared.noteFileSystemChanged(destination.path)
        LSRegisterURL(destination as CFURL, true)

        return .success(destination, created: existing == nil)
    }

    /// 改写 Info.plist、写入图标并重签名；失败时返回原因
    private func configure(app: URL, plugin: PluginService.InstalledPlugin, displayName: String, isDark: Bool) -> String? {
        let plistURL = app.appendingPathComponent("Contents/Info.plist")
        guard let info = NSMutableDictionary(contentsOf: plistURL) else { return "读取按钮模板 Info.plist 失败" }

        let hostID = Bundle.main.bundleIdentifier ?? ""
        info["CFBundleIdentifier"] = "\(hostID).toolbar.\(Self.bundleIDComponent(plugin.id))"
        info["CFBundleName"] = displayName
        info["CFBundleDisplayName"] = displayName
        info["CFBundleIconFile"] = Self.iconName
        info.removeObject(forKey: "CFBundleIconName")
        info["FWHostBundleID"] = hostID
        info["FWToolbarPluginID"] = plugin.id
        info["FWToolbarSignature"] = signature(for: plugin, isDark: isDark)

        guard info.write(to: plistURL, atomically: true) else { return "写入按钮 Info.plist 失败" }

        let iconURL = app.appendingPathComponent("Contents/Resources/\(Self.iconName).icns")
        // 启动器模板没有资源文件，Resources 目录需自行创建
        try? FileManager.default.createDirectory(at: iconURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let glyph = glyphImage(for: plugin),
              Self.writeIcns(glyph: glyph, isDark: isDark, to: iconURL) else {
            return "生成按钮图标失败"
        }

        // 改过 Info.plist 与资源后签名失效，需重新 ad-hoc 签名
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["--force", "--sign", "-", "--timestamp=none", app.path]
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return "签名按钮失败：\(error.localizedDescription)"
        }
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            return "签名按钮失败：\(message.trimmingCharacters(in: .whitespacesAndNewlines))"
        }

        // macOS 26 会给不符合圆角方形规范的 App 图标自动补一层灰色底板；
        // 设置 Finder 自定义图标后系统不再补底板，工具栏里只显示图形本身。
        // 自定义图标会写入 resource fork，必须在 codesign 之后设置，否则签名被判含残留而失败。
        if let tinted = Self.tintedImage(glyph: glyph, isDark: isDark) {
            _ = DispatchQueue.main.sync {
                NSWorkspace.shared.setIcon(tinted, forFile: app.path, options: [])
            }
        }

        return nil
    }

    private var appSuffix: String {
        Bundle.main.bundleIdentifier?.contains(".dev.") == true ? ".dev.app" : ".app"
    }

    private func usesPluginIDName(_ url: URL, pluginID: String) -> Bool {
        let filename = url.lastPathComponent
        guard filename.hasSuffix(appSuffix) else { return false }
        let stem = filename.dropLast(appSuffix.count)
        if stem == pluginID { return true }
        let prefix = "\(pluginID) ("
        guard stem.hasPrefix(prefix), stem.hasSuffix(")") else { return false }
        return Int(stem.dropFirst(prefix.count).dropLast()).map { $0 >= 2 } ?? false
    }

    /// 以插件 ID 命名。遇到其他文件占用同名路径时追加编号。
    private func appFileName(for plugin: PluginService.InstalledPlugin) -> String {
        let name = plugin.id
        var candidate = "\(name)\(appSuffix)"
        var collision = 1
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            collision += 1
            candidate = "\(name) (\(collision))\(appSuffix)"
        }

        return candidate
    }

    /// 生成时的签名：任一项变化（含宿主版本，即启动器模板可能更新）都需重新生成
    private func signature(for plugin: PluginService.InstalledPlugin, isDark: Bool) -> String {
        let folder = plugin.entryURL.deletingLastPathComponent()
        let iconMTime = plugin.metadata.toolbarIcon
            .flatMap { Self.pluginFile($0, in: folder) }
            .flatMap { (try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate]) as? Date }
            .map { String(Int($0.timeIntervalSince1970)) } ?? ""
        let hostVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        // 启动器模板可执行文件的修改时间：开发期版本号不变但模板重编译过，也能触发重新生成
        let templateMTime = Bundle.main.resourceURL
            .map { $0.appendingPathComponent("\(Self.templateName)/Contents/MacOS/FinderWandToolbarLauncher") }
            .flatMap { (try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate]) as? Date }
            .map { String(Int($0.timeIntervalSince1970)) } ?? ""

        return [plugin.metadata.title ?? plugin.id,
                plugin.metadata.toolbarIcon ?? "",
                iconMTime,
                isDark ? "dark" : "light",
                AppInfo.shortVersion + "-" + hostVersion,
                templateMTime,
                Self.iconStyle].joined(separator: "|")
    }

    // MARK: - 图标

    /// 按钮图形：`toolbarIcon` 为 `sf:<名>` 时用 SF Symbol，为相对路径时用插件文件夹内的图片，缺省用默认符号
    private func glyphImage(for plugin: PluginService.InstalledPlugin) -> NSImage? {
        let folder = plugin.entryURL.deletingLastPathComponent()

        if let value = plugin.metadata.toolbarIcon {
            if value.hasPrefix("sf:") {
                if let image = Self.symbolImage(String(value.dropFirst(3))) { return image }
            } else if let file = Self.pluginFile(value, in: folder), let image = NSImage(contentsOf: file) {
                return image
            }
        }

        return Self.symbolImage(Self.defaultSymbol)
    }

    private static func symbolImage(_ name: String) -> NSImage? {
        // SF Symbol 字重是离散档位（传入中间值会被吸附到相邻档，实测无法连续微调）。
        // 归一化到 30px 高的线宽：regular 2.49px、medium 2.80px、semibold 3.12px、bold 3.55px；
        // 系统工具栏图标中位数约 3px，取 medium 比系统略细一点点，regular 明显偏细、semibold 略重。
        let configuration = NSImage.SymbolConfiguration(pointSize: 256, weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    /// 插件文件夹内的相对文件；拒绝 `..` 与绝对路径，防穿越
    private static func pluginFile(_ value: String, in folder: URL) -> URL? {
        guard !value.contains(".."), !value.hasPrefix("/") else { return nil }

        let file = folder.appendingPathComponent(value).standardizedFileURL
        guard file.path.hasPrefix(folder.standardizedFileURL.path + "/"),
              FileManager.default.fileExists(atPath: file.path) else { return nil }

        return file
    }

    /// 明暗模式下与 Finder 工具栏系统按钮相近的灰度
    private static func iconColor(isDark: Bool) -> NSColor {
        isDark ? NSColor(white: 0.88, alpha: 1) : NSColor(white: 0.25, alpha: 1)
    }

    /// 与 icns 内容一致的着色图形，用于设置 Finder 自定义图标
    private static func tintedImage(glyph: NSImage, isDark: Bool, pixels: Int = 512) -> NSImage? {
        guard let cg = renderTemplate(glyph: glyph, color: iconColor(isDark: isDark), pixels: pixels) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: pixels, height: pixels))
    }

    /// 把图形按模板图片着色（只用其不透明度），居中绘制，写成多尺寸 icns
    private static func writeIcns(glyph: NSImage, isDark: Bool, to url: URL) -> Bool {
        let color = iconColor(isDark: isDark)
        let sizes = [16, 32, 64, 128, 256, 512, 1024]

        guard let destination = CGImageDestinationCreateWithURL(url as CFURL,
                                                                UTType.icns.identifier as CFString,
                                                                sizes.count,
                                                                nil) else { return false }

        for size in sizes {
            guard let image = renderTemplate(glyph: glyph, color: color, pixels: size) else { return false }
            CGImageDestinationAddImage(destination, image, nil)
        }

        return CGImageDestinationFinalize(destination)
    }

    private static func renderTemplate(glyph: NSImage, color: NSColor, pixels: Int) -> CGImage? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: pixels,
                                         pixelsHigh: pixels,
                                         bitsPerSample: 8,
                                         samplesPerPixel: 4,
                                         hasAlpha: true,
                                         isPlanar: false,
                                         colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0,
                                         bitsPerPixel: 0) else { return nil }

        let canvas = CGFloat(pixels)
        // 图形占画布约 68%，留出边距；与 Finder 工具栏系统图标的视觉尺寸对齐（原先 80% 偏大）
        let box = canvas * 0.68
        let size = glyph.size
        let scale = size.width > 0 && size.height > 0 ? min(box / size.width, box / size.height) : 1
        let drawSize = NSSize(width: size.width * scale, height: size.height * scale)
        let rect = NSRect(x: (canvas - drawSize.width) / 2,
                          y: (canvas - drawSize.height) / 2,
                          width: drawSize.width,
                          height: drawSize.height)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        glyph.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        // 模板着色：保留已绘制像素的不透明度，颜色统一替换
        color.set()
        rect.fill(using: .sourceIn)
        NSGraphicsContext.restoreGraphicsState()

        return rep.cgImage
    }

    // MARK: - 工具

    /// 当前是否为深色模式
    static func isDarkMode() -> Bool {
        let read = { NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
        return Thread.isMainThread ? read() : DispatchQueue.main.sync(execute: read)
    }

    /// BundleID 只允许字母、数字、`-`、`.`，其余字符替换为 `-`
    static func bundleIDComponent(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        return String(value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
    }
}
