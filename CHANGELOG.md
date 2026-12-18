> 本文档记录 Finder Wand 各版本的更新内容。
>
> 格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。
>
> 变更类型：`新增`（新功能）、`变更`（现有功能改动）、`修复`（问题修复）、`移除`（删除功能）、`废弃`（即将移除）、`安全`（安全相关）。

# 1、未发布（Unreleased）

> 本节为 v2.0.0 待发布内容，发版时归档到「历史版本」并标注日期。

## 1.1、新增

- 右键菜单上下文契约 v2：结构化 `FWContext` 由 `FW_CONTEXT_FILE` 指向的 JSON 文件传给插件，含 `schema` / `requestId` / `phase` / `entry` / `menuKind` / `target`（可为 null）/ `selected`（无损路径数组）/ `items`（同序的尽力而为文件属性）/ `targetDir` / `targetIsDirectory` / `selectedCount` / `firstPath` / `cwd` / `cwdSource` / `windowDir` / `appearance` / `plugin` / `app`；动作期另有 `contextAgeMs` / `contextFallback`。
- 20 个 `FW_*` 便利视图（高频标量）与上下文文件生命周期管理：新增 `FW_OPTION_KEY` 让插件可按 Option 键输出替代菜单；`contexts/` 目录 0700、文件 0600、单次脚本执行后删除、10 分钟残留兜底；终端动作的一次性脚本结束自删上下文文件并在 `exec` 登录 shell 前 `unset` 全部键。
- 终端布局新增 `split=center`：不调整 Finder，在当前屏幕居中创建 3:2 的终端窗口，优先取可用高度的 80%。
- 工具栏 Finder 上下文改用 JSON 无损传输，路径包含换行、引号、中文或首尾空格时不再被分行或裁剪。
- 动作期上下文重采样：点击菜单项时扩展在该菜单的 action 中重新采集 `targetedURL()` / `selectedItemURLs()`，宿主构造 `phase=action` 的新上下文与新上下文文件，并记 `contextAgeMs`；采集失败才退回构建期快照并记 `contextFallback=snapshot`。
- 结构化 JSONL 运行日志：`logs/run-YYYY-MM-DD.001.jsonl`，每行一个完整 JSON 对象；单文件 1 MiB 分段、单条输出 16 KiB 截断（头尾保留 + 省略标记）、按本地日历日保留 7 天、段数异常写一条 `event=logCap` 并发一次通知且不丢日志。可用 `jq -c` 逐行解析，失败提示与通知点击打开当日首段。
- `schema: 2` 契约校验：未声明或声明为 1 的 v1 插件被明确拒绝并给出可操作升级提示，覆盖右键菜单提示项、工具栏点击通知、安装器校验、菜单栏插件详情与工具栏按钮列表；高于当前支持的 schema 提示升级宿主。
- 受限的 `finderRename=true` 动作能力：后台命令成功后返回一个 NUL 结尾的绝对路径，宿主验证并在 Finder 中选中文件、发送 Return 进入原生重命名模式；按键只定向发送给 Finder，不向插件开放任意输入注入。
- 工具栏按钮修饰键分流：菜单项可声明 `primary=true` 作为普通点击时优先直接执行的一级默认动作；按住 ⌥ 点击则始终显示完整菜单。

## 1.2、变更

- 插件元信息 `schema` 升到 2，`minAppVersion` 统一为 `2.0.0`；`Configs/Base.xcconfig` 的 `MARKETING_VERSION` 同步 2.0.0。
- 宿主不再注入位置参数，位置参数留给插件自定义用途；工作目录为 `context.cwd`（`targetDir` → `windowDir` → home，绝不为空）。
- 内置插件模板、市场仓库全部插件与本机插件统一迁移到 `FW_CONTEXT_FILE` / `FW_*` 契约；多选改用 `jq -j` NUL 分隔无损读取。
- 文档同步：`README` 4.3 / 5.2 / 5.4 / 5.5 / 6.3、`DESIGN` 第 2 节现状、第 3.3 节示例与第 6 节契约、`Resources/TemplatePlugin/README.md`、市场仓库 README。
- 「新建插件」固定使用随 App 发布的内置模板，不再受网络状态或暂停维护的市场模板影响；内置模板同步为 `main.sh` / `README.md` / `DEVELOPMENT.md` 三文件结构，示例菜单显示文案统一为英文。
- 安装插件前展示市场、GitHub 仓库或本地目录来源，并明确说明插件可以执行本机命令、访问用户文件；任意 GitHub 仓库插件默认以停用状态安装，须审阅后显式启用。

## 1.3、修复

- 修复从不同 Xcode / DerivedData 路径启动多个同 Bundle ID 调试 App 时，菜单栏同时出现多个 FinderWand-Dev 的问题；新实例会在创建菜单栏项前精确终止旧 PID，并在并发启动时只保留一个胜者。
- 插件「备份后安装」改为崩溃一致的事务替换：先完成旧插件长期备份，再把新插件复制到同卷候选目录，最后用 macOS 原子目录交换提交；提交前旧插件始终位于正式路径，失败会返回具体原因。
- 手动触发的 v2.0.0 预发布从 `Unreleased` 生成 Release Notes，避免 RC 说明为空；正式 tag 仍读取归档后的版本段。
- 测试版更新检查会识别后续 RC，以及营销版本号同为 `2.0.0` 的正式版，避免 RC 用户被版本比较挡住。
- 发布产物的 `.sha256` 只记录 DMG 文件名，不再包含 GitHub Runner 的绝对路径，下载后可直接执行标准校验命令。
- GitHub Actions 生成 RC tag 与 App 构建时间时统一使用 `Asia/Shanghai`，不再沿用 Runner 默认的 UTC。
- 开发包与发布包使用固定 Apple Development 签名，便于覆盖安装后复用系统授权。从 ad-hoc 版本迁移时可能需要重新授权一次。
- 工具栏弹出菜单支持 `font=bold`，插件可用它为提示标题加粗。

## 1.4、移除

- 移除 v1 的 `FW_CURRENT_DIR`、有损换行拼接的 `FW_SELECTED_PATHS`、位置参数 `$1` 当前目录 / `$2..` 选中项，以及由 `bash=` 命令路径推导 `FW_PLUGIN_DIR` 的做法。
- 移除 `~/.config/FinderWand/run.log` 单文件 + `run.log.1` 轮转机制，改由 `logs/` 下的 JSONL 分段日志承载。

## 1.5、升级提示（v1.6.0 → v2.0.0）

- **这是破坏性重构**：v1 插件不会被兼容执行，宿主会明确提示「需升级到 v2 契约」。升级前请先把本机插件与市场仓库插件更新到 v2 版本（本机插件已迁移，市场仓库可从「安装插件」重新拉取）。
- 插件改造要点：`main.sh` 头部 `schema: 2`、`minAppVersion: 2.0.0`；用 `$PWD` 取当前目录；单路径与计数用 `FW_FIRST_PATH` / `FW_SELECTED_COUNT`；多选从 `FW_CONTEXT_FILE` 的 `selected` 数组无损读取（模板 `fw_selected_paths()` 可直接复用）。
- 日志路径变更：排障请看 `~/.config/FinderWand/logs/` 下按天分段的 `.jsonl`；`scripts/uninstall.sh --purge-config` 会清除整个 `logs/` 目录。

# 2、历史版本

## 2.1、v1.6.0（2026-12-16，当前）

### 2.1.1、新增

- Finder 工具栏按钮：插件在元信息里写 `entries: [toolbar]`（可与 `contextMenu` 同时写）即可用作 Finder 工具栏按钮，一个插件一个按钮。插件只有一个菜单项时点击直接执行，有多个时弹出菜单，支持多级子菜单。在菜单栏「Finder 工具栏」中生成按钮，按住 ⌘ 拖到 Finder 工具栏即可；第一次点击时请允许 FinderWand 控制「访达」。
- 工具栏按钮图标：元信息 `toolbarIcon` 可指定插件文件夹内的图片或 `sf:<SF Symbol 名>`，按模板图片渲染，随明暗模式切换；在 macOS 26 下不显示系统自动补的灰色底板，仅显示图标本身。
- 终端分屏：菜单项参数 `split=` 配合 `terminal=`，在新终端窗口打开当前目录并与 Finder 窗口等分屏幕；`split=true`（或 `vertical`）上下分屏，`split=horizontal` 左右分屏。系统终端与 iTerm 都支持，右键菜单与工具栏都可用。
- `terminal=` 不写 `bash=` 时只打开终端并 cd 到当前目录。
- 插件脚本新增环境变量 `FW_ENTRY`（`contextMenu` / `toolbar`），可按触发方式输出不同菜单。
- 用户可见偏好改为纯文本 `~/.config/FinderWand/settings.json`（dev 版 `settings-dev.json`）：`terminalApp` 与 `pluginsDirectory` 可直接查看、编辑；插件目录默认改为独立的 `~/.config/FinderWandPlugins/`，运行日志固定留在 App 配置目录。
- 终端驱动框架：`TerminalDriver` 协议 + 注册表，新增终端只需实现一个驱动并注册一行；`terminal=<终端 id>` 自动可用。

### 2.1.2、变更

- 终端动作不再以「模拟键入」投递命令行，改为执行临时目录里的一次性脚本（执行后自删、`exec` 保持交互）。iTerm 用 `create window/tab with default profile command`，系统终端用 `open <.command>`，两者都不再回显 `cd`、`FW_*` 环境变量、命令与参数，也不再有清屏闪烁；`run.log` 内容保持不脱敏。
- 菜单栏「终端应用」设置从 UserDefaults 迁到 `settings.json`，首次启动自动迁移旧值；缺省仍为系统「终端」，所选终端未安装时自动回退。
- 单元测试补充一次性脚本、驱动片段、终端 id 解析与插件目录路径解析的断言（42 个测试通过）。
- 升级提示：插件目录默认改为 `~/.config/FinderWandPlugins/`。从 v1.5.2 升级时，把原来的 `~/.config/FinderWand/` 插件文件搬到新目录，或在 `settings.json` 里把 `pluginsDirectory` 指回旧路径；偏好与 `run.log` 仍留在 `~/.config/FinderWand/`。

## 2.2、v1.5.2（2026-11-27）

### 2.2.1、变更

- 菜单栏的版本号并入「关于」：标题改为「关于 FinderWand (v1.5.2)」，测试版、开发版在版本号后附 `beta-<短哈希>` 或 `dev`；点击仍打开 GitHub 仓库主页。原来单独一行的版本号（点击打开当前版本 Release 页）已移除，更新说明可在「检查更新」的「软件更新」窗口查看。

## 2.3、v1.5.1（2026-11-27）

### 2.3.1、修复

- 「从指定插件仓库安装」先校验仓库地址再请求：owner、repo 不符合 GitHub 命名规则（含空格、中文、`..` 等）时直接提示「仓库地址不合法」，不再拼出指向别处的请求地址；分支名做百分号编码，去掉拼接 URL 时的强制解包。
- 单元测试补充仓库地址解析、校验与 URL 拼接。

## 2.4、v1.5.0（2026-11-27）

### 2.4.1、新增

- 一键更新：「软件更新」窗口点「下载并安装」后，App 自己下载新版 dmg，按 Release 附带的 `.sha256` 校验，核对 BundleID、版本与签名，替换 `/Applications/FinderWand.app` 并重新打开。App 自己下载的文件不带隔离属性，升级后打开不会再提示「已阻止打开」。替换过程写入 `~/Library/Logs/FinderWand/update.log`，失败时恢复旧版本。
- dmg 里新增「如果提示已阻止打开.txt」：首次从浏览器下载安装被拦截时，按说明在终端执行 `xattr -dr com.apple.quarantine /Applications/FinderWand.app`。

### 2.4.2、变更

- 检查更新改用独立的「软件更新」窗口（左侧图标，右侧版本对比与更新说明，底部按钮和下载进度），替代原来居中竖排的弹窗；更新说明按内容高度显示，去掉 GitHub 自动附加的「Full Changelog」行。
- 「有新版本」通知点击后打开「软件更新」窗口，不再直接下载 dmg。
- Release 正文改为取 `CHANGELOG.md` 中对应版本一节（`scripts/release-notes.sh`），App 内能看到具体更新内容。

## 2.5、v1.4.0（2026-11-27）

### 2.5.1、新增

- 后台动作执行失败（退出码非 0）时发系统通知，显示插件名、菜单项标题和输出首行，点击打开 `run.log`；菜单项写 `notify=false` 可关闭。
- 终端支持 iTerm：菜单栏新增「终端应用」（终端 / iTerm），`terminal=true` 按该设置打开；插件也可写 `terminal=iterm` 或 `terminal=terminal` 固定终端。选中的终端未安装时用系统「终端」。

### 2.5.2、变更

- 检查更新弹窗里的更新说明按 Markdown 渲染（标题、列表、粗体、代码、链接），显示在可滚动的文本区里，不再显示原始 Markdown。
- 终端动作的结果写入 `run.log` 时带上实际使用的终端与 osascript 退出码，没有自动化权限等失败可在日志里看到。
- `scripts/build.sh`、`scripts/package-dmg.sh` 不再写死 Xcode 路径：已设 `DEVELOPER_DIR` 时照用，否则用 `xcode-select` 指向的 Xcode，指向 CommandLineTools 时取 `/Applications` 下版本最高的 `Xcode*.app`（逻辑在 `scripts/select-xcode.sh`）。
- 单元测试补充 `terminal=` 与 `notify=` 解析、更新说明渲染。

## 2.6、v1.3.0（2026-11-27）

### 2.6.1、新增

- 插件元信息新增 `timeout`（秒，0.1 ~ 2.0）：构建右键菜单时该插件的超时，缺省仍为 1.5s。
- 输出协议新增 `image=`：菜单项可显示插件文件夹内的图片（或 base64 图片），16pt 原样显示。
- 右键里的「执行失败 / 执行超时」提示项可点击，打开 `run.log`；构建期失败的输出也写入 `run.log`。
- 右键「请先启动 FinderWand（点击启动）」可点击直接启动主 App。
- 启动 30s 后及之后每天静默检查一次更新，有新版本时发系统通知（点击下载），同一版本只提醒一次。
- 单元测试：覆盖插件输出解析与元信息解析、`enabled` 写回。

### 2.6.2、变更

- 右键菜单响应更快：扩展轮询响应的间隔由 20ms 缩短到 5ms；主 App 优先处理最新的右键请求，跳过扩展已放弃等待的过期请求。
- 某个插件迟迟不返回时，主 App 在 2.3s 截止，该插件按超时提示，其余插件的菜单照常显示。
- 后台动作改在独立队列执行，耗时动作不再拖慢紧随其后的右键菜单。
- 构建期脚本超时时，右键菜单提示「执行超时」，与「执行失败，退出码 N」区分。
- `run.log` 超过 1MB 时轮转为 `run.log.1`，只保留 1 份旧日志。
- 右键分隔线加长为 `-------------------`。
- 开发版 App 名称由「FinderWand Dev」改为「FinderWand-Dev」，BundleID 不变。

### 2.6.3、移除

- 菜单栏「刷新右键菜单」：右键菜单本就每次实时生成，该项只重建菜单栏自身菜单，名不副实。

### 2.6.4、修复

- 后台动作（未设 `terminal=true` 的 `bash=`）运行超过 1.5s 会被强制终止（`run.log` 中记为 `exit=15` 或 `exit=-1`），如 OpenIn 的「iTerm 分屏」。现在后台动作运行到脚本自行结束。
- 插件输出超过约 64KB 时脚本写阻塞，最终被判超时、输出被截断。
- 插件脚本在后台派生子进程时，主 App 会一直等到子进程结束才返回菜单，期间右键菜单超时显示「请先启动 FinderWand」。
- 主 App 与扩展之间的请求、响应文件改为原子写入，避免偶发读到半截 JSON 导致菜单为空或动作丢失。
- 扩展超时后未取走的响应文件不再在扩展容器内堆积。
- 安装插件时调用 `tar`、`ditto` 的输出改为丢弃，避免输出过多时卡住安装。


## 2.7、v1.2.1（2026-11-23）

### 2.7.1、变更

- App 显示名称由「Finder Wand」改为「FinderWand」（中间无空格）：App 包名改为 `FinderWand.app`，菜单栏、通知、右键占位文案及 Finder 扩展显示名同步更新（开发版为「FinderWand Dev」）。BundleID 不变，设置与插件目录不受影响。
- 升级提示：从旧版升级时，请先删除「应用程序」中的旧 `Finder Wand.app`，再拖入新版，避免两个同 BundleID 的 App 并存。
- `uninstall.sh` 同时清理新旧两种名称的 App。

## 2.8、v1.2.0（2026-10-10）

### 2.8.1、变更

- `PluginService` 改为直接用 `osascript` 在「终端」中执行命令。

### 2.8.2、修复

- Finder 右键菜单在已挂载的外接/网络卷（如 NAS，`/Volumes/...`）下不显示：Finder Sync 的目录观察不跨卷边界，仅注册根卷 `/` 无法覆盖独立挂载的卷。改为注册当前所有已挂载卷，并监听卷的挂载/卸载/改名事件动态刷新。
- 子进程缺少 locale 环境变量导致非 ASCII 数据丢失：补充 locale 环境变量，确保中文等非 ASCII 输出不被截断。

## 2.9、v1.1.0（2026-07-19）

### 2.9.1、新增

- 安装插件（菜单「安装插件」子菜单，三种来源）：从插件市场按 id、从指定 GitHub 仓库（落地文件夹名为仓库名）、从指定本地目录导入。已安装同名插件时可选「备份后安装」（压缩为 `<id>-bak<时间戳>.zip` 后整体替换）或「覆盖安装」（同名覆盖、保留其它文件）。
- 已安装插件管理增强：菜单显示插件图标（`iconUrl`，圆角）；「查看详情」窗口展示图标、版本、作者、标签、简介与 `previewUrl` 预览图，并提供作者主页/说明/定位入口；「导出为 zip…」分享插件；「卸载插件…」将插件移到废纸篓（可恢复）。
- 安装输入框支持粘贴等标准编辑快捷键。

### 2.9.2、变更

- 「新建插件」改为优先从插件市场拉取最新 `TemplatePlugin`，拉取失败时回退到 App 内置模板。
- 系统通知改为串行错峰投递（最小间隔），避免短时连发的「进度 → 结果」通知被系统折叠进通知中心。

## 2.10、v1.0.0（2026-07-19）

### 2.10.1、新增

- 插件目录化：一个插件 = 一个文件夹，文件夹名即插件 id，入口固定 `main.sh`，插件资源（图标、预览图等）放在同一文件夹内。
- 插件元信息：`main.sh` 头部以 `# --- ... # ---` 注释块声明 `schema` / `id` / `title` / `description` / `iconUrl` / `previewUrl` / `tags` / `version` / `author` / `authorUrl` / `minAppVersion` / `enabled`，供信息展示与安装校验（解析不执行脚本、按 mtime 缓存）。
- 菜单栏「已安装插件」入口：展示每个插件的标题、id、版本、作者、标签、状态、简介，并提供「在 Finder 中显示」「查看说明」（存在 `README.md` 时）与「启用/停用」快速开关。
- 菜单栏「新建插件」：从 App 内置模板生成一个新插件文件夹（同名则加时间戳后缀），并通知与打开该文件夹。
- 插件 `README.md` 约定：作为该插件面向用户的使用说明（人读），与 `main.sh` 头部的元信息（机读）分离。
- 切换插件启用态后以系统通知反馈结果。

### 2.10.2、变更

- 右键菜单只加载「含 `main.sh` 的插件文件夹」，顶层散放的 `.sh` 不再加载（破坏性变更，旧脚本需迁入各自文件夹）。
- 插件目录传入脚本的环境变量新增 `FW_PLUGIN_DIR`（插件所在目录）。
- 安装体验：dmg 卷图标与 App 图标保持一致，并为安装窗口加入自定义背景图（HiDPI，Retina 下铺满窗口）。

## 2.11、v0.1.9（2026-07-19）

### 2.11.1、变更

- Finder Sync 扩展的显示名（CFBundleDisplayName）按构建配置区分：开发版为「Finder Wand Dev」，正式版为「Finder Wand」。系统「登录项与扩展」里可区分两套扩展，避免误启用开发版扩展导致右键菜单空白或延迟。
- 右键菜单构建性能优化：主 App 由串行执行插件目录下各 `.sh` 改为并行执行（保序），呼出右键菜单的等待时延从「各脚本耗时之和」降到「最慢的单个脚本」。
- 右键菜单占位文案区分：主 App 未启动（请求超时无响应）时显示「请先启动 Finder Wand」引导；主 App 在运行但无插件输出可显示项时显示「Finder Wand（无可用菜单）」。

## 2.12、v0.1.8（2026-07-18）

### 2.12.1、新增

- 菜单栏常驻应用（LSUIElement）：刷新、打开插件目录、当前版本号（点击打开对应 Release 页）、检查更新、开机自动运行（首次默认开启，基于 SMAppService）、关于、退出。
- Finder 右键动态菜单（Finder Sync 扩展）：在任意路径遍历 `~/.config/FinderWand/*.sh`，按 xbar 精简协议生成多级菜单，支持条件显示/隐藏、`bash`/`paramN`、`terminal=true`、`href`、`disabled`、`sfimage` 图标；脚本执行由非沙箱主 App 承担（沙箱扩展经容器文件 + Darwin 通知与主 App 通信）。
- App 图标与菜单栏品牌模板图标（随深浅色自适应）。
- 打包发布流水线：推送 tag 由 GitHub Actions 构建 `.dmg` 并发布 GitHub Release。

### 2.12.2、修复

- 打包脚本 `package-dmg.sh` 用 `codesign --deep` 重签会清空内嵌 Finder Sync 扩展的 entitlements（含 app-sandbox），导致扩展无法加载、右键无菜单。改为构建期 ad-hoc 签名并从内到外带 entitlements 重签。
- Asset Catalog 因缺少根 `Contents.json` 且各 `Contents.json` 含字面量 `\n`（非法 JSON），导致 App 图标与菜单栏图标完全不被编译。已修复，并修正 `gen-appicon.sh` / `gen-menubar-icon.sh` 生成逻辑。
- 右键菜单：`sfimage` 图标按深浅色着色、禁用项图标同步置灰、分隔线字符调整为 `----------`。

### 2.12.3、说明

- Finder Sync 右键菜单不支持文本颜色/字体与原生分隔线（仅 `title`/`action`/`image`/`enabled`/`tag`/`state`/`indentationLevel`/子菜单），分隔线以短横线模拟。
- 「检查更新」依赖仓库为公开：当前仓库为私有，未鉴权 API 返回 404，会提示「若仓库为私有请设为公开」。

## 2.13、v0.1.0 至 v0.1.7（2026-07-18）

- 开发与验证过程中的迭代构建，均已被 v0.1.8 取代。其中早期包存在扩展签名/加载缺陷（`--deep` 重签问题），相关 Release/tag 已删除，请勿使用。
