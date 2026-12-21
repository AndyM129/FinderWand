import Foundation

/// 在哪个终端里运行命令（`terminal=` 参数）
enum TerminalChoice: Equatable {
    /// `terminal=true`：按菜单栏「终端应用」设置
    case followSetting
    /// `terminal=<id>`：固定用某个终端驱动的 id（新增终端无需改动本解析器）
    case specific(String)

    /// 只做语法解析；id 是否已注册交给 `TerminalDriverRegistry.resolve` 判断，未注册视为后台执行
    init?(parameter: String?) {
        guard let parameter, !parameter.isEmpty else { return nil }

        switch parameter.lowercased() {
        case "true": self = .followSetting
        case "false": return nil
        default: self = .specific(parameter.lowercased())
        }
    }
}

/// 在终端运行时与 Finder 窗口分屏的方向（`split=` 参数，需配合 `terminal=`）
enum SplitDirection: String, Equatable {
    /// 竖直方向（上下分屏）：Finder 在上、终端在下，`split=true` / `split=vertical`
    case vertical
    /// 水平方向（左右分屏）：Finder 在左、终端在右，`split=horizontal`
    case horizontal
    /// 当前屏幕居中显示终端，不调整 Finder 窗口，`split=center`
    case center

    /// 解析 `split=` 的值；不识别的值（含 `false`）视为不分屏
    init?(parameter: String?) {
        switch parameter?.lowercased() {
        case "true", "vertical": self = .vertical
        case "horizontal": self = .horizontal
        case "center": self = .center
        default: return nil
        }
    }
}

/// 点击执行的命令
struct BashCommand {
    /// 可执行文件路径；为空表示只打开终端并 cd 到当前目录（仅 `terminal=` 时出现）
    let path: String
    /// 顺序参数（param0..paramN）
    let args: [String]
    /// 在终端中运行时为终端选择；nil 表示后台静默执行
    let terminal: TerminalChoice?
    /// 后台执行失败（退出码非 0）时是否发系统通知；`notify=false` 关闭
    let notifyOnFailure: Bool
    /// 命令成功后，是否把 NUL 结尾的标准输出作为文件路径交给 Finder 选中并进入重命名
    let finderRename: Bool
/// 在终端运行时的窗口布局；nil 表示不调整窗口，后台执行时忽略
    var split: SplitDirection? = nil
}

/// 菜单项动作
enum PluginAction {
    /// 执行命令
    case bash(BashCommand)
    /// 打开链接
    case href(String)
}

/// 解析后的菜单节点（构建期用引用类型，便于按深度拼装树）
final class MenuNode {
    var title: String
    var isSeparator: Bool
    var enabled: Bool
    var action: PluginAction?
    var children: [MenuNode] = []

    /// `primary=true` 的工具栏默认动作标记
    var isPrimary = false

    /// SF Symbol 图标名（sfimage=）
    var sfimage: String?

    /// 图片（image=）：插件文件夹内的相对路径，或 base64 编码的图片数据
    var image: String?

    /// 工具栏菜单文字样式。
    var fontStyle: String?

    /// 解析后的菜单图标 PNG 数据（base64），由主 App 按 `image` 生成后传给扩展
    var imageData: String?

    /// 所属插件的显示名，由主 App 构建时填入，用于失败通知
    var pluginName: String?

    /// 所属插件元信息，由主 App 构建时填入，动作执行时用于 `FW_PLUGIN_*` 便利视图
    var pluginInfo: FWContext.PluginInfo?

    init(title: String, isSeparator: Bool = false, enabled: Bool = true, action: PluginAction? = nil) {
        self.title = title
        self.isSeparator = isSeparator
        self.enabled = enabled
        self.action = action
    }
}

/// 插件输出解析器（xbar 风格精简子集）
///
/// 协议约定（见 docs 与 PRD）：
///   - 每个非空行是一个菜单项。
///   - 层级用前导 `--` 对表示：无前缀为一级，`--` 为二级，`----` 为三级，依此类推。
///   - 纯 `-` 且长度 ≥3 的行是分隔线；`---` 为一级分隔线，`-----` 为二级，依此类推。
///   - 标题与参数用 ` | ` 分隔，参数为 `key=value`（value 可用双引号包裹）：
///       - `bash=<可执行路径>`（或 `shell=`）与 `param0..paramN=<arg>` 表示点击执行的命令与参数。
///       - `terminal=true` 表示在终端中运行（可见输出），用哪个终端按菜单栏「终端应用」设置；
///         `terminal=iterm` / `terminal=terminal` 固定用 iTerm / 系统「终端」。默认后台静默执行。
///         只写 `terminal=`、不写 `bash=` 时，只打开终端并 cd 到当前目录。
///       - `notify=false` 表示后台执行失败时不发系统通知（默认退出码非 0 时通知）。
///       - `finderRename=true` 表示后台命令成功后，标准输出必须是一个 NUL 结尾的绝对路径；
///         宿主会在 Finder 中选中该文件并发送 Return 进入系统原生重命名模式。
///       - `split=true|vertical|horizontal` 配合 `terminal=`：在新终端窗口运行，并与 Finder 窗口按方向等分屏幕
///         （`true` / `vertical` 上下分屏，`horizontal` 左右分屏）；`split=center` 在当前屏幕居中显示终端，不调整 Finder。
///       - `href=<url>` 表示点击打开链接。
///       - `disabled=true` 表示不可点击（置灰）。
///       - `primary=true` 标记工具栏普通点击优先直接执行的一级动作；⌥ 点击仍显示完整菜单。
///       - `sfimage=<SF Symbol 名>` 为菜单项加图标（图标会按当前深浅色着色）。
///       - `image=<插件文件夹内的相对路径 | base64 图片>` 为菜单项加图片（原样显示，16pt），与 `sfimage` 同时给出时优先用 `image`。
///   - 脚本输出为空即不贡献任何菜单项（实现条件显示/隐藏）。
///
/// Finder Sync 限制（经确认）：右键菜单仅保留 `title`/`action`/`image`/`enabled`/`tag`/`state`/
/// `indentationLevel` 与子菜单；不支持 `attributedTitle`（即无法设置文本颜色/字体），
/// 也不支持原生分隔线（`NSMenuItem.separator()` 会显示为空行）。因此本实现不提供 color/font，
/// 分隔线以一条禁用的灰色横线模拟。
enum PluginOutputParser {

    /// 解析脚本输出为菜单节点树
    static func parse(_ output: String) -> [MenuNode] {
        var flat: [(depth: Int, node: MenuNode)] = []

        for rawLine in output.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            // 分隔线：全为 '-' 且长度 >= 3
            if trimmed.count >= 3, trimmed.allSatisfy({ $0 == "-" }) {
                let depth = max(0, (trimmed.count - 3) / 2)
                flat.append((depth, MenuNode(title: "", isSeparator: true, enabled: false)))
                continue
            }

            // 计算层级：前导 '--' 对
            var rest = Substring(rawLine)
            while rest.first == " " { rest = rest.dropFirst() }
            var depth = 0
            while rest.hasPrefix("--") {
                depth += 1
                rest = rest.dropFirst(2)
            }
            while rest.first == " " { rest = rest.dropFirst() }

            flat.append((depth, parseItem(String(rest))))
        }

        return buildTree(flat)
    }

    /// 解析单个条目（标题 + 参数）
    private static func parseItem(_ content: String) -> MenuNode {
        let parts = content.components(separatedBy: " | ")
        let title = parts[0].trimmingCharacters(in: .whitespaces)
        let node = MenuNode(title: title)

        guard parts.count > 1 else { return node }

        let params = parseParams(parts[1])
        if params["disabled"] == "true" {
            node.enabled = false
        }
        node.isPrimary = params["primary"] == "true"

        node.sfimage = params["sfimage"]
        node.image = params["image"]
        node.fontStyle = params["font"]?.lowercased()

        if let href = params["href"] {
            node.action = .href(href)
        } else if let bash = params["bash"] ?? params["shell"] {
            node.action = .bash(BashCommand(path: bash,
                                            args: collectPositionalParams(params),
                                            terminal: TerminalChoice(parameter: params["terminal"]),
                                            notifyOnFailure: params["notify"] != "false",
                                            finderRename: params["finderRename"] == "true",
                                            split: SplitDirection(parameter: params["split"])))
        } else if let terminal = TerminalChoice(parameter: params["terminal"]) {
            // 只有 terminal=、没有 bash=：打开终端并 cd 到当前目录，不执行命令
            node.action = .bash(BashCommand(path: "",
                                            args: [],
                                            terminal: terminal,
                                            notifyOnFailure: params["notify"] != "false",
                                            finderRename: false,
                                            split: SplitDirection(parameter: params["split"])))
        }

        return node
    }

    /// 收集 param0, param1, ... 顺序参数
    private static func collectPositionalParams(_ params: [String: String]) -> [String] {
        var args: [String] = []
        var index = 0
        while let value = params["param\(index)"] {
            args.append(value)
            index += 1
        }

        return args
    }

    /// 解析参数串为键值对，支持双引号包裹的值
    private static func parseParams(_ string: String) -> [String: String] {
        var tokens: [String] = []
        var current = ""
        var inQuote = false

        for ch in string {
            if ch == "\"" {
                inQuote.toggle()
                continue
            }
            if ch == " " && !inQuote {
                if !current.isEmpty { tokens.append(current); current = "" }
                continue
            }
            current.append(ch)
        }
        if !current.isEmpty { tokens.append(current) }

        var result: [String: String] = [:]
        for token in tokens {
            guard let eq = token.firstIndex(of: "=") else { continue }
            let key = String(token[..<eq])
            let value = String(token[token.index(after: eq)...])
            result[key] = value
        }

        return result
    }

    /// 按深度把扁平列表拼装为树
    private static func buildTree(_ flat: [(depth: Int, node: MenuNode)]) -> [MenuNode] {
        let root = MenuNode(title: "")
        var stack: [(depth: Int, node: MenuNode)] = [(-1, root)]

        for entry in flat {
            while let last = stack.last, last.depth >= entry.depth {
                stack.removeLast()
            }
            stack.last?.node.children.append(entry.node)
            stack.append((entry.depth, entry.node))
        }

        return root.children
    }
}
