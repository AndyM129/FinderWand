# 1、FinderWand 简介

FinderWand（访达的魔杖）是一款 macOS 菜单栏 App，在 Finder 右键菜单中动态注入可执行的多级菜单项。菜单内容由插件目录（默认 `~/.config/FinderWandPlugins/`）下的插件脚本按 xbar 精简协议输出决定，点击菜单项可执行 shell 等命令、在终端运行或打开链接。

- 技术栈：Swift + AppKit，Deployment Target macOS 14.0（推荐 15 及以上）。
- 分发：无付费 Apple 开发者账号，采用 ad-hoc 签名，通过 GitHub Releases 提供 `.dmg`。
- 仓库：https://github.com/AndyM129/FinderWand

# 2、功能特性

- 菜单栏常驻应用（不占用 Dock）：刷新、打开插件目录、新建插件、已安装插件管理、版本号、检查更新、开机自动运行、关于、退出。
- Finder 右键动态菜单：在任意路径或选中文件后呼出右键菜单，遍历已启用插件并按其输出实时生成多级菜单，支持条件显示/隐藏。覆盖本地卷与已挂载的外接/网络卷（如 NAS），卷插拔后自动适配。
- 目录化插件：一个插件 = 一个文件夹，自带元信息、说明与资源，便于管理与后续分享。
- 插件管理：菜单栏查看插件信息、快速启用/停用、查看说明、在 Finder 中显示。
- 自动更新与开机自启。自 v2.3.0 起通过 Sparkle 检查更新，安装包由 GitHub Releases 提供。首次运行默认开启开机自启。

# 3、安装与首次启用

## 3.1、安装

1. 从 https://github.com/AndyM129/FinderWand/releases 下载最新 `FinderWand-vX.Y.Z.dmg`。
2. 打开 dmg，将 App 拖入「应用程序」。
3. 由于是 ad-hoc 签名且未公证，首次打开可能被 Gatekeeper 拦截：在「访达」中右键 App 选「打开」，或到「系统设置 → 隐私与安全性」允许打开。

## 3.2、启用 Finder 扩展

1. 启动一次 FinderWand（菜单栏出现图标）。
2. 打开「系统设置 → 通用 → 登录项与扩展 → 访达扩展」，勾选「FinderWand」。
3. 若右键菜单访问「桌面/文档/下载」等受保护目录需要，请在「系统设置 → 隐私与安全性 → 完全磁盘访问」中为 FinderWand 授权（一次性设置，避免每次弹窗）。
4. 正式使用只应启用与所运行 App 对应的一套扩展：Dev 版与正式版 bundle id 不同，两套 App + 两套扩展可共存；若启用的是「FinderWand-Dev」而运行的是正式版，dev 扩展会等待未运行的 dev App 响应，表现为右键菜单延迟且只有置灰占位项。开发期遗留的扩展请在「登录项与扩展」中取消勾选。

# 4、使用

## 4.1、菜单栏

- 刷新：重新枚举插件并重建菜单。
- 打开插件目录：在 Finder 打开 `settings.json` 中 `pluginsDirectory` 指定的目录（默认 `~/.config/FinderWandPlugins/`）。
- 新建插件：从内置模板生成一个新插件文件夹并打开。
- 已安装插件：查看各插件信息，快速启用/停用、查看说明、在 Finder 中显示。
- 检查更新 / 开机自动运行 / 关于 / 退出。

v2.3.0 预览版打开菜单栏菜单后，可按 ⌘O 打开插件目录、⌘U 立即检查更新、⌥⌘U 切换自动检查更新、⌥⌘L 切换开机启动。

## 4.2、右键菜单

在任意目录或选中若干文件后呼出 Finder 右键菜单，即可看到各已启用插件生成的菜单项。当前目录与选中项会传入插件脚本，插件可据此决定显示哪些项。

各插件一级菜单的显示顺序可在「设置 → 插件」中拖拽调整。顺序保存为 `settings.json` 的 `contextMenuPluginOrder` 数组（元素为插件 id）；未列入该数组的插件按 id 升序排在末尾。

## 4.3、配置

App 配置目录为 `~/.config/FinderWand/`，与插件目录分开：

| 文件 | 说明 |
| --- | --- |
| `settings.json`（dev 版 `settings-dev.json`） | 用户可见偏好，纯文本 JSON，可直接查看与编辑；首次启动自动生成 |
| `logs/run-YYYY-MM-DD.001.jsonl` | 主 App 结构化 JSONL 日志：每行一个 JSON 对象，单文件 1 MiB 分段（`.002`、`.003`…），单条输出 16 KiB 截断，按本地日历日保留 7 天 |
| `contexts/` | 单次脚本执行的上下文 JSON 临时目录（0700 / 文件 0600），脚本结束后删除 |

日志可用 `jq -c` 逐行查看，例如 `jq -c 'select(.event == "build") | {ts, pluginId, menuKind: .context.menuKind, target: .context.target, selected: .context.selected}' ~/.config/FinderWand/logs/run-*.001.jsonl`。

`settings.json` 字段：

| 字段 | 默认值 | 说明 |
| --- | --- | --- |
| `terminalApp` | `terminal` | 菜单栏「终端应用」的选择；可选 `terminal` / `iterm`，未安装或非法值自动回退系统「终端」 |
| `pluginsDirectory` | `~/.config/FinderWandPlugins` | 插件目录，支持 `~` 开头或绝对路径；相对路径视为非法并回退默认值 |
| `contextMenuPluginOrder` | `[]` | Finder 右键菜单中插件一级菜单的 id 顺序；未列出的插件按 id 升序追加到末尾 |

- 配置目录与插件目录是否纳入版本管理由用户自行决定，App 不初始化 git 仓库。
- 修改 `settings.json` 后重启 App 生效（App 启动时读取一次）；在菜单栏切换「终端应用」会立即写回文件。
- 终端动作把 `cd`、环境变量与命令写进系统临时目录里的一次性脚本，执行后自删；结构化 JSONL 日志仍记录命令路径与参数，内容不脱敏。

# 5、插件开发

## 5.1、目录结构

一个插件就是插件目录下的一个文件夹，文件夹名即插件 id：

```
~/.config/FinderWandPlugins/   # 默认插件目录，可在 settings.json 修改
  my-plugin/
    main.sh        # 固定入口，元信息在头部
    README.md      # 使用说明（可选，给人读）
    icon.png       # 图标、预览图等资源（可选）
    preview.png
```

只有「含 `main.sh` 的文件夹」会被加载；顶层散放的 `.sh` 不再加载。新建插件可直接用菜单栏「新建插件」。

## 5.2、元信息

在 `main.sh` 头部、紧跟 shebang，用 `# --- ... # ---` 注释块声明。因为是注释，脚本执行时会被忽略，不影响性能；App 只读取文本解析、不执行脚本。

```bash
#!/bin/bash
# ---
# schema: 2
# id: my-plugin
# title: 我的插件
# description: 一句话简介
# iconUrl: icon.png
# previewUrl: https://example.com/preview.png
# tags: [git, vcs]
# version: 1.0.0
# author: your-name
# authorUrl: https://github.com/your-name
# minAppVersion: 2.0.0
# enabled: true
# ---
```

字段说明：

| 字段 | 含义 |
| --- | --- |
| schema | 上下文契约版本，必须为 `2`；`1` 或未声明会被明确拒绝并提示升级（见 5.4） |
| id | 插件唯一标识，安装后即文件夹名，须为文件系统安全 slug |
| title | 插件标题（缺省用文件夹名） |
| description | 简介 |
| iconUrl | 图标，`http(s)://` 为网络图，否则为插件文件夹内相对图 |
| previewUrl | 预览效果图，规则同上 |
| tags | 标签，内联数组，如 `[git]`、`[git, vcs]` |
| version | 插件版本 |
| author | 作者 |
| authorUrl | 作者主页 |
| minAppVersion | 安装所需最低 App 版本 |
| enabled | 启用开关，仅显式为 `false` 时不加载，缺省视为启用 |
| timeout | 构建右键菜单时的超时秒数，缺省 1.5，可设 0.1 ~ 2.0 |
| entries | 使用方式，`[contextMenu]`（Finder 右键菜单，缺省）、`[toolbar]`（Finder 工具栏按钮），可写 `[contextMenu, toolbar]` |
| toolbarIcon | 工具栏按钮图标：插件文件夹内的图片，或 `sf:<SF Symbol 名>`；只取形状，随明暗模式着色 |

## 5.3、输出协议（xbar 精简子集）

`main.sh` 每次被调用时，把要显示的菜单项按行输出到标准输出：

- 每个非空行是一个菜单项。
- 前导 `--` 对表示层级：无前缀为一级，`--` 为二级，`----` 为三级，依此类推。
- 纯 `-` 且长度不小于 3 的行是分隔线。
- 标题与参数用 ` | ` 分隔，参数为 `key=value`（value 可用双引号包裹）：
  - `bash=<可执行>` 配合 `param0..paramN=<参数>`：点击后台执行命令。退出码非 0 时发系统通知（点击打开当日日志首段）。
  - `notify=false`：后台执行失败时不发系统通知。
  - `finderRename=true`：后台命令成功后，把标准输出中唯一一个 NUL 结尾的绝对路径交给宿主；宿主在 Finder 中选中该文件并发送 Return 进入原生重命名模式。该受限能力需要 FinderWand 的辅助功能权限，不允许插件注入任意按键。
  - `terminal=true`：改为在终端中运行（可见输出），用哪个终端按菜单栏「终端应用」设置（终端 / iTerm）。终端里只显示命令的输出，不显示 `cd`、`FW_*` 环境变量与命令行本身。
  - `terminal=iterm` / `terminal=terminal`：固定在 iTerm / 系统「终端」中运行，不看菜单栏设置。选中的终端未安装时用系统「终端」；取值对应终端驱动的 id，新增终端时可直接写新 id。
  - 只写 `terminal=`、不写 `bash=`：只打开终端并 cd 到当前目录。
  - `split=left|right|top|bottom` 配合 `splitSize=` 支持按点数、百分比或分数灵活分栏；旧值继续兼容为 50% 分栏。`finderFrame=` 与 `openWindowFrame=` 可分别控制两个窗口，`openApp=` 与 `openTarget=` 可打开并布局任意 App 窗口。
  - `href=<url>`：点击打开链接。
  - `disabled=true`：不可点击（置灰）。
  - `primary=true`：标记工具栏按钮普通点击时优先直接执行的一级动作。仅有一个有效的一级 `primary` 时生效；按住 ⌥ 点击始终显示完整菜单。
  - `sfimage=<SF Symbol 名>`：菜单项图标（随深浅色自动着色）。
  - `image=<插件文件夹内的相对路径或 base64 图片>`：菜单项图片（16pt，原样显示），与 `sfimage` 同时给出时优先用它。
- 脚本不输出任何行即不显示，可用于条件显示/隐藏。

说明：Finder Sync 右键菜单不支持文本颜色/字体与原生分隔线，分隔线以短横线模拟。

## 5.4、运行环境

契约 v2（`main.sh` 元信息必须写 `schema: 2`，旧契约插件会被明确拒绝并提示升级）：

- 结构化上下文写在 `FW_CONTEXT_FILE` 指向的 JSON 文件里：`schema` / `requestId` / `phase`（`build` / `action`）/ `entry` / `menuKind` / `target`（可为 null）/ `selected`（无损路径数组）/ `items`（与 `selected` 同序的尽力而为文件属性）/ `targetDir` / `selectedCount` / `firstPath` / `cwd` / `cwdSource` / `windowDir` / `appearance` / `optionKey` / `plugin` / `app`，动作期另有 `contextAgeMs` / `contextFallback`。完整分层与示例见 `DESIGN.md` 6.2 / 6.3。
- 宿主**不注入位置参数**（留给插件自定义用途），工作目录已设为 `context.cwd`（`targetDir` → `windowDir` → home，绝不为空），用 `$PWD` 取当前目录。
- `FW_*` 便利视图（缺失或可空时为空串）：`FW_CONTEXT_FILE`、`FW_PHASE`、`FW_ENTRY`、`FW_MENU_KIND`、`FW_TARGET_PATH`、`FW_TARGET_DIR`、`FW_SELECTED_COUNT`、`FW_FIRST_PATH`、`FW_REQUEST_ID`、`FW_PLUGIN_ID` / `FW_PLUGIN_VERSION` / `FW_PLUGIN_DIR`、`FW_APP_VERSION`、`FW_APP_CHANNEL`、`FW_PLUGINS_DIR`、`FW_CONFIG_DIR`、`FW_LOG_PATH`、`FW_APPEARANCE`、`FW_OPTION_KEY`、`FW_WINDOW_DIR`。`FW_OPTION_KEY` 为 `true` 时，插件可在右键菜单构建阶段输出替代的子菜单。
- **不提供有损的多路径环境变量**：多选一律读 JSON 的 `selected` 数组。模板 `Resources/TemplatePlugin/main.sh` 的 `fw_selected_paths()` 用 `/usr/bin/jq -j '.selected[]? | . + "\u0000"'` 输出 NUL 分隔、`read -r -d ''` 逐项读取，路径含换行/引号/中文时无损；无 jq 时回退 `python3`。
- 点击菜单项时扩展在 action 中重新采集上下文，宿主构造 `phase=action` 的新上下文与上下文文件，并记 `contextAgeMs`；采集失败才退回构建期快照并记 `contextFallback=snapshot`（见 `DESIGN.md` 6.4）。

## 5.5、Finder 工具栏按钮

元信息写了 `entries: [toolbar]` 的插件可以用作 Finder 工具栏按钮，一个插件一个按钮：

1. 菜单栏「Finder 工具栏」中选择插件 →「生成按钮…」，Finder 会选中生成的按钮（位于 `~/Applications/FinderWand Toolbar/`）。
2. 按住 ⌘ 把它拖到 Finder 窗口的工具栏上。移除时按住 ⌘ 拖出。
3. 点击按钮时，插件以 `FW_ENTRY=toolbar` 运行，上下文来自 JXA 读取的 Finder 最前窗口（`menuKind=toolbar`、`windowDir`），目录与选中项先以 JSON 无损传给宿主，再经 `FW_CONTEXT_FILE` 传给插件。普通点击会优先直接执行唯一有效的一级 `primary=true` 项；未声明 primary 时保持原规则，即只有一个菜单项才直接执行。按住 ⌥ 点击始终弹出完整菜单。
4. 第一次点击时系统会询问是否允许 FinderWand 控制「访达」，请选择允许。

示例（点击按钮即打开终端并与 Finder 上下分屏）：

```bash
#!/bin/bash
# ---
# title: 终端分屏
# entries: [toolbar]
# toolbarIcon: sf:apple.terminal
# ---
echo "在终端打开 | terminal=true split=vertical primary=true"
```

## 5.6、说明文档

插件目录可放 `README.md` 作为面向用户的使用说明；它与 `main.sh` 头部的元信息分离，机读信息在元信息、人读说明在 README。菜单栏「已安装插件」在检测到 `README.md` 时会提供「查看说明」。

# 6、开发说明

## 6.1、环境准备

- macOS 14+、Xcode 26 或更新（`scripts/build.sh` 未设 `DEVELOPER_DIR` 时用 `xcode-select` 指向的 Xcode；指向 CommandLineTools 时取 `/Applications` 下版本最高的 `Xcode*.app`，也可自行设 `DEVELOPER_DIR` 指定）。
- 需安装 XcodeGen：`brew install xcodegen`（工程文件由 `project.yml` 生成，不手动维护 `.xcodeproj`）。
- 代码补全（SourceKit-LSP）依赖 `buildServer.json`，由构建产物自动生成。

## 6.2、开发与编译

- 工程结构：主 App 源码在 `Sources/`，Finder Sync 扩展在 `FinderSyncExtension/`，两端共享代码在 `Shared/`（如 IPC 协议 `FWIPC.swift`）。
- 本地编译：`./scripts/build.sh [Debug|Release]`（默认 Debug）。脚本内部先 `xcodegen generate` 再 `xcodebuild`，DerivedData 固定在 `./.build/DerivedData`。
- FinderWand v2.3.0 起，完整构建日志保存在 `.build/logs/`，失败时终端显示关键诊断和日志路径。
- 设置页回归：在 macOS 图形会话构建 Debug 后，运行 `python3 scripts/test-settings-shortcuts.py`。自检使用临时插件文件，覆盖粘贴、关闭、退出及未保存保护。
- 在 Xcode 中开发：先 `xcodegen generate` 生成 `FinderWand.xcodeproj` 再打开。
- Dev 版与正式版 bundle id、扩展显示名均不同（见 `project.yml`：Dev 版显示名 `FinderWand-Dev`），可与正式版共存、互不干扰。

## 6.3、调试

- 编译产物在 `./.build/DerivedData/Build/Products/<Config>/FinderWand[-Dev].app`。
- 首次调试需在「系统设置 → 通用 → 登录项与扩展 → 访达扩展」勾选对应扩展（Dev 版为「FinderWand-Dev」）。
- Finder Sync 扩展由 Finder 托管为独立进程。**改动扩展（尤其是 `directoryURLs` 等注册逻辑）后，需重启主 App 并重启 Finder（`killall Finder`）才会重新加载生效。**
- 日志：扩展内 `NSLog` 输出可在「控制台」App 按进程名 `FinderWandSync` 过滤查看；主 App 运行日志见 `~/.config/FinderWand/logs/run-YYYY-MM-DD.001.jsonl`（每行一个 JSON 对象，可 `jq -c` 逐行解析）。
- 验证菜单覆盖范围时，分别在本地路径、外接盘、NAS（`/Volumes/...`）下右键确认。

## 6.4、提交

- 分支：日常开发在 `dev`，稳定后合入 `master`/`main`。
- Commit 遵循 Conventional Commits：`<type>(<scope>): <subject>`，type 用 `feat`/`fix`/`refactor`/`docs`/`chore` 等，scope 为模块名（如 `PluginService`、`photos`）。正文可用中文。
- 代码改动后先本地编译通过再提交；注释用中文，标识符/日志/UI 文案保持原样（详见 `AGENT.md`）。

## 6.5、发版

- 更新版本号与 `CHANGELOG.md`（版本号遵循语义化版本，变更按「新增/变更/修复…」分类）。
- 打 tag 并推送：`git tag vX.Y.Z && git push origin vX.Y.Z`，GitHub Actions（`.github/workflows/build-release.yml`）会自动构建并发布正式版 Release（`.dmg`）。
- 手动触发 workflow（`workflow_dispatch`）可发布 beta 预发布版本。
- 推送检查：`.github/workflows/build-check.yml` 在推送到 `develop`、`master` 和功能分支时跑 Debug XCTest 与免签名 Release 编译，纯文档改动跳过。
- 预览发布工作流持续排队时，确认该运行已取消，并在远端 `develop` 对应的干净工作树运行 `env CHANNEL=beta ./scripts/package-dmg.sh`。校验摘要通过后，以同一提交和产物 tag 创建 GitHub 预发布，上传 DMG 与 SHA-256，再核对远端 tag 指向、预发布标记与附件。
- 本地打包 `.dmg`：`scripts/package-dmg.sh`（本机因 TCC 限制 `hdiutil` 可能失败，正式产物以 CI 为准）。
- 注：插件（默认 `~/.config/FinderWandPlugins/` 下）是独立仓库、独立版本，与 App 发版无关。

# 7、文档

- `PRD.md`：项目目标与需求。
- `DESIGN.md`：架构与设计方案（持续维护）。
- `Plans & Progress.md`：任务拆解与进展。
- `CHANGELOG.md`：版本更新日志。
- `AGENT.md`：协作与开发规范。

# 8、许可证

见仓库根目录 `LICENSE`。
