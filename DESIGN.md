# 1、文档说明

> 本文档是 FinderWand 的设计方案文档，持续更新维护。记录整体架构现状，以及各项功能的设计结论与关键取舍，作为实现时的依据。需求与目标见 `PRD.md`，任务拆解与进展见 `Plans & Progress.md`。

# 2、整体架构（现状）

## 2.1、两进程模型

- 主 App（非沙箱，`LSUIElement` 菜单栏应用）：负责菜单栏 UI、遍历并执行插件脚本、解析输出、执行动作、检查更新与开机自启。
- Finder Sync 扩展（沙箱 appex）：监控根目录 `/`，在 `menu(for:)` 内构建右键菜单；扩展不读插件目录、不执行脚本，全部委托主 App。
- 选型原因：只有 Finder Sync Extension 能满足「任意路径、每次右键动态生成多级菜单」，而该扩展被系统强制沙箱。

## 2.2、IPC 通道

- 所有 IPC 文件位于「扩展沙箱容器」内（扩展读写自己容器无需额外权限，非沙箱主 App 可读写该路径）。
- 构建菜单：扩展写 build 请求并轮询 build 响应（超时 `FWIPC.buildTimeout` = 2.5s，轮询间隔 5ms），主 App 收到 Darwin 通知后跑脚本、解析、写响应。扩展超时后撤回未被取走的请求；主 App 新请求优先处理，丢弃已超过 2.5s 的过期请求，并清理无人取走的响应。
- 执行动作：扩展写 action 请求（携带 action 中重采样的上下文值）并发 Darwin 通知，主 App 构造 `phase=action` 的新上下文，在独立并发队列执行对应动作（bash / terminal / href），不阻塞后续菜单构建；结果由串行 `logQueue` 写 `~/.config/FinderWand/logs/run-YYYY-MM-DD.001.jsonl`（每行一个 JSON 对象，见 6.4 / 6.6）。
- 请求与响应文件一律原子写入，避免对方读到半截 JSON。
- 共享常量与路径推导集中在 `Shared/FWIPC.swift`，同时编入两个 target。

## 2.3、右键菜单构建流程

- v2.3.0 起，扩展在 `menu(for:)` 中先根据宿主和 Finder Sync 扩展的运行状态决定菜单归属。开发版的宿主与扩展可用时优先，其次是分发版。正在处理回调的扩展视为可用，对端仅在系统已启动其扩展进程时参与。非当前版本直接返回空菜单。
- 主 App `PluginService.buildNodes` 遍历插件目录执行脚本，`PluginOutputParser` 按 xbar 精简协议解析为菜单规格。
- 脚本执行为并行（`DispatchQueue(concurrent)` + `DispatchGroup`），结果按文件名顺序回填保序；构建期单脚本超时默认 1.5s，插件可用元信息 `timeout` 改为 0.1 ~ 2.0s（先 SIGTERM，0.2s 后仍未退出则 SIGKILL）。主 App 在请求创建后 2.3s 截止，到点仍未返回的插件按超时处理，保证扩展 2.5s 内拿到其余插件的菜单。
- 构建期失败提示：超时显示「⚠️ <插件 id>（执行超时）」，非 0 退出码显示「⚠️ <插件 id>（执行失败，退出码 N）」，并把输出写入当日结构化 JSONL 日志；`schema ≠ 2` 的插件不执行，明确给出「⚠️ <id>（需升级到 v2 契约）」提示项；点击提示项打开当日首段。
- 运行日志为按天分段的 JSONL：`logs/run-YYYY-MM-DD.001.jsonl`（首段也带序号），单文件 1 MiB 切段、单条输出 16 KiB 截断、保留 7 天、段数异常只告警不丢日志；字段含 `event` / `phase` / `context` / `contextAgeMs` 等，详见 6.6。（取代 v1 的 `run.log` + `run.log.1` 轮转。）
- 后台动作（`bash=` 且未设 `terminal=`）不设超时，运行到脚本自行结束；退出码非 0 时发系统通知（标题含插件名与菜单项标题，正文为输出首行，点击打开当日日志首段），菜单项写 `notify=false` 时不通知。
- 终端动作：`terminal=true` 按菜单栏「终端应用」设置（`settings.json` 的 `terminalApp`，缺省系统「终端」）；`terminal=<终端 id>` 固定终端；选中的终端未安装时用系统「终端」，未注册的 id 按后台执行处理。主 App 生成一次性脚本并用 `/usr/bin/osascript` 交给终端驱动投递，不经「模拟键入」；osascript 的退出码与输出写入结构化日志（详见 2.6）。
- 脚本输出边执行边读取，输出超过管道缓冲（约 64KB）不会写阻塞；脚本退出后最多再等 0.2s 读完输出，后台子进程继续持有管道时不阻塞菜单构建。
- 入口脚本已有执行权限时不再改写权限。
- 没有可用的运行中宿主时，分发版扩展可用则直接显示「启动 FinderWand」，仅开发版扩展可用则直接显示「启动 FinderWand-Dev」。点击后启动该扩展所在的 App。这条路径跳过菜单 IPC。宿主已经运行时才请求菜单规格，超时显示「菜单暂未响应」，有响应但无插件项时显示「无可用菜单」。

## 2.4、Finder Sync 菜单能力约束

- 右键菜单仅保留 `title` / `action` / `image` / `enabled` / `tag` / `state` / `indentationLevel` / 子菜单。
- `representedObject` 不跨 XPC 存活，改用 `tag` 携带 actionId；`attributedTitle` 不支持，无法设文本颜色/字体；原生分隔线显示为空行（2026-11 复查 Apple 开发者论坛仍无官方方案），用禁用的 `-------------------`（19 个短横线）模拟；模板图不自动适配深浅色，按 `AppleInterfaceStyle` 着色。

## 2.5、插件协议（xbar 精简子集）

- 每行一个菜单项；前导 `--` 对表示层级；纯 `-`（>=3）为分隔线；`标题 | key=value`。
- 支持参数：`bash=` / `paramN=`、`terminal=true|<终端 id>`、`split=` / `splitSize=`、`finderFrame=`、`openWindowFrame=`、`openApp=`、`openTarget=`、`notify=false`、`finderRename=true`、`href=`、`disabled=true`、`sfimage=`、`image=`。
- `finderRename=true` 是宿主提供的受限 Finder 能力：后台命令成功后，其输出必须且只能是一个 NUL 结尾的绝对路径；宿主验证文件存在，再用 Finder 选中文件并向 Finder 进程定向发送 Return。该能力需要 FinderWand 的辅助功能权限，不向插件开放任意按键注入，也不依赖插件子进程的辅助功能授权。
- `terminal=` 不带 `bash=` 时只打开终端并 cd 到当前目录；`split=` 配合 `terminal=` 使用，见第 5 节。
- 脚本运行环境（契约 v2）：结构化上下文由 `FW_CONTEXT_FILE` 指向的 JSON 承载，宿主不注入位置参数、工作目录为 `context.cwd`；高频标量另给 19 个 `FW_*` 便利视图，多选一律读 JSON 的 `selected` 数组。元信息 `schema` 必须为 2，旧契约插件被明确拒绝。完整约定见 6.3 / 6.7。（取代 v1 的 `$1` 当前目录、`$2..` 选中项与 `FW_CURRENT_DIR` / `FW_SELECTED_PATHS`。）
- `image=`：插件文件夹内的相对路径（拒绝 `..` 与绝对路径），或 base64 图片数据（兼容 xbar）。扩展在沙箱里读不到插件目录，由主 App 缩放为 16pt（2x 像素）PNG、base64 传给扩展，按「文件夹 + 取值 + mtime」缓存；原样显示不着色，与 `sfimage=` 同时给出时用 `image=`。
- 脚本不输出任何行即不显示，可用于条件显示/隐藏。

## 2.6、配置存储与终端驱动（2026-12-16 定稿）

- 目录划分：App 配置目录固定为 `~/.config/FinderWand/`，只放 `settings.json`（dev 版 `settings-dev.json`，按 BundleID 区分）、结构化运行日志 `logs/`（`run-YYYY-MM-DD.NNN.jsonl`，按天分段、保留 7 天，见 6.6）与临时上下文文件 `contexts/`（`FW_CONTEXT_FILE` 指向、动作结束后删除，见 6.3）；插件目录默认 `~/.config/FinderWandPlugins/`，由 `pluginsDirectory` 配置，支持 `~` 开头或绝对路径（相对路径视为非法并回退默认）。是否纳入 git 由用户自行决定，App 不初始化仓库。
- `AppSettings`（仅主 App 侧）：只持久化用户可见偏好 `terminalApp` 与 `pluginsDirectory`；串行队列保护内存副本 + 原子写，缺文件/损坏/类型异常一律回退默认，保留 JSON 未知字段便于手改。首次生成时从旧 UserDefaults `FWTerminalApp` 迁移一次。内部状态、调试开关、AppKit 托管项仍留在 UserDefaults。`Shared/FWIPC.swift` 只保留两个 target 共用的 IPC 常量。
- 终端驱动框架：`TerminalDriver` 协议（id / bundleIdentifier / displayName / `supportsSilentLaunch` / `launchScript()` / `splitScript()`）+ `TerminalDriverRegistry.all` 注册表，是终端列表、设置选中项与 `terminal=` 解析的唯一来源。`TerminalApp` 枚举原本身兼配置值、UI 列表、脚本生成三职，现收敛为各驱动自己的实现；新增终端 = 加一个驱动 + 注册表加一行，`PluginService`、`TerminalSplit`、菜单栏与协议解析都不需要改动。无零回显能力的终端可在自己的驱动里退回键入式片段。
- 零回显投递：`TerminalLaunchScript` 把 `cd`、`FW_*` 前缀与真实命令写进临时目录 `fw-<UUID>.command`（0700），脚本末尾自删并 `exec "${SHELL:-/bin/zsh}" -l` 保持交互。iTerm 用 `create window/tab with default profile command` 覆盖 profile 登录命令；系统终端用 `open <.command>`（需先把 `POSIX file` 在 tell 之外转成 alias，否则报 -1728）。二者都不经 `do script` / `write text`，因此没有命令回显与清屏闪烁。
- 脚本回收：执行后自删；osascript 失败时宿主立即删；每次生成前清理超过 10 分钟的残留；极端情况由系统临时目录周期性回收。osascript 成功后不能立即删——投递命令返回时会话可能还没开始执行脚本。
- 已知差异：Terminal.app 打开 `.command` 时会自行回显一行脚本路径（`…fw-xxx.command ; exit;`），不含 `cd`、`FW_*`、命令与参数；iTerm 完全无回显。不再用 `clear` 消除它，避免重新引入闪烁。
- 代价：反转了「刻意不用临时 .command 包装脚本」的历史决策——当时目标是让终端显示真实命令行，现在目标反转为隐藏；命令结束后保持交互由 `exec` 解决。

# 3、插件元信息、目录化与分享安装（2026-07-19 定稿）

## 3.1、目标与背景

- 为后续「插件分享与一键安装」打基础，让每个插件自带展示信息（标题、简介、图标、预览图、版本、作者等）与安装约束。
- 约束：元信息要可读，且不影响脚本执行效率。核心手段是「元信息以注释承载（执行时被 shell 跳过）」且「读取路径与执行路径分离、按 mtime 缓存」。

## 3.2、插件目录结构

- 一个插件 = 一个文件夹，位于插件目录（缺省 `~/.config/FinderWandPlugins/`，见 2.6）下。
- 文件夹名即插件 id，作为运行期身份与去重标识。
- 入口脚本固定 `main.sh`；资源（图标、预览图等）放在同一文件夹内。

```
~/.config/FinderWandPlugins/   # 默认插件目录，可在 settings.json 修改
  git-helper/            # 文件夹名 = 插件 id
    main.sh              # 固定入口，元信息在头部
    README.md            # 该插件的使用说明（可选，给人读）
    preview.png          # 相对资源，随插件分发
    icon.png
```

- README.md（可选）：作为该插件面向用户的使用说明，支持 Markdown，分享/安装时可作为详情展示。它只写「这个插件是干嘛的、怎么用、注意事项」。
- 通用的「输出协议/开发指南」属项目级文档（本文件第 2.5 节），不在每个插件的 README 里重复。
- 说明与元信息分离：机器读的元信息块留在 `main.sh` 头部；人读的说明放 `README.md`。

## 3.3、元信息块格式

- 位置：`main.sh` 头部，紧跟 shebang，以 `# ---` 开启、`# ---` 闭合的注释块。
- 因为是注释，脚本执行时被 shell 跳过，执行开销为零。

```bash
#!/bin/bash
# ---
# schema: 2
# id: git-helper
# title: Git 助手
# description: 常用 Git 快捷操作
# iconUrl: preview.png
# previewUrl: https://example.com/preview.png
# tags: [git, vcs]
# version: 1.0.0
# author: AndyM129
# authorUrl: https://github.com/AndyM129
# minAppVersion: 2.0.0
# enabled: true
# ---

echo "Git 助手 | sfimage=arrow.triangle.branch"
```

注：示例元信息已按 6.7 的契约 v2 同步（`schema` 必须为 2，否则插件被拒绝加载）；本节其余解析规则不变。

## 3.4、受限解析规则

- 定位为「看起来像 YAML 的受限 `key: value` 子集」，自研解析，不引入 YAML 依赖。
- 块必须从文件最顶部（shebang 之后）开始；解析器读到闭合 `# ---` 即停，不读全文。
- 每行 `# key: value`，先去掉行首 `#` 与空白，再取第一个 `:` 前后为 key/value；value 单行。
- `tags` 支持简单内联数组 `[a, b, c]`，按逗号切分去空格，不支持嵌套、不支持带逗号的引号值。
- 未知 key 一律忽略（向后兼容）；缺失字段给兜底（如 `title` 缺省用文件夹名）。

## 3.5、字段规范

| 字段 | 含义 | 说明 |
| --- | --- | --- |
| schema | 元信息格式版本 | 当前为 1，便于以后平滑升级格式 |
| id | 插件唯一标识 | 安装后即文件夹名；须为文件系统安全 slug |
| title | 插件标题 | 缺失兜底用文件夹名 |
| description | 插件简介 | 单行 |
| iconUrl | 图标地址 | 网络图或插件文件夹内相对图 |
| previewUrl | 预览效果图地址 | 网络图或插件文件夹内相对图 |
| tags | 标签 | 内联数组，如 `[git]`、`[git, vcs]` |
| version | 插件版本 | 语义化，如 `1.0.0` |
| author | 作者 | 单行 |
| authorUrl | 作者主页 | 单行 |
| minAppVersion | 最低 App 版本 | 安装时语义化比较，低于则拒绝安装 |
| enabled | 启用开关 | `true` / `false`，缺省视为启用 |
| timeout | 构建右键菜单时的超时（秒） | 缺省 1.5；取值限制在 0.1 ~ 2.0，上限受扩展整体等待 2.5s 约束 |
| entries | 使用方式 | 内联数组，取值 `contextMenu`（Finder 右键菜单，缺省）、`toolbar`（Finder 工具栏按钮），可多选；不认识的取值忽略，全不认识时按缺省 |
| toolbarIcon | 工具栏按钮图标 | 插件文件夹内的相对图片，或 `sf:<SF Symbol 名>`；按模板图片渲染（只取形状、按明暗模式着色），缺省为 `wand.and.stars` |

## 3.6、enabled 语义

- 命名为 `enabled`（是否启用），与「值为 false 则不加载」的语义一致（避免用 `disabled` 造成取值反直觉）。
- 当且仅当存在 `enabled` 且值为 `false` 时，右键菜单逻辑不加载该插件：既不执行 `main.sh`，也不出现在菜单。
- 缺省（未声明）视为 `true`，照常加载。
- 该判断在右键热路径上，靠「路径 + mtime」缓存兜住性能（见 3.9）。

## 3.7、图片路径解析

- 判定：值以 `http://` 或 `https://` 开头视为网络图；否则视为相对路径，基准是该插件文件夹。
- `preview.png` 与 `./preview.png` 均解析到插件文件夹内同名文件。
- 安全：相对路径限制在插件文件夹范围内，拒绝 `..`、绝对路径与任何路径穿越；不满足者当作无图忽略。

## 3.8、id 与安全校验

- `id` 决定安装后落盘文件夹名，必须为文件系统安全 slug（建议小写、`[a-z0-9-_]`、无斜杠无空格）。
- 安装前强制校验：拒绝 `..`、`/`、绝对路径等，防止路径穿越覆盖任意文件。
- 运行期身份以文件夹名为准；若头部 `id` 与文件夹名不一致，以文件夹名为准（`id` 主要用于打包/安装时命名）。

## 3.9、枚举与缓存

- 枚举：列插件目录顶层子文件夹 → 含 `main.sh` 者视为插件 → 读 `main.sh` 头部（按 路径+mtime 缓存）判 `enabled` → 启用者并行执行 `main.sh` → 解析输出构建菜单，按文件夹名排序。
- 顶层散放 `.sh` 静默忽略（不加载）。
- 缓存：元信息与 `enabled` 按「路径 + mtime」缓存，文件未变直接命中，仅新文件或改动文件才重新读头部。

## 3.10、性能影响分析

- 执行成本不变：右键耗时大头是并行执行各 `main.sh`，目录化不改变「跑几个、跑多久」。
- 枚举差异极小：采用固定入口名 `main.sh`，枚举 = 一次列顶层文件夹 + 每个文件夹一次 `stat`（微秒级），与平铺同量级。
- 解析可忽略：`enabled` 与元信息解析按 mtime 缓存，稳定态命中缓存，右键热路径近乎零新增。
- 结论：目录化对执行性能的影响可忽略，取舍应基于架构清晰度与分享体验，而非性能。

## 3.11、兼容性与迁移

- 破坏性变更：只加载插件文件夹，现有顶层 `example.sh` / `demo-*.sh` / `hello.sh` 将停止加载。
- 迁移方式：静默忽略顶层散放 `.sh` 并在文档说明，由用户把脚本迁入各自文件夹（如 `example/main.sh`）。App 不做自动迁移（避免擅自改动用户文件）。

## 3.12、插件管理与新建（菜单栏，已实现）

- 「已安装插件」子菜单：枚举插件文件夹并展示每个插件的标题、id、版本、作者、标签、状态、简介；提供「查看详情」（弹出详情窗口：图标、标题、版本、作者、标签、简介、`previewUrl` 预览图，及作者主页/说明/定位入口）、「启用/停用」（改写 `main.sh` 头部 `enabled`）、「查看说明」（存在 `README.md` 时打开）、「在 Finder 中显示」、「导出为 zip…」（`NSSavePanel` 选位置，`ditto -c -k --keepParent` 打包该插件文件夹，用于分享）、「卸载插件…」（确认后 `FileManager.trashItem` 移到废纸篓，可恢复）。菜单项图标取 `iconUrl`（文件夹内相对图或网络图，网络图磁盘缓存、后台下载），缩放 16pt 并加圆角（约 22.37% 边长，参考 Apple 图标规范）。
- 「新建插件」：优先从插件市场拉取最新 `TemplatePlugin`（`fetchFromMarket`），失败则回退到 App 内置模板（`Resources/TemplatePlugin`，以文件夹引用打入 App 资源）；放入插件目录时同名加时间戳后缀，随后通知并打开该文件夹。
- 菜单栏菜单采用持久 `NSMenu` + `NSMenuDelegate.menuNeedsUpdate`，每次打开前重新枚举，保证启用态等动态信息实时。右键菜单每次右键都实时构建，因此不提供「刷新」菜单项（2026-11-27 移除）。
- 检查更新：除菜单栏手动「检查更新」外，启动 30s 后及之后每 24 小时静默检查一次；发现新版本时发系统通知（点击打开「软件更新」窗口），同一版本只通知一次；已是最新或失败时不打扰。本地开发构建（channel 为 dev）不自动检查。
- 一键更新（`UpdateInstaller`）：URLSession 下载 dmg（不带 `com.apple.quarantine`，因此新版本打开不被 Gatekeeper 拦截）→ 按 Release 资产 `<dmg>.sha256` 校验 → `hdiutil attach` 只读挂载 → 核对 BundleID、`CFBundleShortVersionString`、`codesign --verify --deep --strict` → `ditto` 到目标同目录的 `.FinderWand-update-<版本>.app` → 主 App 退出，辅助 zsh 脚本等进程退出后把旧 App 改名备份、新 App 改名就位、`open` 重新打开，失败时恢复旧 App；日志 `~/Library/Logs/FinderWand/update.log`。运行在 App Translocation 路径、所在目录不可写、本地开发构建时不提供一键更新。
- Release 正文由 CI 用 `scripts/release-notes.sh <版本>` 从 `CHANGELOG.md` 截取对应版本一节。
- 切换启用态、新建插件等操作以系统通知反馈（`UNUserNotificationCenter`，前台通过 willPresent 强制横幅展示）。

## 3.13、待定与后续

- 分享/安装的具体形态已定稿并落地（见第 4 节）：「导出为 zip…」分享、三源安装（市场按 id / 指定仓库 / 本地目录）、冲突时「备份后整体替换 / 覆盖安装」；更新策略复用安装写入与校验逻辑，App 自身升级走 `UpdateInstaller` 一键更新。此项为 2026-07-19 定稿时的待定项，现已闭合。
- 元信息多语言（如 `title.zh` / `title.en`）暂不做，`key` 命名给它留扩展空间。
- 是否引入插件级 `order` 字段控制菜单顺序，暂不做，当前按文件夹名排序。

# 4、安装插件（2026-07-19 定稿）

## 4.1、目标与入口

- 支持三种来源安装插件到本地插件目录，统一产出「暂存目录中的插件文件夹」，再按冲突策略写入。
- 菜单栏「已安装插件」子菜单之后为「安装插件」子菜单，含三项：
  - 从插件市场安装：输入 id，从市场仓库 `AndyM129/FinderWand-Plugins`(默认分支 `master`)拉取根目录下 `<id>` 文件夹。
  - 从指定插件仓库安装：输入 `owner/repo` 或完整 GitHub 地址，拉取整仓，落地文件夹名为仓库名。
  - 从指定目录导入并安装：`NSOpenPanel` 选择本地目录，拷贝到插件目录，落地文件夹名为所选目录名。
- 输入对话框用 `NSAlert` + `EditableTextField`(支持粘贴，见下)；目录选择用 `NSOpenPanel`。

## 4.2、拉取方案

- 只取市场仓库根目录下的 `<id>` 文件夹,不落 git 历史、无需鉴权(依赖仓库公开)。
- 实现:下载 codeload tarball 后用 `tar` 只解出目标子目录:
  - 下载 `https://codeload.github.com/AndyM129/FinderWand-Plugins/tar.gz/refs/heads/master` 到临时文件。
  - `tar -xz -f <tarball> -C <tmp> --strip-components=2 "FinderWand-Plugins-master/<id>"`(顶层 `FinderWand-Plugins-master` 占 1 层 + 子目录 1 层 = strip 2),得到干净的 `<id>` 内容。
  - 为避免 shell 注入,`id` 先做安全校验,tar 以参数数组方式调用(不拼 shell)。
- 拉取为空/失败 → 提示「插件市场中未找到插件 <id>」。

## 4.3、安装校验

- `id`:文件系统安全 slug(小写,`[a-z0-9-_]`,拒绝 `..`/`/`/空格),否则提示非法。
- 合法性:拉取内容须含 `main.sh`,否则提示「非合法插件」。
- 版本:读取拉取到的 `main.sh` 元信息 `minAppVersion`,与当前 App 版本做语义化比较,过低则拒绝安装并提示(校验在实际写入插件目录之前完成,避免无谓备份/覆盖)。

## 4.4、已存在时的冲突处理

目标插件文件夹已存在时,弹窗给三个选项:

- 取消:放弃本次安装。
- 备份后安装(整体替换):先把现有 `<id>` 文件夹用 `ditto -c -k` 压缩为 `<插件目录>/<id>-bak<yyyyMMddHHmmss>.zip`(与插件同级,便于用户解压对比或再次启用),再删除现有文件夹、放入新拉取的完整版本。
- 覆盖安装(overlay):把拉取到的文件逐一覆盖到现有文件夹(同名覆盖),现有的其它文件保持不动,不做备份。

## 4.5、线程与反馈

- 下载/解压/写盘在后台线程执行;冲突弹窗与结果提示回主线程。
- 结果以系统通知反馈(成功/失败/未找到/版本过低),安装成功后刷新「已安装插件」列表。
- 安全:拉取内容为用户主动安装的插件脚本,沿用现有插件信任模型;写入前完成 id 与合法性校验,备份/覆盖仅作用于该插件自己的文件夹。

## 4.6、指定仓库与本地目录来源

- 从指定仓库：解析输入为 `owner/repo`(兼容完整 URL 与 `.git` 后缀)；调用 GitHub API 取 `default_branch`；下载该分支 tarball，用 `tar --strip-components=1 "<repo>-<branch>"` 解出整仓内容到暂存 `<repoName>` 目录；随后走 4.3 校验。落地文件夹名 = 仓库名(须为安全 slug)。
- 从本地目录：`NSOpenPanel` 选目录后，用 `ditto <src> <staged/<dirName>>` 拷贝到暂存，再走 4.3 校验。落地文件夹名 = 所选目录名。
- 三种来源产出的暂存目录一致，之后复用同一套「全新安装 / 备份后整体替换 / 覆盖安装」写入与冲突处理逻辑（4.4）。
- 粘贴支持：菜单栏 App 无主菜单，`NSAlert` 内普通 `NSTextField` 收不到 Cmd+V，改用 `EditableTextField`(重写 `performKeyEquivalent` 派发剪切/复制/粘贴/全选)。

# 5、Finder 工具栏按钮与终端分屏（2026-11-27 定稿）

## 5.1、为什么不用 Finder Sync 的工具栏项

Finder Sync 的 `toolbarItemName` / `toolbarItemImage` 每个扩展只有一个按钮，点击只能弹出菜单（`FIMenuKind.toolbarItemMenu`），不能直接执行，满足不了「一个插件一个按钮、只有一项时点了就执行」。因此改为给每个插件生成一个极小的启动器 App，由用户按住 ⌘ 拖到 Finder 工具栏。

## 5.2、启动器

- 工程 target `FinderWandToolbarLauncher`（`ToolbarLauncher/main.swift`），作为模板放在宿主 `Contents/Resources/`，`LSBackgroundOnly`：不进 Dock、不被激活。
- 生成按钮（`ToolbarButtonManager`）：复制模板到 `~/Applications/<宿主名> Toolbar/<插件标题>.app`，改写 Info.plist（BundleID `<宿主 BundleID>.toolbar.<插件 id>`、显示名、`FWHostBundleID`、`FWToolbarPluginID`、签名串 `FWToolbarSignature`），写入多尺寸 icns、ad-hoc 重签名，再把同一图形设为 Finder 自定义图标。开发版与正式版目录分开。
- 点击：启动器在启动瞬间读取 `CGEventSource.flagsState(.combinedSessionState)` 的 Option 状态，随分布式通知 `<宿主 BundleID>.toolbar` 的 `userInfo`（object 为插件 id）传给已运行宿主；宿主未运行时随 `-FWToolbarPluginID <id> -FWToolbarOptionKey YES|NO` 启动参数传递。实机验证按住 ⌥ 点击仍会启动启动器，且宿主可据此分流；不用 URL Scheme，避免网页通过链接触发本机插件。
- 同步：宿主启动、安装或卸载插件、系统切换明暗模式时，删除失效按钮（插件已卸载或不再声明 `toolbar`，移到废纸篓），签名串变化（标题、图标、明暗模式、宿主版本、模板）时原地重新生成，已拖到工具栏的按钮路径不变、继续有效。
- 图标：按模板图片处理，只用图形的不透明度，深色模式着浅灰、浅色模式着深灰，写成多尺寸 icns；图形占画布 68%，与 Finder 工具栏系统图标的视觉尺寸对齐（按验收截图测量，系统图标约 30-32px，原 80% 占比时约 36px 偏大）。`sf:` 符号用 `pointSize: 256, weight: .medium` 取图：图形缩到工具栏尺寸后线条才与系统按钮相当（按截图测量，系统图标线宽中位数约 3px @30px 高，归一化到 30px 高时 `regular` 2.49px 偏细、`medium` 2.80px、`semibold` 3.12px 略重、`bold` 3.55px；SF Symbol 字重为离散档位，传中间值会被吸附到相邻档，无法连续微调）。Finder 工具栏里的 App 图标不会自动随外观反色，因此由宿主在切换外观时重绘。
- 图标底板（macOS 26）：Tahoe 会把不符合圆角方形规范的 App 图标缩小并放到灰色圆角方形底板上，工具栏里因此显示「灰底 + 白图」；Finder 自定义图标不受此处理。生成按钮时用 `NSWorkspace.setIcon` 把同一着色图形设为自定义图标，工具栏里只显示图形本身。
- 自定义图标的代价：它写入 resource fork，必须在 codesign 之后设置，否则签名会因「resource fork, Finder information, or similar detritus not allowed」失败；`codesign --verify --strict` 同样会报该残留（普通验证与启动正常，一键更新的 strict 校验只针对宿主 App，不涉及按钮）。自定义图标是静态图标，不跟随 Tahoe 的 Clear/Tinted/Dark 图标模式，深浅色切换仍由宿主重生成按钮时重绘。签名串含 `iconStyle` 标识，图标方案变更时自动触发已生成按钮原地重新生成。

## 5.3、点击后的处理（`ToolbarActionHandler`）

1. 用 AppleScript 读 Finder 最前窗口的目录与选中项（没有目录时取桌面），首次需要「自动化」授权控制「访达」。
2. 以 `FW_ENTRY=toolbar` 运行插件，超时 5s（不在右键菜单的 2.5s 等待链路上）。
3. 按输出决定（`ToolbarResolution`）：普通点击时唯一有效的一级 `primary=true` 项优先直接执行；未声明 primary 时，只有一个一级项（分隔线不计）且可执行才直接执行；唯一一级项带子菜单时直接弹出其子菜单；其余弹出整份菜单。⌥ 点击无条件弹出完整菜单，支持多级子菜单。
4. 弹菜单：菜单栏 App 没有窗口，`popUp(in: nil)` 的菜单会被立即关闭。做法是等启动器退出、激活宿主，在鼠标处放一个透明面板作为宿主视图再弹出；未选择时把焦点还给 Finder。

## 5.4、终端分屏（`split=`，v2.3.0 通用窗口布局）

- 新布局使用 `split=left|right|top|bottom` 配合 `splitSize`，终端占指定边缘的点数、百分比或分数，Finder 自动填充剩余区域。旧值继续兼容为 50% 分栏。
- `finderFrame` / `openWindowFrame` 可分别指定两个窗口的 `x,y,width,height`。布局计算在 Swift 中完成，AppleScript 与终端驱动只负责应用矩形。
- `openApp` 可打开任意 Bundle ID，`openTarget` 可传入绝对路径、`~` 路径或 URL。
- 做法沿用 OpenIn 插件 `split_with_iterm`：按目录找到触发操作的 Finder 窗口（找不到再新开），按其中心点所在屏幕的可用区域（`visibleFrame`，排除菜单栏与 Dock）计算两块区域；终端新开窗口执行命令后反复设置尺寸直到接近目标（终端按字符网格取整，会话初始化后还会调整一次）。
- 一次性脚本路径改由 osascript 参数传入（`on run argv` 的 `scriptPath`），不再拼接 AppleScript 字符串字面量；`TerminalSplit.commonScript` 只负责定位 Finder 窗口与计算分屏区域，终端部分由 `TerminalDriver.splitScript()` 提供，新增终端无需改本文件。
- 终端窗口建好后仍需反复设置尺寸直到接近目标；iTerm 用 `create window with default profile command` 返回的窗口引用，系统终端用 `open` 后取 front window 的 id。
- 分屏失败（多为自动化授权被拒）时发系统通知，`notify=false` 关闭。

# 6、上下文契约 v2 与结构化日志（2026-12-16 定稿，v2.0.0）

## 6.1、目标与前提

- 本次为**破坏性重构**，发布 v2.0.0：不兼容 v1 插件，不采用短期临时方案或一次性诊断代码。App 与插件仅本人使用，现有插件随契约统一改造（`Plans & Progress.md` 3.2、3.4）。
- 目标：把「目录 + 选中项」的扁平视图升级为结构化上下文，支撑「空白处 / 选中项 / 边栏显示不同菜单」「点中目标与选中项分离」「按插件或宿主版本分支」；同时把运行日志从排障附属品升级为正式可观测能力，并承载分栏模式边界行为的实证数据。
- 取代 2.3 的「`run.log` 超过 1MB 轮转为 `run.log.1`」与 2.5 的「脚本运行时的环境变量」两条现状描述；T7 已回写 2.3、2.5、2.6、3.3 与 `README` 4.3、5.2、5.4、5.5、6.3 的现状描述与元信息示例。
- 硬约束（与兼容性无关，v2 继续成立）：`FW_` 前缀；扩展 2.5s / 主 App 2.3s / 单脚本 1.5s 的构建期时限；扩展沙箱只采集不富化（`values(forAttributes:)` 是异步 completion，不能塞进同步 `menu(for:)`）；日志不脱敏但单条体积受控。

## 6.2、上下文模型与传递

- 主 App 侧定义统一的 `FWContext`（Swift `Codable`）：每次构建请求或动作执行构造一次，序列化为 JSON 临时文件，文件路径通过 `FW_CONTEXT_FILE` 传入脚本。**结构化信息以 JSON 为准**；高频标量另以 `FW_*` 环境变量给出，仅作便利视图，不承载数组、可空值或富化属性。
- 链路：扩展 `menu(for:)` 采集 `menuKind` / `targetedURL()` / `selectedItemURLs()` → IPC request JSON → 主 App 构造 `FWContext` 并写上下文文件 → 并行执行插件脚本（`phase=build`）→ 解析菜单规格 → 用户点击时扩展在 action 中重新采集并回传 → 主 App 构造动作期 `FWContext`（`phase=action`）→ 执行动作。
- 上下文文件生命周期：跟随单次脚本执行，执行结束后删除；生成在 App 配置目录的 `contexts/` 临时子目录（每次生成都把目录权限校正为 0700，文件为 0600，脚本以同一用户运行只读），文件名 `ctx-<requestId>-<UUID>.json` 带 `requestId` 且由 UUID 保证唯一（同一次构建请求有多个插件上下文）。构建期与后台动作由宿主 `defer` 删除；终端动作由一次性 `.command` 脚本结束时删除。`FWContextFile.cleanupStale()` 在启动与每次生成时清 10 分钟以上残留兜底，但会跳过本进程仍在使用的上下文，避免长任务被误删；上下文文件不进运行日志。
- 字段分层（**插件只对强保证项做关键分支**）：

| 层 | 字段（JSON 内 camelCase） | 定义与来源 |
| --- | --- | --- |
| 强保证 | `menuKind` | `items` / `container` / `sidebar` / `toolbarItemMenu`（来自 `FIMenuKind`）；`toolbar` 是自研启动器入口的独立语义 |
| 强保证 | `target` | Finder 为该菜单提供的**目录级** URL（`FIFinderSyncController.targetedURL()` 原值透传），**可为 null**（类型上保留，Apple 未作保证）。**不是被 Control-click 的项目**：`items` 菜单下它是所选项目所在的容器目录，被点项目由 `selected` 给出；真机实证 14/14 非 null 且均为目录（见 6.5），插件不得把它当作被点项使用 |
| 强保证 | `phase` | `build`（构建菜单）/ `action`（执行命令） |
| 强保证 | `selected` | 结构化路径数组，无损编码；取代 `FW_SELECTED_PATHS` 的换行拼接 |
| 强保证 | `entry` | `contextMenu` / `toolbar`，沿用 `FW_ENTRY` |
| 强保证 | `requestId` | 单次构建请求或动作执行的标识，沿用 IPC request 的 `id` |
| 派生（强保证） | `targetDir` / `targetIsDirectory` / `selectedCount` / `firstPath` / `cwd` / `cwdSource` | 由 `target` 与 `selected` 派生，O(1)；`target` 为目录取自身，否则取父目录。实证右键链路 `target` 恒为目录，故 `targetDir == target`、`targetIsDirectory=true`（14/14） |
| 元信息 | `plugin.id` / `plugin.version` / `plugin.dir`、`app.version` / `app.channel` / `app.configDir` / `app.pluginsDir` / `app.logPath` | 来自 `PluginMetadata`、`AppInfo`、`AppSettings`，零采集成本 |
| 尽力而为 | `windowDir` | 最前 Finder 窗口目录（AppleScript `target of Finder window 1`），**不保证是右键所在窗口**，不得用于关键分支。右键链路扩展侧不采集，实证 14/14 为 null；仅工具栏 AppleScript 链路有值 |
| 尽力而为 | `appearance` | `light` / `dark`，扩展侧已读 `AppleInterfaceStyle`，主 App 透传；SwiftBar 有 `OS_APPEARANCE` 先例 |
| 尽力而为 | `optionKey` | 触发菜单时是否按住 Option；右键由扩展通过 `CGEventSource` 采样，工具栏由启动器传入。插件可据此在构建时输出替代的子菜单 |
| 尽力而为 | `items[]` 的 `isDirectory` / `extension` / `size` / `uti` / `tags` | 主 App 用 `URLResourceValues` 富化，失败静默省略该字段 |

- `cwd` 规则：优先 `targetDir`，其次 `windowDir`，都没有时取用户 Home，并把实际来源写入 `cwdSource`。**不允许出现空串 cwd**——现状 `currentDirectoryPath()` 在 `targetedURL()` 为 nil 时返回空串，导致插件 `dir="${FW_CURRENT_DIR:-$1}"` 兜底失效。实证右键链路 `cwdSource` 14/14 为 `targetDir`（即实际兜底链为 `targetDir → home`），工具栏链路 2/2 为 `windowDir`。
- 工具栏入口与右键不同源：工具栏由自研启动器 `.app` 承载，上下文来自 JXA 读 Finder 最前窗口；JXA 直接返回 `{currentDir, selected}` JSON，Swift `Codable` 解码，不以换行切分路径，因此文件名中的换行、引号、中文与首尾空格都能无损保留。其 `menuKind` 记为 `toolbarItemMenu` 仅在扩展侧工具栏项触发时成立，启动器触发时应标为 `toolbar` 的独立语义并置 `windowDir`，不假设与右键链路等价。

## 6.3、脚本可见形式（契约 v2）

- **不再用位置参数传递上下文**：v2 不传 `$1 = 当前目录`、`$2..$n = 选中项`，也不再有 `[ "$1" = "--action" ]` 这类与上下文语义冲突的 workaround。位置参数留给插件自定义用途（宿主不注入）。
- 上下文 JSON 另有 `contextAgeMs` / `contextFallback` 两个动作期字段（见 6.4），**不设 `FW_*` 便利视图**：便利视图只承载高频标量，键集合固定为下列 20 个，新鲜度语义由插件读 JSON 判断。
- 环境变量（便利视图，缺失或可空时为空串）：`FW_CONTEXT_FILE`、`FW_PHASE`、`FW_ENTRY`、`FW_MENU_KIND`、`FW_TARGET_PATH`、`FW_TARGET_DIR`、`FW_SELECTED_COUNT`、`FW_FIRST_PATH`、`FW_REQUEST_ID`、`FW_PLUGIN_ID`、`FW_PLUGIN_VERSION`、`FW_PLUGIN_DIR`、`FW_APP_VERSION`、`FW_APP_CHANNEL`、`FW_PLUGINS_DIR`、`FW_CONFIG_DIR`、`FW_LOG_PATH`、`FW_APPEARANCE`、`FW_OPTION_KEY`、`FW_WINDOW_DIR`。`FW_OPTION_KEY` 恒为 `true` 或 `false`，用于插件按 Option 交互切换菜单结构。
- **不提供有损的多路径环境变量**：多选一律从 `FW_CONTEXT_FILE` 的 `selected` 数组读取。取消 `FW_SELECTED_PATHS`（换行拼接，路径含换行即歧义）与由 `bash=` 命令路径推导 `FW_PLUGIN_DIR` 的做法（现状 `bash=/bin/ls` 会得到 `/bin`）；`FW_PLUGIN_DIR` 一律取构建期插件目录。`FW_FIRST_PATH` 是单个路径标量而非拼接结果，路径自身含换行时值仍可含换行且无歧义，但需无损遍历时应读 JSON。
- 上下文 JSON 示例：

```json
{
  "schema": 2,
  "requestId": "9F3A…",
  "phase": "build",
  "entry": "contextMenu",
  "menuKind": "items",
  "target": "/Users/andy/A",
  "targetDir": "/Users/andy/A",
  "targetIsDirectory": true,
  "selected": ["/Users/andy/A/B.txt"],
  "items": [{ "path": "/Users/andy/A/B.txt", "isDirectory": false, "extension": "txt", "size": 128, "uti": "public.plain-text", "tags": [] }],
  "selectedCount": 1,
  "firstPath": "/Users/andy/A/B.txt",
  "cwd": "/Users/andy/A",
  "cwdSource": "targetDir",
  "windowDir": null,
  "appearance": "dark",
  "optionKey": false,
  "plugin": { "id": "OpenIn", "version": "1.2.0", "dir": "~/.config/FinderWandPlugins/OpenIn" },
  "app": { "version": "2.0.0", "channel": "release", "configDir": "~/.config/FinderWand", "pluginsDir": "~/.config/FinderWandPlugins", "logPath": "~/.config/FinderWand/logs" }
}
```

- 运行环境变量沿用：`LC_CTYPE=UTF-8` 兜底、继承宿主 GUI 环境。**不默认注入用户 PATH**：注入会牺牲可复现性；插件需要 Homebrew 等工具时在自身脚本里显式设定，或后续作为可选开关评估。
- 落地方式（T2）：宿主用 `FWContextFile.make` 写上下文文件，得到 `FWScriptEnvironment`（上下文 + 文件路径）；`PluginService.run` 把 `FWContextFile.environment(...)` 的全部便利视图并入子进程环境，并以 `context.cwd` 设置工作目录；宿主内部的 osascript 调用传 `nil`，不注入插件上下文。构建期与动作期共用同一注入函数，保证两条路径环境一致。
- 终端动作由 `TerminalLaunchScript.contents` 把同一份便利视图 `export` 给命令进程，命令文本与 `FW_*` 赋值仍写在一次性脚本内（零回显）；脚本结束时删除上下文文件、自删，并在 `exec` 登录 shell 前 `unset` 全部键，不污染用户终端环境。

## 6.4、动作期上下文新鲜度

- 取消 `StoredAction` 保存构建期 `currentDir` / `selected` 快照的做法。点击时**扩展在 action 中重新采集** `targetedURL()` / `selectedItemURLs()` 并随 action 请求回传，主 App 据此构造 `phase=action` 的新上下文与新上下文文件；`StoredAction` 只保存 `bash=` / 参数 / 终端 / 通知等菜单项规格。
- 依据：Apple 文档明确这些值在 `menu(for:)` **或该菜单的 action 中**有效，因此在 action 中重采样属于正式 API 用法，不是临时方案。
- 上下文记 `contextAgeMs`（动作期上下文相对菜单构建时刻的间隔）供日志与插件判断；扩展 action 中读不到时置 null 并在日志记 `contextFallback=snapshot`，此时才退回构建期上下文。这一分支是否会出现由 6.5 的实证定案。
- 终端动作同步：`TerminalLaunchScript` 生成的一次性脚本只注入必要标量，并把 `FW_CONTEXT_FILE` 指向动作期上下文文件；脚本自删时上下文文件由宿主按生命周期清理，不随终端会话驻留。
- 落地方式（T3）：
  - 扩展用同一个 `sampledRequestFields()` 在 `menu(for:)` 与 `runAction(_:)` 采集 `selected` / `target` / `appearance` / `optionKey`，并附带 `resampled`（`selectedItemURLs()` 非 nil 才为 true）；`targetedURL()` 为 nil 写 `NSNull`，属空白右键正常语义，不算采集失败。action 请求另带新建的 `id`（动作 requestId）、`actionId`、`phase=action`、`entry=contextMenu`，文件名同 `id`。
  - `menuKind` / `entry` / `windowDir` 在 action 中取不到，由主 App 按 `FWActionContext.Origin`（`buildRequestId` → 构建期上下文 + 构建时刻）回填；重采样的 `target` / `selected` / `appearance` 一律以 action 请求为准。`Origin` 在主 App 串行队列上有界保存（64 个，超限留最近 32 个），不塞进 `StoredAction`。
  - `StoredAction` 只保存动作规格、`buildRequestId` 与失败通知所需文案；`PluginService.ActionInvocation` 把「规格 + 已解析的动作期上下文」作为值整体交给动作队列，避免并发读共享状态。
  - `FWActionContext.resolve` 在重采样成功时写 `contextAgeMs = 动作执行时刻 − 构建请求创建时刻`；`resampled=false`（或缺该字段）时置 `contextAgeMs=null`、`contextFallback=snapshot`，退回 `Origin` 的构建期快照并记一条日志；两者都不可用时拒绝该动作并记日志，不伪造上下文。该分支是否会出现由 6.5 的实证定案。
  - 工具栏没有扩展 action 请求：点击时已由 AppleScript 采样，`FWActionContext.toolbar` 直接在该上下文之上标 `phase=action`、换新的 `requestId`、按插件运行起点记 `contextAgeMs`。
  - `appendActionLog` 让动作期日志统一带 `contextAgeMs` / `contextFallback`（T3 阶段写在 summary 文本里，T4 的 JSONL 日志升为结构化字段）。

## 6.5、Finder 分栏模式三个 case 的判据与实证

- 判据（"任意路径"按同一 Finder 窗口内任意位置 / 任意列理解）：

| Case | `menuKind` | `target` | `selected` | 实证结论（2026-12-16，26 次右键 + 第四轮严格版） |
| --- | --- | --- | --- | --- |
| 1 显示 A、无选中、空白右键 | `container` | **A，非 null** | `[]` | 命中一次（11:11:06Z）：`target=A`、`cwd=A`、`cwdSource=targetDir`，目录不为空 |
| 2 显示 A、选中 B（多）、空白右键 | `container` | **A，16/16 非 null** | `[]`（1 次）、`[target 自身]`（9 次）或 `[父列高亮目录]`（6 次） | 未观察到既有文件多选被保留；非空值都是分栏模式父列高亮的文件夹（后期样本出现 `target=…/FinderWand/contexts`、`selected=[…/FinderWand]`）。**严格版已于 20:31 补做定案**（第四轮）：先用授权前台档 `cmd+a` 造出 4 项多选、再后台空白右键，采到 `selected=[target 自身]` 单项；`escape` 后 4 项多选仍在 Finder 里，证明前置条件成立，`container` 下既有文件多选确不保留（见下方第四轮） |
| 3 显示 A、选中 B、在 C 上右键 | `items`（点边栏则 `sidebar`） | **A（容器目录），不是 C** | 含 C，实测 1 / 3 / 4 项无损保留 | 10 次 `items` 中 7 次 `target` 不在 `selected`（如 `target=~/.config/CalendarTasks`、`selected=[config.json, crashes, feedback]`；另有 `target=…/FinderWand/contexts`、`selected=[…/FinderWand/settings-dev.json]`），**否定「`target` = 被点项」的原假设**；被点项目由 `selected` 给出。**严格版已于 20:32 补做定案**（第四轮）：先造 `[logs, settings-dev.json]` 两项选中，再按元素 ID 后台右键未选中的 `settings.json`，采到 `menuKind=items`、`target=…/FinderWand/logs`（容器目录，不在 `selected`）、`selected` 收敛为 `[settings.json]` 单项，**既有选中被被点项替换**（见下方第四轮） |

- 三项实证结论（来源 `~/.config/FinderWand/logs/run-2026-12-16.001.jsonl` 的 26 条请求级 `event=build`，读 `context` 原值，未用推断补写）：
  1. `contextualMenuForContainer` 下 `targetedURL()` **返回被点目录，26/26 非 null 且 `targetIsDirectory=true`**；目录由 `targetDir` / `cwd` 稳定给出（26/26 `cwdSource=targetDir`、26/26 `cwd` 非空）。
  2. 已观察的 16 次 `container` 场景中，`selectedItemURLs()` **未出现既有文件多选**：观察值为 `[]`（1 次）或单个父列高亮的文件夹（15 次，其中 9 次恰等于 `target`、6 次为其父目录 `…/FinderWand`）。契约按「`container` 下 `selected` 不代表既有选中集合」处理；第四轮在 4 项多选确实存在时空白右键仍只读到 `[target 自身]`，严格版由观察值升为定案。
  3. `items` 下 `selected` 无损承载选中项（实测 1 项 8 次 / 3 项 1 次 / 4 项 1 次），被右键点中的项目一定在其中，而 `target` 恒为容器目录（10 次中 7 次 `target` 不在 `selected`）。**`FW_TARGET_PATH` 与选中项的关系定为：target 是目录上下文，选中项以 `selected` / `FW_FIRST_PATH` 为准**。`windowDir` 右键链路 26/26 为 null，印证 6.2 的尽力而为分层。
- 校准：v2 相对扁平视图的核心增量是「`menuKind` / `phase` / `entry` 语义分层 + `selected` 无损数组 + 动作期重采样」，**不是「`target` = 被点项」**；6.2 的 `target` 定义与 6.3 的 JSON 示例已按实证改准。
- 两项严格版实证**已完成**（2026-12-16 20:21~20:34 第四轮）：① 选中多个文件后在空白处右键（Case 2 严格版）；② 选中 B 后在未选中项 C 上右键（Case 3 收敛版）。关键是先造出「多文件选中」——后台自动化做不到，改用用户授权的 foreground 档键盘事件（`cmd+a` / `up` / `shift+up`）达成，右键仍走不抢鼠标的后台投递，详见下方「第四轮」。右键菜单项点击的动作期重采样已于 19:50 实证通过，并在第四轮补到 32.6 秒长间隔样本（见下）。唯一未覆盖的可选实证是「菜单展开期间改选文件」后对比 build 与 action 的 `selected` 差异，不阻塞发版。
- 实证方式（正式能力，非一次性诊断代码）：v2 结构化日志把每次 build 请求的 `menuKind` / `target` / `selected` 原值作为 `context` 对象长期写入；按三个 case 各右键一次即可读日志定案（2026-12-16 已执行），结论回写 6.2 的层级定义与 `Plans & Progress.md` 3.2 的实证门槛。
- `windowDir` 因 AppleScript 取「最前窗口」而非「右键窗口」、且 `beginObservingDirectoryAtURL` 不与具体窗口绑定，永久定为尽力而为；契约以 `target` 派生的 `targetDir` 为主，不以窗口目录承载关键分支。
- 实证记录（正式能力，2026-12-16 19:11~20:07 已执行；**结论已回写本表、6.2 层级定义与 `Plans & Progress.md` 3.2**；下述 31 行 / 23 KiB 指 20:21 之前的第一份日志，用户删除旧日志后同名 `.001` 重新生成，第四轮数据见下方段落，路径与判读口径不变）：v2 开发版宿主（PID 94462）真机运行，正式版 v1.6.0 已退出。第二轮把本机插件目录换为只有 `TerminalHere` 的新目录并改其脚本为「右键菜单 + 工具栏」双入口，第三轮用后台无障碍自动化补做右键采样；累计采到 26 条请求级 `event=build`（`container` 16 / `items` 10）与 5 条 `event=terminal`（`entry=contextMenu` 2 / `entry=toolbar` 3）；`contexts/` 执行后为空；日志为单文件 `run-2026-12-16.001.jsonl`（31 行、23 KiB，逐行 JSON 均可解析、无控制字符）。按 `requestId` 读日志原值的查询命令（第二条必须用 `phase == "action"`：`terminal=` 类动作记 `event=terminal`，只有普通 `bash=` 动作记 `event=action`）：
  ```sh
  LOG=~/.config/FinderWand/logs/run-$(date +%F).001.jsonl
  jq -c 'select(.event == "build" and (.pluginId == null)) | {ts, requestId, menuKind: .context.menuKind, target: .context.target, selected: .context.selected, cwd: .context.cwd, cwdSource: .context.cwdSource}' "$LOG"
  jq -c 'select(.phase == "action") | {ts, event, requestId, contextAgeMs, contextFallback, entry: .context.entry, menuKind: .context.menuKind, target: .context.target, selected: .context.selected, action, status}' "$LOG"
  ```
  工具栏链路（6.4 的 `FWActionContext.toolbar` 分支）实证通过：3 条 `event=terminal` 均 `phase=action`、`menuKind=toolbar`、`entry=toolbar`、`target=null`、`status=0`、`output=已在iTerm中打开`，`contextAgeMs` 为 570 / 186 / 172 ms、`contextFallback` 为 null，`selected` 无损携带 1 / 4 / 1 项，`windowDir` 有值且 `cwdSource=windowDir`；说明 AppleScript 采样 → `FW_CONTEXT_FILE` → 终端分屏执行全链路正常，且只输出单个可执行项时按钮点击即执行（未弹菜单）。
  右键菜单项点击的动作期重采样（6.4 的 `FWActionContext.resolve` 分支）**已实证通过**：2 条 `event=terminal` 且 `entry=contextMenu`，均 `phase=action`、`context.phase=action`、`status=0`、`contextFallback` 为 null，`contextAgeMs` 为 7346 / 3588 ms，`cwdSource=targetDir`、`windowDir=null`；说明走的是重采样成功分支而非构建期快照兜底，`contextAgeMs` 记的是「动作执行时刻 − 构建请求创建时刻」的真实间隔。`event=action` 为 0 条并非链路缺失，而是这两次动作都是 `terminal=` 类型（事件按类型分流）。若要严格证明「菜单展开期间改选文件」被采用，需再对比一次 build 与 action 的 `selected` 差异；若出现 `contextFallback=snapshot`，需评估是否收紧兜底分支。结论一律以日志原值为准，不用推断补写。
- 第三轮：后台自动化验证与边界（2026-12-16 20:03~20:07）。按 fsd2 `teams/independent/stacks/macos/verify.md` 的 Peekaboo CLI（4.9.10）做「不抢鼠标」的交互自测；`permissions status` 的屏幕录制 / 辅助功能 / Event Synthesizing 均为 Granted，用 `peekaboo see --window-id <id> --no-elements --json` 取 exact-window snapshot，再 `peekaboo click --right --at x,y --window-id <id> --snapshot <id>` 后台投递（按无障碍元素触发，不移动光标、不切前台）。
  - **成功**：4 次真实 Finder 右键触发扩展 `menu(for:)`，采到 4 条请求级 `event=build`——12:03:50Z、12:06:03Z、12:06:56Z 为 `items`（`target=…/FinderWand/contexts`、`selected=[…/FinderWand/settings-dev.json]`），12:05:38Z 为 `container`（`selected=[…/FinderWand]`）。全量 26 条 build 的字段一致性通过：26/26 `phase=build` 且 `summary=build request`、26/26 `cwd` 非空、26/26 `windowDir` 为 null、`context` 必备字段齐全。
  - **边界**：后台 `click` 点文件行报 `No pressable accessibility element`；后台 `press` 的 focused-element receipt 不稳定（`-25201` 或「no exact owning window identifier」）；后台 `drag` 框选与 `cmd+a` 均未造出多文件选中（右键探针读回的 `selected` 仍是单项）；`--modifiers` 要求显式 `--foreground`。`--foreground --input-strategy synthOnly` 会切前台并用真实鼠标点击，按该规范须先征得用户同意，本轮未使用。
  - **结论**：本轮覆盖了「后台右键能否稳定触发 build 请求与日志落盘」这一前提，并再次印证 `target` 为容器目录、被点项看 `selected`；两项严格版在获得 foreground 授权后已于第四轮补做定案。
- 第四轮：授权前台档后的严格版实证（2026-12-16 20:21~20:34）。用户先手动做了两次右键并删除旧日志，同名 `run-2026-12-16.001.jsonl` 重新生成；随后明确授权「还需要测试就由我操作」，据此使用 Peekaboo `--foreground` 档补做两项严格版。**日志最终 7 行 / 5085 字节**，逐行 JSON 可解析，6 条请求级 `event=build`（`container` 3 / `items` 3）+ 1 条 `event=terminal`，`contexts/` 执行后为空；6 条 build 均 `phase=build`、`summary=build request`、`cwd` 非空、`cwdSource=targetDir`、`windowDir` 键缺失（null）、`appearance=dark`。
  - **造多选的有效手段**：`peekaboo press cmd+a --window-id <id> --foreground` 直接把当前列 4 项全选（用 `see --tree --fresh` 的 `is_selected` 核对，4/4 为 true）；`up` 收敛为单项、`shift+up` 扩展为 `[logs, settings-dev.json]` 两项；`escape` 关菜单后选区不变，可用于确认「右键当时确实有多选」。与第三轮「后台 `press` / `drag` / `cmd+a` 造不出多选」对照，**前台键盘事件是唯一稳定的多选入口**。
  - **Case 2 严格版定案**（12:31:31Z，`BE29025D`）：4 项多选存在时在第 2 列空白处后台右键 → `menuKind=container`、`target=…/FinderWand`、`selected=[…/FinderWand]`（即 `target` 自身，1 项）、`cwdSource=targetDir`；关菜单后 4 项多选仍在。结论：`container` 下 `selectedItemURLs()` 被 Finder 替换为父列高亮的单个文件夹，**既有文件多选一律不保留**，契约按此处理是正确的。
  - **Case 3 收敛版定案**（12:32:39Z，`32C91F35`）：`[logs, settings-dev.json]` 两项选中时，用 `peekaboo click --right --on elem_293 --window-id <id> --snapshot <id>` 按元素 ID 后台右键未选中的 `settings.json` → `menuKind=items`、`target=…/FinderWand/logs`（容器目录，不在 `selected`）、`selected=[…/FinderWand/settings.json]` 单项。结论：右键未选中项会使 `selectedItemURLs()` **收敛为被点项单项**，既有选中被替换；同时再次印证 `target` 是目录上下文、被点项由 `selected` 给出。
  - **动作期长间隔样本**（12:33:29Z build `FC9A8B69` → 12:34:03Z `event=terminal`）：`phase=action`、`entry=contextMenu`、`status=0`、`output=已在iTerm中打开`、`contextAgeMs=32635`（32.6 秒）、`contextFallback` 键缺失（= null，无兜底）、`selected` 与构建期一致、`context.plugin.version=2.0.0`。说明菜单展开超过 30 秒后 `FWActionContext.resolve` 的重采样仍成功，未退化到构建期快照兜底。
  - **自动化能力边界（补充第三轮）**：`--foreground --input-strategy synthOnly` 的**鼠标左键点击不生效**（`dispatched_unverified` 且 `is_selected` 不变，经 local runtime 与默认 bridge runtime 均如此）；显式 `--bridge-socket` + `synthOnly` 被策略拒绝（「requires the caller-local runtime」）。但同档的 **键盘 `press` 生效**，且 **后台 `click --right --on <elem>`（`accessibility_action`）比坐标版精准**（坐标版这次命中了不同列，额外得到一条 `container`：`target=…/FinderWand/logs`、`selected=[…/FinderWand]`）。后台 `click --on elem_284` 改选仍报 `No pressable accessibility element`，故「菜单展开期间改选文件」的 build/action `selected` 差异对比仍未做成，属可选实证、不阻塞发版。

## 6.6、结构化运行日志（JSONL）

- 格式：**每行一个完整、独立的 JSON 对象**（newline-delimited JSON），整个文件不是单个 JSON 文档，无数组包裹、行间无逗号。理由：append-only 单行追加 O(1)；崩溃最多损坏最后一行；`jq -c` / `grep` / `tail -f` 可逐行处理；分段边界天然落在行边界。
- 位置与命名：`~/.config/FinderWand/logs/run-YYYY-MM-DD.001.jsonl`、`.002`、`.003`…（首段也带零填充序号，**字典序等于时间序**，3 位序号覆盖单日约 1 GiB）；按本地日历日切分，跨天新建当天 `.001`。
- 每行字段：`ts`（ISO 8601 带时区）、`level`（`info` / `warn` / `error`）、`event`（`build` / `action` / `terminal` / `failure` / `logCap`）、`phase`、`requestId`、`pluginId`、`context`（6.2 的结构化上下文，含 `menuKind` / `target` / `selected` 原值）、`action`、`status`、`output`、`truncated`、`summary`、`contextAgeMs`、`contextFallback`。字段名与 Swift `Codable` 一致；可空字段按 `encodeIfPresent` 省略，`jq .context.target` 取到 null 与显式 null 等价。行级可空字段同理：请求级 `build` 记录通常没有 `pluginId` / `action` / `contextAgeMs` / `contextFallback` 键，动作期记录在无兜底时也没有 `contextFallback`；判空用 `jq 'has("...")'` 或 `// null`，**不得把「键缺失」判成结构损坏**（第一份日志 26 条 build 与第四轮 6 条 build 的实测均符合此规则）。
- **只限制单文件，不设单日上限**：日志用于追查问题，可追溯期内必须完整。
  - 单条 `output` 截断到 16 KiB（头尾各约 6 KiB + 省略标记），置 `truncated=true`；防单条刷屏或 osascript 报错堆栈撑爆文件，是唯一的单条硬约束。
  - 分段 1 MiB：写入前判断「当前段 + 本条 > 1 MiB」即切下一段，不覆盖、不删当天已有段。
  - 唯一的总体积约束是**保留期**：按天保留 7 天，App 启动时与写入时删除第 8 天及更早那一整天的全部分段；不因体积大而提前删当天日志。
  - 极端异常（单日段数超阈值）写一条 `event=logCap` 并发一次系统通知，**不丢日志**；不做环形覆盖、不静默丢弃、不停止记录。
  - 全部判定、切段、清理在现有串行 `logQueue` 内完成，避免并发动作同时切段的竞态。
- 失败提示与通知点击打开日志时，定位到当日首段；`scripts/uninstall.sh --purge-config` 清理整个 `logs/` 目录。
- 后续可配置（本轮只登记、不开发）：`settings.json` 增加 `logRetentionDays` / `logSegmentBytes`。
- 落地方式（T4）：`Sources/FWRunLog.swift` 提供 `FWRunLogRecord`（调用方构造）、`FWRunLog`（分段/截断/保留期/告警）与 `FWRunLogEvent` / `FWRunLogLevel`；`AppInfo.logFileURL` 取 `FWRunLog.currentLogURL`（当日首段）；`PluginService.appendRunLog(_:)` 在既有串行 `logQueue` 上调用 `FWRunLog.shared.append`。单文件上限与段数阈值可注入，便于单测覆盖切段与告警；`onCap` 闭包由宿主在 `start()` 注入系统通知，`logQueue` 同步做启动清理。
- 日志调用点按阶段分流：每次 build 请求在 `processBuildRequests` 写一条**请求级** `event=build`（`level=info`、`summary="build request"`、无 `pluginId`），附构建期 `context` 原值，承载 6.5 三 case 实证数据；插件超时/非 0 退出由 `appendBuildLog` 另写 `event=build`（`level=warn`、带 `pluginId` 与 `output`），二者用 `pluginId` 是否为 null 区分。`appendActionLog` 写 `event=action` / `terminal` / `failure` 并附动作期 `context`、`contextAgeMs`、`contextFallback`、`requestId`、`pluginId`、`action`；**事件按动作类型分流**：`terminal=`（含分屏）写 `terminal`，普通 `bash=` / `href=` 写 `action`，失败写 `failure`，三者 `phase` 都是 `action`。因此查「全部动作期记录」应用 `select(.phase == "action")`，只查 `.event == "action"` 会漏掉终端类动作。T3 暂写在 summary 文本里的新鲜度标记已升为结构化字段。
- 请求级日志是实证方案的必要前提：只在插件失败时写日志会导致三 case 右键后 `event=build` 无记录，`jq` 查询为空。该缺口由 T7 自测冒烟（模拟扩展写 build 请求 + 投递 Darwin 通知）发现并补齐。

## 6.7、兼容性与迁移

- 元信息 `schema` 升到 2；宿主按 schema **明确拒绝**旧契约插件并给出可操作提示（如「该插件需升级到 v2 契约」），不静默显示空菜单；`minAppVersion: 2.0.0` 配合现有 `PluginInstaller` 版本校验。
- 迁移清单：内置 `Resources/TemplatePlugin`、市场仓库 `AndyM129/FinderWand-Plugins` 全部插件、本机插件目录内插件统一改造为读 `FW_CONTEXT_FILE` / `FW_*`；`CHANGELOG.md` 写清 v1.6.0 → v2.0.0 升级提示；`Configs/Base.xcconfig` 的 `MARKETING_VERSION` 同步到 2.0.0。
- 发版链路不变：`v2.0.0` tag 触发 `.github/workflows/build-release.yml`，正式版版本号取 tag 名。
- 落地方式（T5）：`PluginMetadata.currentSchema = 2`、`isSchemaSupported`、`schemaRejection(pluginID:)`（纯函数，缺 schema 或 1 → 提示写 `schema: 2` 并改读 `FW_CONTEXT_FILE`；高于 2 → 提示升级宿主）。拒绝面覆盖四处：`buildNodes` 注入「⚠️ <id>（需升级到 v2 契约）」可点击提示项并写 `event=failure` 日志、`ToolbarActionHandler.handleClick` 发可操作通知、`PluginInstaller.validateStaged` 安装时直接拒绝、菜单栏「已安装插件」详情与「Finder 工具栏」列表显示升级提示且不为旧契约插件生成按钮。`Configs/Base.xcconfig` 的 `MARKETING_VERSION` 提前同步到 2.0.0，使开发版宿主与 `minAppVersion: 2.0.0` 的安装校验自洽。
- 落地方式（T6）：内置 `Resources/TemplatePlugin`、市场仓库 4 个插件（`8c3d0d0`）、本机插件目录 12 个活跃插件统一改为 `schema: 2` + `minAppVersion: 2.0.0` + `version: 2.0.0`。统一改造约定：宿主不注入位置参数，工作目录即 `context.cwd`，故用 `$PWD` 取代 `FW_CURRENT_DIR`；单路径/计数用 `FW_FIRST_PATH` / `FW_SELECTED_COUNT`；多选一律用 `fw_selected_paths()` 从 `FW_CONTEXT_FILE` 读 `selected` 数组——`/usr/bin/jq -j '.selected[]? | . + "\u0000"'` 输出 NUL 分隔，`read -r -d ''` 逐项读取，路径含换行/引号/中文时无损，无 jq 时回退 `/usr/bin/python3`。需要遍历选中项的插件再把 JSON 数组还原为自身内部的 `$@` 约定；`--action` 自调用协议属插件内部约定，不再是宿主契约。

## 6.8、实现边界与改动清单

- 扩展：`FinderSyncExtension/FinderSync.swift` 的 `menu(for:)` 与 action 采集、`Shared/FWIPC.swift` 的 request / action JSON 字段。
- 主 App：`FWContext`（新增）与 `PluginService` 的上下文构造 / 临时文件 / `buildNodes` / `StoredAction` / `execute` / `run`；`TerminalLaunchScript` 注入；`PluginOutputParser` 若要支持 `alternate` / `state` 另案评估。
- 日志：`PluginService.appendRunLog` 与 `logRotationSize`、`AppInfo.logFileURL`、`failureNode` / `notifyActionFailure` 的日志入口、`scripts/uninstall.sh`。
- 测试：上下文 JSON 编码 / 无损多路径 / cwd 兜底 / 分段命名与切段 / 单条截断 / 保留期清理 / schema 拒绝；文档：`README` 4.3、5.4、`DESIGN` 2.3、2.5、`CHANGELOG`、`Plans & Progress.md`。
- 新增字段必须是 O(1) 派生或在主 App 侧同步完成，不得把异步 API 塞进 `menu(for:)` 的同步路径。
- 落地状态（T7）：上述清单除 `PluginOutputParser` 的 `alternate` / `state`（已明确另案评估，不在 v2 范围）外均已完成；`logRotationSize` 由 `FWRunLog` 的分段/截断策略取代，文档已同步。逐项进展与遗留见 `Plans & Progress.md` 2.14。

# 7、文档维护约定

- 本文档随设计演进持续更新；每次重要设计决策落定后，同步更新对应章节，并在 `Plans & Progress.md` 记录进展。
- 与实现产生偏差时，以本文档的最新结论为准，并及时回写差异。
