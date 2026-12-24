import Foundation
import UniformTypeIdentifiers

/// 契约 v2 的结构化上下文（DESIGN.md 6.2 / 6.3）
///
/// 一次「构建菜单」或「执行动作」对应一份上下文，由主 App 构造并序列化为 JSON 临时文件，
/// 文件路径经 `FW_CONTEXT_FILE` 传给插件脚本；结构化信息以该 JSON 为准，
/// `FW_*` 环境变量只是高频标量的便利视图。
///
/// 分层约定：`menuKind` / `target` / `phase` / `selected` / `entry` / `requestId` 为强保证项，
/// `windowDir` / `appearance` / 文件属性为尽力而为；插件只对强保证项做关键分支。
struct FWContext: Codable, Equatable {

    /// 上下文契约版本，与插件元信息 `schema` 对齐
    /// 基础字段声明为 var：动作期上下文在构建期上下文之上覆盖 `phase` / `requestId` 等字段，
    /// 元信息层与插件信息在构造完成、写文件前补齐（见 `FWContextFile.make`）。
    var schema: Int
    var requestId: String
    /// `build` / `action`
    var phase: String
    /// `contextMenu` / `toolbar`
    var entry: String
    /// `items` / `container` / `sidebar` / `toolbarItemMenu` / `toolbar` / `unknown`
    var menuKind: String
    /// 被 Control-click 项目的路径；空白处右键时为 nil
    var target: String?
    var targetDir: String?
    /// 目标路径不存在时为 nil（尽力而为，避免把「未知」误报成「不是目录」）
    var targetIsDirectory: Bool?
    /// 无损路径数组，取代 v1 以换行拼接的 `FW_SELECTED_PATHS`
    var selected: [String]
    /// 与 selected 同序的尽力而为文件属性；读取失败时保留 path，其余字段省略
    var items: [Item]
    var selectedCount: Int
    var firstPath: String?
    /// 绝不为空串：targetDir → windowDir → Home
    var cwd: String
    /// `targetDir` / `windowDir` / `home`
    var cwdSource: String
    var windowDir: String?
    var finderWindowID: Int?
    var appearance: String
    /// 构建或动作触发时是否按住 Option；用于插件提供替代菜单交互
    var optionKey: Bool
    /// 动作期上下文相对菜单构建时刻的间隔（毫秒）；无可用构建时刻或走快照兜底时为 nil
    /// 仅存在于上下文 JSON，不进入 `FW_*` 便利视图（DESIGN.md 6.4）
    var contextAgeMs: Int?
    /// `snapshot` 表示扩展 action 中读不到采集值，已退回构建期上下文
    var contextFallback: String?

    /// 插件元信息与应用信息由主 App 在注入前补齐（契约 v2 的元信息层）
    var plugin: PluginInfo?
    var app: HostInfo?

    struct PluginInfo: Codable, Equatable {
        let id: String
        let version: String?
        let dir: String
    }

    struct Item: Codable, Equatable {
        let path: String
        let isDirectory: Bool?
        let fileExtension: String?
        let size: Int?
        let uti: String?
        let tags: [String]?

        enum CodingKeys: String, CodingKey {
            case path
            case isDirectory
            case fileExtension = "extension"
            case size
            case uti
            case tags
        }
    }

    struct HostInfo: Codable, Equatable {
        let version: String
        let channel: String
        let configDir: String
        let pluginsDir: String
        let logPath: String
    }

    private enum CodingKeys: String, CodingKey {
        case schema, requestId, phase, entry, menuKind, target, targetDir, targetIsDirectory
        case selected, items, selectedCount, firstPath, cwd, cwdSource, windowDir, finderWindowID, appearance, optionKey
        case contextAgeMs, contextFallback, plugin, app
    }

    /// 从扩展侧 build / action 请求 JSON 构造上下文。
    /// 只读 IPC 字段并做 O(1) 派生，不做异步富化或文件遍历。
    init?(request: [String: Any]) {
        guard let requestId = request[FWIPC.RequestKey.id] as? String else { return nil }

        self.schema = 2
        self.requestId = requestId
        self.phase = request[FWIPC.RequestKey.phase] as? String ?? FWIPC.Phase.build
        self.entry = request[FWIPC.RequestKey.entry] as? String ?? FWIPC.Entry.contextMenu
        self.menuKind = request[FWIPC.RequestKey.menuKind] as? String ?? FWIPC.MenuKind.unknown
        // NSNull / 缺字段都归为 nil：空白处右键没有「被点击的项目」
        self.target = request[FWIPC.RequestKey.target] as? String
        self.selected = request[FWIPC.RequestKey.selected] as? [String] ?? []
        self.items = self.selected.map(Self.enrichedItem)
        self.windowDir = request[FWIPC.RequestKey.windowDir] as? String
        self.finderWindowID = request["finderWindowID"] as? Int
        self.appearance = request[FWIPC.RequestKey.appearance] as? String ?? "light"
        self.optionKey = request[FWIPC.RequestKey.optionKey] as? Bool ?? false

        var isDirectory: ObjCBool = false
        if let target, FileManager.default.fileExists(atPath: target, isDirectory: &isDirectory) {
            self.targetIsDirectory = isDirectory.boolValue
            self.targetDir = isDirectory.boolValue
                ? target
                : (target as NSString).deletingLastPathComponent
        } else {
            self.targetIsDirectory = nil
            // 路径不存在时仍按「非目录」派生父目录，保证 cwd 有可用值
            self.targetDir = target.map { ($0 as NSString).deletingLastPathComponent }
        }

        self.selectedCount = selected.count
        self.firstPath = selected.first

        if let targetDir, !targetDir.isEmpty {
            self.cwd = targetDir
            self.cwdSource = "targetDir"
        } else if let windowDir, !windowDir.isEmpty {
            self.cwd = windowDir
            self.cwdSource = "windowDir"
        } else {
            self.cwd = FWIPC.realHomeDirectory
            self.cwdSource = "home"
        }
    }

    /// 兼容已生成但尚未包含 `items` 的早期 v2 上下文文件。
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schema = try values.decode(Int.self, forKey: .schema)
        requestId = try values.decode(String.self, forKey: .requestId)
        phase = try values.decode(String.self, forKey: .phase)
        entry = try values.decode(String.self, forKey: .entry)
        menuKind = try values.decode(String.self, forKey: .menuKind)
        target = try values.decodeIfPresent(String.self, forKey: .target)
        targetDir = try values.decodeIfPresent(String.self, forKey: .targetDir)
        targetIsDirectory = try values.decodeIfPresent(Bool.self, forKey: .targetIsDirectory)
        selected = try values.decode([String].self, forKey: .selected)
        items = try values.decodeIfPresent([Item].self, forKey: .items)
            ?? selected.map(Self.enrichedItem)
        selectedCount = try values.decode(Int.self, forKey: .selectedCount)
        firstPath = try values.decodeIfPresent(String.self, forKey: .firstPath)
        cwd = try values.decode(String.self, forKey: .cwd)
        cwdSource = try values.decode(String.self, forKey: .cwdSource)
        windowDir = try values.decodeIfPresent(String.self, forKey: .windowDir)
        finderWindowID = try values.decodeIfPresent(Int.self, forKey: .finderWindowID)
        appearance = try values.decode(String.self, forKey: .appearance)
        optionKey = try values.decodeIfPresent(Bool.self, forKey: .optionKey) ?? false
        contextAgeMs = try values.decodeIfPresent(Int.self, forKey: .contextAgeMs)
        contextFallback = try values.decodeIfPresent(String.self, forKey: .contextFallback)
        plugin = try values.decodeIfPresent(PluginInfo.self, forKey: .plugin)
        app = try values.decodeIfPresent(HostInfo.self, forKey: .app)
    }

    func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> FWContext {
        try JSONDecoder().decode(FWContext.self, from: data)
    }

    /// 主 App 侧同步富化；扩展仍只负责采集路径，不在 menu(for:) 中做文件属性查询。
    private static func enrichedItem(path: String) -> Item {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .fileSizeKey, .contentTypeKey, .tagNamesKey
        ]
        let values = try? url.resourceValues(forKeys: keys)
        let fileExtension = url.pathExtension.isEmpty ? nil : url.pathExtension
        return Item(path: path,
                    isDirectory: values?.isDirectory,
                    fileExtension: fileExtension,
                    size: values?.fileSize,
                    uti: values?.contentType?.identifier,
                    tags: values?.tagNames)
    }
}
