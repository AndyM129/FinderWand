> 本文档是对 `PRD.md` 中任务的拆解，用于逐个任务推进，并在各子任务下记录、维护计划、开发、测试的进展与进度，以及相关决定与结论，避免遗忘或反复修改。
>
> 状态图例：`未开始` / `进行中` / `已完成` / `已搁置`

# 1、总体说明

## 1.0、插件右键菜单排序（2026-12-22，已完成）

- 设置页「插件」列表左侧提供拖拽手柄，可拖动排序；松开后把全部已安装插件 id 按顺序写入 `settings.json` 的 `contextMenuPluginOrder`。
- `PluginService.installedPlugins()` 先按配置顺序返回插件，未配置或已卸载的 id 自动忽略；未列入配置的插件继续按 id 升序追加，兼容旧配置。
- 右键菜单构建沿用插件并行执行、按下标回填结果的链路，因此最终一级菜单顺序与设置页一致；新增 6 项排序逻辑单测，完整 118 项测试通过。
- 2026-12-23（v2.1.0 开发版）：插件列表统一管理把手显隐，悬停把手时显示张手光标，拖动时显示握手光标。松手后原地更新现有行的顺序，避免重建列表时图标闪动。AppKit 窗口回归覆盖向上、向下拖动和原地松手，验证行视图复用及配置写入，完整 118 项测试通过。

## 1.1、技术栈与约束

- 语言与框架：Swift + AppKit。
- 目标系统：Deployment Target macOS 14.0（最低支持），推荐运行环境 macOS 15 及以上。
- 分发方式：无付费 Apple 开发者账号，仅通过 GitHub Releases 提供 `.dmg` 安装包，不做公证（notarization）。
- 权限约束：使用过程中涉及文件夹权限时，不得出现授权弹窗或提示。
- 参考项目：EdgeMark（打包与 GitHub Actions 配置参考），xbar（插件脚本协议参考）。
- 代码仓库：github.com/andym129/FinderWand（用于 Releases 发布、检查更新、关于页跳转）。

## 1.2、里程碑划分

- 每个里程碑完成后都应可打包为 `.dmg` 并在 GitHub Releases 发布。
- 里程碑顺序：M0 工程初始化，M1 打包与发布流水线，M2 菜单栏基础功能，M3 Finder 右键菜单核心能力，M4 自动更新与开机自启，M5 插件协议完善，M6 插件元信息、目录化与分享安装，M7 插件市场按 ID 安装，M8 Finder 工具栏按钮与终端分屏。
- 说明：先跑通打包与发布流程（M1），再逐步叠加功能。

# 2、里程碑拆解

## 2.1、M0：工程初始化（状态：已完成）

目标：搭建可编译运行的最小 AppKit 工程骨架。

技术决策：

- 工程生成：采用 XcodeGen（`project.yml` 声明式生成 `.xcodeproj`），工程文件不纳入版本管理，避免 `pbxproj` 冲突。
- 版本区分：单 target，通过 Build Configuration（`Debug` / `Release`）加 `xcconfig` 区分 Dev 版与正式版的 BundleID、App Name。不使用两个独立 target。
- 构建缓存：通过构建脚本与 CI 统一传入 `-derivedDataPath ./.build/DerivedData`，将 DerivedData 固定到项目根目录下，独立维护。
- 签名：无付费账号，本地 ad-hoc 签名（`CODE_SIGN_IDENTITY = -`），不强制签名。
- Xcode：本机装有 Xcode 26.x，命令行通过 `DEVELOPER_DIR` 指向 Xcode.app 调用 `xcodebuild`（当前 `xcode-select` 指向 CommandLineTools，不改全局配置）。

任务：

- 创建 Xcode 工程（App 类型，AppKit 生命周期，非 Storyboard 可选）。
- 配置应用为菜单栏常驻应用（`LSUISafeElement` / `LSUIElement`，不显示 Dock 图标）。
- 配置编译、构建缓存路径到项目根目录下的特定文件夹（`./.build/DerivedData`），独立维护，避免受其他项目影响或被清理删除。
- 通过 Build Configuration 加 `xcconfig` 区分两套配置：
  - 开发版（Debug）：BundleID `io.github.andym129.dev.finder-wand`，App Name `FinderWand-Dev`（2026-11-27 由 `FinderWand Dev` 改为 `-Dev` 后缀）。
  - 正式版（Release）：BundleID `io.github.andym129.finder-wand`，App Name `FinderWand`。
- 建立基础目录结构与代码分层（App 入口、菜单栏控制器、插件加载、动作执行）。
- 将 Deployment Target 设为 macOS 14.0 并写入工程配置。

进展记录：

- 已完成。工程结构：`project.yml`（XcodeGen）、`Configs/{Base,Dev,Release}.xcconfig`、`Sources/{main.swift,AppDelegate.swift}`、`scripts/build.sh`。
- `main.swift` 为应用入口，`AppDelegate` 创建菜单栏 `NSStatusItem`，M0 菜单仅含「退出 Finder Wand」，占位图标用系统符号 `wand.and.stars`。
- 已验证 Debug 与 Release 两套配置均 `BUILD SUCCEEDED`：
  - Debug（开发版）：`Finder Wand Dev.app`，BundleID `io.github.andym129.dev.finder-wand`。
  - Release（正式版）：`Finder Wand.app`，BundleID `io.github.andym129.finder-wand`。
  - 两者 `LSUIElement = true`（菜单栏常驻，无 Dock 图标），`LSMinimumSystemVersion = 14.0`。
- DerivedData 已固定到 `./.build/DerivedData`；`.xcodeproj` 由 XcodeGen 生成，不纳入版本管理。
- 2026-11-23（v1.2.1）：App 显示名称由「Finder Wand」改为「FinderWand」（无空格），`PRODUCT_NAME`、`CFBundleDisplayName`、扩展显示名、UI 文案与文档同步更新；产物改为 `FinderWand[ Dev].app`。BundleID 不变。
- 构建命令：`./scripts/build.sh [Debug|Release]`（脚本自动探测 Xcode.app 并设置 `DEVELOPER_DIR`）。

## 2.2、M1：打包与发布流水线（状态：已完成）

目标：实现 `.dmg` 打包与 GitHub Releases 自动发布，优先跑通打包与发布流程。

任务：

- 参考 EdgeMark 的 `.github/workflows` 配置搭建 CI。
- 构建产物打包为 `.dmg`。
- 版本号与测试版标识（beta、commit 短哈希、时间戳）注入构建流程。
- 触发策略：推送 tag（如 `v0.1.0`）时构建并发布正式版 Release，`workflow_dispatch` 手动触发构建测试版。
- 自动创建 GitHub Release 并上传 `.dmg`。

进展记录：

- 已编写打包脚本 `scripts/package-dmg.sh`：生成工程，编译 Release 通用二进制（arm64 + x86_64），注入渠道/commit/时间戳到 Info.plist（键 `FWBuildChannel`、`FWGitCommit`、`FWBuildTimestamp`，供 M2 版本显示），ad-hoc 重签后用 `hdiutil` 产出 `.dmg` 与 `.sha256`。
- 已编写 `.github/workflows/build-release.yml`：tag `v*` 触发正式版（`prerelease=false`，版本取自 tag），`workflow_dispatch` 触发测试版（`prerelease=true`，tag 形如 `v0.1.0-beta-<短哈希>-<时间戳>`）；用 `softprops/action-gh-release@v2` 创建 Release 并上传产物。CI 内通过 `setup-xcode` 与 `brew install xcodegen` 准备环境。
- 参考实现：EdgeMark 的 `.github/workflows/build.yml`（hdiutil 打包 + action-gh-release 的做法）。
- 本地已验证：编译成功、版本与元信息注入成功、ad-hoc 签名成功。`.dmg` 生成本地被阻断：本机对包含 `.app` 的目录执行 `hdiutil create` 返回「操作不被允许」（TCC/App Management 限制，普通文件夹打包正常），该步骤留待 GitHub Actions（macOS runner）首次运行验证。
- CI 已验证通过：为使 `workflow_dispatch` 可用，已将 `master`（默认分支）快进到 `dev` 并推送。网页手动触发 beta 成功产出并可正常安装使用，产物名 `FinderWand-v0.1.0-beta-71356b4-20260718112152.dmg`，测试版命名格式 `v<版本>-beta-<短哈希>-<时间戳>` 符合预期。
- 正式版已验证：推送 tag `v0.1.0` 成功触发正式版 Release，产物可正常安装。后续正式版发布方式即为推送 `vX.Y.Z` tag。

## 2.3、M2：菜单栏基础功能（状态：已完成）

目标：实现系统菜单栏图标及其下拉子菜单（不依赖 M4 的项除外）。

范围说明：「检查更新」「开机自动运行」依赖 M4 的自动更新能力，随 M4 一并开发，M2 不实现。

任务：

- 菜单栏显示 App 图标，点击弹出菜单。
- 菜单项：刷新（重新加载配置）。
- 菜单项：打开插件目录（在 Finder 中打开 `~/.config/FinderWand`，目录不存在时自动创建）。
- 分割线。
- 菜单项：当前版本号显示（区分正式版与测试版，测试版格式 `v0.1.0（beta-<短哈希>-<时间戳>）`，复用 M1 注入的 `FWBuildChannel`/`FWGitCommit`/`FWBuildTimestamp`）。
- 菜单项：关于 FinderWand（在浏览器打开项目 GitHub 主页）。
- 分割线。
- 菜单项：退出 FinderWand。

进展记录：

- 已新增 `Sources/AppInfo.swift`：集中提供版本号、构建渠道、仓库地址、插件目录（`~/.config/FinderWand`）、当前版本 Release 页地址。`displayVersion` 按渠道输出：正式版 `v0.1.0`，测试版 `v0.1.0（beta-<短哈希>-<时间戳>）`，本地开发 `v0.1.0（dev）`。
- 已新增 `Sources/MenuBarController.swift`：承接菜单栏 `NSStatusItem` 与菜单构建/动作（刷新、打开插件目录、版本号、关于、退出）。`AppDelegate` 精简为仅创建该控制器。
- 「打开插件目录」会先 `createDirectory(withIntermediateDirectories:)` 再用 `NSWorkspace` 打开，目录不存在时自动创建。已验证可正常创建并打开 `~/.config/FinderWand`。
- 「当前版本号」改为可点击，点击打开当前版本对应的 Release 页（`releaseTag`：正式版 `vX.Y.Z`，测试版 `vX.Y.Z-beta-<短哈希>-<时间戳>`；本地开发无对应 tag，改为打开 Releases 列表页）。
- 「关于」打开仓库主页 `https://github.com/AndyM129/FinderWand`（PRD 已同步修正为「仓库主页」）。
- 2026-11-27 调整：单独的版本号菜单项并入「关于」，标题改为「关于 FinderWand (vX.Y.Z)」（`AppInfo.aboutVersion`：正式版 `v1.5.1`，测试版 `v1.5.1 beta-<短哈希>`，本地开发 `v1.5.1 dev`），点击仍打开仓库主页；原「点击版本号打开当前版本 Release 页」入口随之移除。
- Debug 配置 `BUILD SUCCEEDED`。

## 2.4、M3：Finder 右键菜单核心能力（状态：已完成）

目标：在任意路径下呼出 Finder 右键菜单时，动态生成菜单项并执行动作。

任务：

- 选型确认：Finder 右键菜单扩展实现方式（如 Finder Sync Extension 或其他方案），需满足无权限弹窗约束。
- 每次呼出右键菜单时遍历插件目录下的 `.sh` 文件，每个 `.sh` 对应一个一级菜单项。
- 将当前所在路径与所有选中文件路径传入 `.sh`。
- 菜单项点击时执行指定动作（shell / python / nodejs 等命令）。

进展记录：

- 方案调研（2026-07-18）：对比 Finder Sync Extension、Services 菜单、自建方案，结论是 Finder Sync Extension 是唯一能满足「任意路径、每次右键动态生成多级菜单」的受支持 API，倾向采用。关键事实与风险如下。
- 可行性（可行）：
  - 右键菜单入口：实现 `FIFinderSync` 子类的 `menu(for:)`，`FIMenuKindContextualMenuForItems`/`ForContainer` 覆盖「选中项/空白处」两种右键场景。
  - 覆盖任意路径：`FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]`（监控根目录）即可让菜单在任意路径出现，多方来源验证可行。
  - 获取上下文：`targetedURL()` 拿右键点击的目标，`selectedItemURLs()` 拿所有选中项（仅在 `menu(for:)` 及其 action 内有效）。
  - 动态多级菜单：`menu(for:)` 返回的 `NSMenu` 支持子菜单嵌套，可按脚本输出构建。
- 主要风险：
  - R1（高，无付费账号）：扩展必须随包分发且需签名。ad-hoc 签名（无 Developer ID）下，Gatekeeper 要求用户先手动信任并打开主 App，才能启用扩展；`.dmg` 分发会带 quarantine，需用户清除或批准。首次启用需在「系统设置 > 通用 > 登录项与扩展」手动开启。可用但有一次性手动门槛，且跨系统版本稳定性需实测。
  - R2（高，沙箱强制）：Finder Sync 扩展必须开启 App Sandbox，否则系统拒绝加载。沙箱内无法自由执行任意 `.sh` 或访问任意路径（子进程继承沙箱）。因此需架构拆分：沙箱内的扩展只负责收集路径与构建菜单，把「执行脚本」通过 XPC 委托给非沙箱的主 App 执行。
  - R3（中）：`menu(for:)` 是同步调用，若右键时同步跑脚本决定菜单项，脚本慢会卡住 Finder。需设超时与快速返回策略。
  - R4（中，与「无权限弹窗」约束冲突）：主 App（非沙箱）执行脚本访问「桌面/文档/下载」等 TCC 保护目录时，首次会触发系统授权弹窗。规避方式是让用户一次性授予「完全磁盘访问」，属一次性设置而非每次弹窗。
  - R5（低到中）：监控根目录 `/` 属非常规用法，我们只用右键菜单、不加 badge，额外开销有限，但需实测。
- 架构结论：主 App（非沙箱, LSUIElement）+ Finder Sync Extension（沙箱, appex）通过 XPC 通信；扩展负责菜单 UI 与路径收集，主 App 负责遍历 `.sh`、执行脚本与解析输出。
- 待决策：是否接受 R1/R4 的一次性手动设置（信任 App、开启扩展、授予完全磁盘访问）作为使用前提；是否先做技术验证（spike）确认 ad-hoc 扩展能在你的 macOS 26 上加载并弹出右键菜单，再正式开发 M3。
- 决策（2026-07-18）：采用 Finder Sync Extension 方案；用户接受一次性手动设置；先做 spike 验证。
- spike 已构建（2026-07-18）：
  - `project.yml` 新增 `FinderWandSync`（`app-extension`，沙箱）target 并嵌入主 App（`Contents/PlugIns/FinderWandSync.appex`）。
  - `FinderSyncExtension/FinderSync.swift`：`FIFinderSync` 子类，监控根目录 `/`，`menu(for:)` 提供「Finder Wand: 测试点位」菜单项，点击发送 Darwin 通知。
  - `Sources/SpikeMonitor.swift`：主 App 监听该 Darwin 通知，收到后向 `~/.config/FinderWand/spike.log` 追加时间戳，验证「沙箱扩展 → 非沙箱主 App」链路。
  - 构建校验：Debug `BUILD SUCCEEDED`，appex 正确嵌入；Info.plist 含 `NSExtensionPointIdentifier=com.apple.FinderSync`、`NSExtensionPrincipalClass=FinderWandSync.FinderSync`；BundleID `io.github.andym129.dev.finder-wand.FinderSync`；ad-hoc 签名且含 `app-sandbox` 权限。
  - 待用户手动验证：启动 App 注册扩展 → 系统设置开启扩展 → 任意路径右键应出现菜单项 → 点击后 `spike.log` 应追加记录。
  - spike 结论（2026-07-18，已验证）：菜单项在任意路径右键出现，点击后 `spike.log` 正常追加。证明 ad-hoc 扩展可加载、菜单可全局出现、「沙箱扩展 → 非沙箱主 App」链路成立。可进入 M3 正式实现。
- slice 1 已实现（2026-07-18，每个 `.sh` = 一级菜单项，点击经主 App 执行）：
  - IPC 方案：扩展容器文件 + Darwin 信号（不使用 App Group）。`Shared/FWIPC.swift` 为两 target 共享常量（Darwin 名、插件目录、IPC 目录推导）。
  - 扩展 `FinderSync.swift`：枚举插件目录 `.sh`（需 `temporary-exception` 读权限），每个作为一级菜单项；点击时收集当前目录与选中项，写请求 JSON 到扩展容器 IPC 目录并发 Darwin 通知。
  - 主 App `PluginActionService.swift`：监听 Darwin 通知，读取扩展容器内的请求，执行脚本（尊重 shebang，传入 argv 与 `FW_CURRENT_DIR`/`FW_SELECTED_PATHS`），结果写 `~/.config/FinderWand/run.log`。
  - 已用示例插件 `~/.config/FinderWand/hello.sh` 便于验证。
  - 构建校验：Debug `BUILD SUCCEEDED`，扩展权限含 `.config/FinderWand/` 读例外。待用户运行验证右键出现「hello」项、点击后 `run.log` 记录脚本输出。
  - 修正（2026-07-18）：沙箱扩展直接读插件目录不可行（`home` 解析为容器、`temporary-exception` 实测未生效，右键显示「无插件」）。改为「清单中转」方案：主 App 枚举 `.sh` 并把清单写入扩展容器内（`.../Data/Library/Application Support/FinderWandIPC/manifest.json`），扩展只读自己容器内的清单构建菜单，无需任何插件目录读权限。主 App 在启动、收到扩展 refresh 通知、以及插件目录变更（`DispatchSource` 监听）时刷新清单。已移除扩展的 `temporary-exception` 权限。`Sources/DarwinObserverRegistry.swift` 按通知名分发 Darwin 通知。
  - 修正（2026-07-18）：点击菜单项无反应，定位为 `NSMenuItem.representedObject` 无法跨 Finder Sync 的 XPC 存活；改用菜单项 `title` 回查清单取脚本路径（title 可靠存活）。
  - slice 1 已验证通过（2026-07-18）：右键任意路径出现 `hello`，点击后 `run.log` 记录脚本执行结果（`exit=0`、`currentDir`、`selected`、stdout 均正确）。整条链路成立：扩展菜单 → title 回查清单 → 写请求到容器 → Darwin → 主 App 执行脚本 → 写日志。诊断代码已移除。
- slice 2 已实现（2026-07-18，xbar 风格动态多级菜单，待运行验证）：
  - IPC 升级为「请求/响应」往返：扩展在 `menu(for:)` 内写 build 请求并轮询 build 响应（超时 2.5s），主 App 收到 build 通知后遍历插件目录执行每个 `.sh`、解析输出为菜单规格返回。清单机制已废弃。
  - 精简插件协议（`Sources/PluginOutputParser.swift`）：每行一个菜单项；前导 `--` 对表示层级；纯 `-`（>=3）为分隔线；`标题 | key=value`，支持 `bash=`/`paramN=`、`href=`、`disabled=true`；脚本不输出即不显示（条件显示/隐藏）。
  - 动作执行（`Sources/PluginService.swift`）：可执行叶子在构建时登记 `actionId`（含点击上下文），点击时扩展用菜单项 `tag` 携带 `actionId` 通知主 App，主 App 执行 `bash`（带 `FW_CURRENT_DIR`/`FW_SELECTED_PATHS` 与 argv）或打开 `href`，结果写 `run.log`。
  - 每脚本执行超时 1.5s，避免卡 Finder。
  - 示例插件 `~/.config/FinderWand/hello.sh` 已改写为多级 + 条件显示示例。
  - 构建校验：Debug `BUILD SUCCEEDED`。
- 2026-07-19，slice 2 修复与增强：
  - 修复：菜单栏菜单是启动时一次性构建的静态菜单，改 `enabled` 后不点刷新不更新。改为持久 `NSMenu` + `NSMenuDelegate.menuNeedsUpdate`，每次打开前 `populateMenu` 重新枚举，插件启用态/版本/开机自启勾选等动态信息实时。
  - 增强：插件子菜单新增「停用该插件 / 启用该插件」快速开关，改写 `main.sh` 头部 `enabled` 字段（`PluginMetadataStore.setEnabled` 仅改动块内 enabled 行：已有则改值、块内无则在闭合前插入、无块则在 shebang 后插入最小块；写入后失效该文件缓存）。
  - 构建校验：Debug `BUILD SUCCEEDED`。待用户运行验证：右键出现「Finder Wand 示例」及其子菜单，选中文件时出现「对所选执行」，点击子项执行成功（`run.log` 记录、终端/浏览器/默认程序被正确调起）。
  - 风险待观察：`NSMenuItem.tag` 是否跨 Finder Sync XPC 稳定存活（representedObject 已证实不存活）；若 tag 也丢失需改用其他标识。
  - slice 2 已验证通过（2026-07-18）：多级子菜单正常显示，点击子项能执行。确认 `NSMenuItem.tag` 可跨 Finder Sync XPC 存活。M3 核心能力（任意路径动态多级菜单 + 条件显示 + 脚本执行）完成。
  - 已知问题（2026-07-18，v0.1.1 正式版安装后暴露，待 fix）：
    - 现象：正式版右键仅显示置灰「Finder Wand」，且延迟一两秒。
    - 根因：Finder 实际启用的是开发版扩展（`登录项与扩展`显示为「Finder Wand Dev」，是开发期反复运行 dev 构建注册遗留），但用户运行的是正式版 App。dev 扩展把 build 请求写进 dev 容器并等 dev App 响应，而 dev App 未运行 → 2.5s 超时 → 空菜单占位。延迟与空菜单同源。
    - 成因：dev/release 用不同 BundleID（`…dev.finder-wand` vs `…finder-wand`），两套 App + 两套扩展可共存，开发期启用了 dev 那套。
    - 待做修复方向：1) 扩展的 CFBundleDisplayName 按 config 区分（「Finder Wand Dev」/「Finder Wand」），避免混淆；2) 文档说明正式使用只应安装/启用一套；3) 主 App 未运行时的占位文案改为引导（如「请先启动 Finder Wand」）；4) 结合 M4 开机自启保证主 App 常驻；5) 评估降低 `menu(for:)` 同步等待时延。
    - 已修复（2026-07-19，方向 1 落地）：扩展的 CFBundleDisplayName 改为按 config 区分（Debug「Finder Wand Dev」/ Release「Finder Wand」），系统「登录项与扩展」里可区分 dev 与正式版扩展，避免误启用另一套导致 build 请求写入非运行 App 的容器而超时空菜单。实现方式：`project.yml` 为扩展新增自定义构建设置 `FW_EXT_DISPLAY_NAME`（Debug/Release 两套取值），扩展 `Info.plist` 与 `project.yml` 的 `info.properties` 均将 `CFBundleDisplayName` 改为 `$(FW_EXT_DISPLAY_NAME)`；不改 `PRODUCT_NAME`，避免影响 `PRODUCT_MODULE_NAME` 与 `NSExtensionPrincipalClass` 解析。Debug 编译校验 `BUILD SUCCEEDED`，产物内 appex `CFBundleDisplayName` 为「Finder Wand Dev」。方向 2/3/4/5 仍待办。
    - 已优化（2026-07-19，方向 5 落地）：降低 `menu(for:)` 同步等待时延。主 App 侧 `PluginService.buildNodes` 原为串行执行插件目录下每个 `.sh`（总耗时为各脚本之和，单个慢脚本会拖累后续），改为并行执行（`DispatchQueue(concurrent)` + `DispatchGroup`），结果按文件名顺序回填保证菜单顺序稳定；总耗时从「各脚本之和」降到「最慢的单个脚本」。`serialize`/`registerAction` 仍在原串行队列上执行，无并发写 `actions` 表的风险。Debug 编译校验 `BUILD SUCCEEDED`。方向 2/3 仍待办（方向 4 已由 M4 开机自启覆盖）。
    - 已优化（2026-07-19，方向 3 落地）：主 App 未运行时右键占位文案改为引导语。采用方案 1（不引入进程探测）：扩展 `menu(for:)` 按 `requestMenuSpec` 结果区分两种占位。请求无响应/超时（返回 nil，主 App 大概率未启动）显示「请先启动 Finder Wand」；主 App 有响应但无菜单项（返回空数组，在运行但无插件输出可显示项）显示「Finder Wand（无可用菜单）」。研究过的替代方案 2a（扩展内 `NSWorkspace.runningApplications` 查进程，沙箱下返回信息受裁剪、可靠性存疑）与 2b（主 App 写心跳文件、扩展读新鲜度，最准确但引入常驻定时器与新鲜度窗口）均未采用，理由是方案 1 已覆盖绝大多数场景且零额外常驻开销。Debug 编译校验 `BUILD SUCCEEDED`。方向 2 仍待办。
  - 已补文档（2026-12-16，方向 2 落地）：`README.md` 3.2 新增第 4 条，说明正式使用只应启用与所运行 App 对应的一套扩展、两套扩展共存的成因与误启用后的表现（右键延迟 + 置灰占位）。至此方向 1/2/3/4/5 全部落地，M3 该组遗留无待办。
  - 已修复的打包缺陷（2026-07-18，v0.1.1 正式版「右键完全无菜单项」根因）：
    - 根因：`scripts/package-dmg.sh` 注入 Info.plist 后用 `codesign --force --deep --sign -` 重签，`--deep` 连带重签内嵌 Finder Sync 扩展并丢失其 entitlements（含 `com.apple.security.app-sandbox`）。Finder Sync 扩展必须沙箱，无沙箱权限被系统拒绝加载 → 右键无任何菜单。dev 用 `build.sh`（不重签）故正常。
    - 已本地复现确认：`--deep` 重签后 appex entitlements 变空。
    - 修复：只重签外层 App（`codesign --force --sign -`，不加 `--deep`）；因仅改动了 App 顶层 Info.plist，内嵌扩展不动、签名保留。已验证重签后 appex 保留 sandbox 权限，且 app/appex 签名均校验通过。
    - 影响：已发布的 v0.1.1 受此缺陷影响，需重新出包（下个 tag 的 CI 构建即为修复版）。

## 2.5、M4：自动更新与开机自启（状态：已完成）

目标：实现版本检查更新与开机自动运行。

任务：

- 检查更新：查询 GitHub Releases 是否有新安装包，有则弹窗提示（新版本号、更新说明、立即安装按钮）。优先复用成熟开源组件（如 Sparkle，需评估无签名场景下的可用性）。菜单项插入到「版本号」与「关于」之间。
- 开机自动运行：菜单项可切换状态，App 首次运行时默认开启。菜单项插入到「检查更新」之后。
- 备注：「关于 FinderWand」已在 M2 实现。

进展记录：

- 决策（2026-07-18）：检查更新采用自研轻量方案（不引入 Sparkle），规避 ad-hoc 无公证下的签名/appcast 负担。
- 已新增 `Sources/UpdateChecker.swift`：查询 `releases/latest`（自动排除 prerelease），归一化 tag（去 `v` 与 `-beta` 后缀）并语义化比较；有新版回调返回版本号、更新说明、`.dmg` 下载地址与 Release 页地址。
- 已新增 `Sources/LoginItemManager.swift`：基于 `SMAppService.mainApp` 实现开机自启（enable/disable/toggle/状态查询），并提供首次运行默认开启（`UserDefaults` 标记，仅执行一次）。
- `MenuBarController` 新增菜单项：「检查更新」（弹窗提示已是最新/失败/发现新版，新版可下载安装包或打开 Release 页）、「开机自动运行」（勾选态反映状态，点击切换）。菜单顺序：刷新、打开插件目录、分割线、版本号、检查更新、开机自动运行、关于、分割线、退出。
- `AppDelegate` 在启动时调用首次运行默认开启开机自启。
- 构建校验：Debug `BUILD SUCCEEDED`。待运行验证：菜单出现两项且行为正确；首次运行后「开机自动运行」默认勾选；检查更新在有/无新版/失败时提示正确。
- 注意：`SMAppService` 从非 `/Applications` 路径（如 DerivedData 的 dev 构建）注册可能受限，正式验证以安装后的 Release 包为准。
- 已验证（v0.1.4 起）：安装后启动即提示「登录项已添加」，开机自启默认开启；右键菜单正常。检查更新在仓库为公开时可用（当前仓库为私有，未鉴权 API 返回 404，已在 UpdateChecker 中给出「未找到正式版发布，若仓库为私有请设为公开」的友好提示）。

## 2.6、M5：插件协议完善（状态：已完成）

目标：在 M3 已实现的 xbar 精简子集基础上，增强 `.sh` 插件协议。

任务：

- 参考 xbar 插件协议（CONTRIBUTING 文档）扩展更多能力：如菜单项图标、`refresh=true`、`terminal=true`（真正开终端执行）、`open=`/文件打开、颜色与字体等。
- 完善错误可视化：脚本执行失败或超时在菜单中给出提示。
- 备注：基础的层级菜单、条件显示、`bash`/`param`/`href`/`disabled`、脚本自行决定显示项，已在 M3 slice 2 实现。

进展记录：

- 已实现的增强（本轮，用户选择的子集：terminal / sfimage / 颜色字体 / 错误可视化）：
  - `terminal=true`：点击时在 Terminal 中运行命令（主 App 写临时 `.command` 包装脚本并 `open -a Terminal`），默认仍后台静默执行。
  - `sfimage=<SF Symbol>`：为菜单项设置图标（扩展侧 `NSImage(systemSymbolName:)`）。
  - `color=<名或#RRGGBB>` / `font=<字体>` / `size=<字号>`：通过 `attributedTitle` 应用文本样式。
  - 错误可视化：构建期某个脚本退出码非 0（含超时）时，注入一个不可点击的「⚠️ <脚本>（执行失败，退出码 N）」提示项；动作执行结果继续写 `run.log`。
  - 涉及文件：`PluginOutputParser.swift`（新增字段与参数解析）、`PluginService.swift`（序列化新字段、terminal 执行、构建期错误节点）、`FinderSync.swift`（图标与样式渲染）。
  - 构建校验：Debug `BUILD SUCCEEDED`。待运行验证：图标/颜色显示、`terminal=true` 打开终端执行、脚本报错时出现警告项。
  - 未做：`refresh=true`（对右键菜单意义较小，用户未选）。
  - 调研结论与修正（2026-07-18，依据 Apple `FIFinderSync.h` 头文件说明）：Finder Sync 右键菜单只保留菜单项的 `title`/`action`/`image`/`enabled`/`tag`/`state`/`indentationLevel` 与子菜单，**不支持 `attributedTitle`（即无法设置文本颜色/字体），也不支持原生分隔线**（`NSMenuItem.separator()` 显示为空行）。据此修正：
    - 文本颜色/字体：确认不支持，已移除 `color`/`font`/`size`；`disabled=true` 恢复为「置灰」（`enabled` 属性受支持）。
    - 分隔线：原生不支持（顶层与子菜单皆然），统一以一条禁用的灰色横线 `──────────` 模拟。
    - 图标：`image` 受支持，但模板图在 Finder Sync 下不会随深浅色自动适配，改为在扩展内按当前系统外观（`AppleInterfaceStyle`）用 `SymbolConfiguration(paletteColors:)` 着色（暗色白、浅色黑）。
    - 示例插件 `example.sh` 已按上述能力更新（移除颜色/字体演示）。
  - 图标与外观修正（2026-07-18，随 App 图标一并处理）：
    - 右键菜单 `sfimage` 图标：Finder Sync 下模板图不自动适配深浅色，改为按 `AppleInterfaceStyle` 用 `SymbolConfiguration(paletteColors:)` 着色；禁用项图标同步降透明度，与置灰标题一致。
    - 分隔线字符由 `──────────` 调整为 `----------`。
  - App 图标 / 菜单栏图标接入（2026-07-18）：
    - 新增 `Sources/Assets.xcassets`（`AppIcon.appiconset` + `MenuBarIconTemplate.imageset`），`Base.xcconfig` 设 `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`，`MenuBarController` 用 `NSImage(named: "MenuBarIconTemplate")`（模板图）。
    - 关键坑：Asset Catalog 曾因缺少根 `Contents.json` 且各 `Contents.json` 内含字面量 `\n`（非法 JSON）而完全不被 actool 编译（App 图标、菜单栏图标都不生效）。已补根 `Contents.json` 并修正为合法 JSON；`gen-appicon.sh` / `gen-menubar-icon.sh` 生成逻辑也已修复（逐行真实换行输出、去掉非标准/冲突条目、不再改 project.yml）。
  - v0.1.8 已整体验证通过：App 图标、菜单栏品牌图标、右键动态菜单（图标着色/禁用置灰/分隔线/终端执行/条件显示）均正常，未发现明显 bug。
- 备注：示例插件 `~/.config/FinderWand/hello.sh` 由用户自行维护，未覆盖其内容。

## 2.7、M6：插件元信息、目录化与分享安装（状态：已完成；slice 1-5 随 v1.0.0 发布，分享/安装由 M7 与 v1.1.0 落地）

目标：为「插件分享与一键安装」打基础。引入插件元信息、把插件从「单文件 `.sh`」升级为「目录化插件」，并支持 `enabled` 启用开关。详细设计见 `DESIGN.md`。

设计结论（2026-07-19，讨论已闭合，详见 `DESIGN.md`）：

- 目录化：一个插件 = 一个文件夹，文件夹名 = 插件 id（运行期身份），入口固定 `main.sh`，资源（图标/预览图等）放在同一文件夹内。
- 元信息：在 `main.sh` 头部紧跟 shebang 的 `# --- ... # ---` 注释块声明，字段 `schema` / `id` / `title` / `description` / `iconUrl` / `previewUrl` / `tags` / `version` / `author` / `authorUrl` / `minAppVersion` / `enabled`。
- 解析：受限 `key: value` 子集，自研解析，不引入 YAML 依赖；`tags` 支持 `[a, b]` 内联数组；未知 key 忽略；缺失给兜底。
- `enabled`：仅当存在且为 `false` 时不加载（不执行、不出菜单），缺省视为启用。
- 图片：`iconUrl` / `previewUrl` 支持网络图（`http(s)://`）与插件文件夹内相对图，相对路径限制在插件文件夹内。
- 加载：右键菜单只加载「含 `main.sh` 的插件文件夹」，顶层散放 `.sh` 静默忽略（破坏性变更）。
- 性能：脚本执行保持并行；元信息与 `enabled` 读取按「路径 + mtime」缓存，右键热路径近乎零新增开销。

任务拆解：

- 元信息解析器：新增独立解析模块（读文件头文本、受限 `key:value` 子集、`# --- ... # ---` 边界、`tags` 内联数组、按路径+mtime 缓存），不执行脚本。
- 枚举逻辑改造：`PluginService.buildNodes` 由「列顶层 `*.sh`」改为「列插件文件夹 → 定位 `main.sh` → 读元信息判 `enabled` → 启用者并行执行」，按文件夹名排序；顶层散放 `.sh` 忽略。
- 相对资源解析：`iconUrl` / `previewUrl` 的网络图与文件夹内相对图解析，含路径穿越校验。
- `enabled` 开关：热路径按 `enabled=false` 跳过加载。
- 分享/安装（当时列为后续，已由 M7 与 v1.1.0 落地）：插件导出/打包为文件夹、从来源一键安装，安装时 `id` 落盘文件夹名做文件系统安全与路径穿越校验、`minAppVersion` 版本校验。
- 迁移与文档：现有顶层 `example.sh` / `demo-*.sh` / `hello.sh` 迁入各自文件夹；在示例与文档中给出目录化插件样例与迁移说明。
- 示例插件：提供一个符合目录化规范的完整示例插件（含元信息、预览图）。

进展记录：

- 2026-07-19：完成设计讨论并闭合，结论写入 `PRD.md`（第 2、3 节）、本文件（本节）与 `DESIGN.md`。
- 2026-07-19，slice 1（目录化加载 + 元信息解析 + enabled）已实现并验证通过：
  - 新增 `Sources/PluginMetadata.swift`：`PluginMetadata` 结构 + `PluginMetadataStore`。只读文件头文本、受限 `key: value` 子集、读到闭合 `# ---` 即停、绝不执行脚本；`tags` 支持 `[a, b]` 内联数组；未知 key 忽略；按「路径 + mtime」缓存。
  - 改造 `PluginService.buildNodes`：由「列顶层 `*.sh`」改为「列插件文件夹 → 定位 `main.sh` → 读元信息判 `enabled` → 启用者并行执行」，按文件夹名排序保序；顶层散放 `.sh` 忽略；错误提示项以插件 id 标识。
  - `run` 新增环境变量 `FW_PLUGIN_DIR`（插件所在目录），便于目录化插件引用自带资源。
  - 新增目录化示例插件 `~/.config/FinderWand/example/main.sh`（含元信息头 + 全能力演示）。
  - 迁移提醒：现有顶层 `example.sh` / `demo-*.sh` / `hello.sh` 不再加载，需迁入各自文件夹（如 `xxx/main.sh`）。
  - 验证：本地编译运行，目录化加载与 `enabled` 开关均有效。
- 2026-07-19，slice 2（菜单栏「已安装插件」信息入口 + 启用开关）已实现：
  - `PluginService` 抽出 `InstalledPlugin` 结构与 `installedPlugins()` 枚举方法（含禁用者），`buildNodes` 复用它并过滤启用项。
  - `MenuBarController` 新增「已安装插件（N）」子菜单：每个插件显示标题（勾选态反映启用/停用），其子菜单展示 ID、版本、作者、标签、状态、简介，并提供「在 Finder 中显示」打开插件文件夹（菜单栏非 Finder Sync，`representedObject` 可正常使用）。
  - 修复：菜单栏原为启动时一次性构建的静态菜单，改 `enabled` 后不点刷新不更新；改为持久 `NSMenu` + `NSMenuDelegate.menuNeedsUpdate`，每次打开前 `populateMenu` 重新枚举，插件启用态/版本/开机自启勾选等动态信息实时。
  - 增强：插件子菜单新增「停用该插件 / 启用该插件」快速开关，改写 `main.sh` 头部 `enabled` 字段（`PluginMetadataStore.setEnabled`：块内有则改值、无则在闭合前插入、无块则在 shebang 后插最小块；写入后失效该文件缓存）。
  - 构建校验：Debug `BUILD SUCCEEDED`。
- 2026-07-19，slice 3（新建插件）已实现：
  - 新增内置模板 `Resources/TemplatePlugin/main.sh`（元信息头骨架 + 示例菜单），`project.yml` 以文件夹引用（`type: folder`）打入 App 资源。
  - 菜单栏新增「新建插件」：将内置 `TemplatePlugin` 拷到插件目录（同名则追加 `yyyyMMddHHmmss` 时间戳后缀），发通知并在 Finder 打开新文件夹。
  - 构建校验：Debug `BUILD SUCCEEDED`，产物内 `Contents/Resources/TemplatePlugin/main.sh` 存在。
- 2026-07-19，slice 4（说明与元信息分离）已实现：
  - 约定：插件目录可含 `README.md` 作为该插件使用说明（人读），元信息块仍留 `main.sh` 头部（机读）；通用协议说明属项目级文档，不在每个插件重复。`DESIGN.md` 3.2 已补该约定。
  - 内置模板拆分：`Resources/TemplatePlugin/main.sh` 瘦身为「元信息 + 一两行提示 + 示例」，新增 `Resources/TemplatePlugin/README.md` 骨架；两者随文件夹引用一并打入 App 资源。
  - 菜单联动：插件子菜单在其目录存在 `README.md` 时新增「查看说明」打开该文件。
  - 构建校验：Debug `BUILD SUCCEEDED`，产物 `TemplatePlugin/` 含 `main.sh` 与 `README.md`。
- 2026-07-19，slice 5（dmg 安装体验）已实现：dmg 卷图标复用 App 的 `AppIcon.icns`（与 App 图标一致）；安装窗口背景改为 HiDPI TIFF（以 `Resources/finderwand-dmg-bg@2x.png` 为权威源，下采样得 @1x，`tiffutil -cathidpicheck` 合成），修复 Retina 上背景被按 1x 缩小、只占窗口一角的问题；打包流程改为「UDRW 挂载 → SetFile 卷图标 + Finder 窗口布局 → 转 UDZO」。经多轮 beta 验证通过。
- 2026-07-19，已发布 v1.0.0：dev 已合入 master 并推送，打 tag `v1.0.0` 由 CI 构建并发布正式版 Release（`FinderWand-v1.0.0.dmg` + `.sha256`）。M6 的 slice 1-5 完成。
- 2026-07-19，已消费 `iconUrl`：新增 `Sources/PluginIconLoader.swift`，「已安装插件」菜单项显示插件图标（文件夹内相对图同步加载；网络图磁盘缓存，未命中则后台下载、下次打开显示，避免卡住菜单构建）。含相对路径防穿越校验。图标缩放到 16pt 并加圆角（半径取边长 22.37%，参考 Apple macOS 图标规范；用 `drawingHandler` 版本随分辨率重绘，Retina 清晰）。Debug `BUILD SUCCEEDED`。
- 2026-07-19，插件分享/导出已实现：插件子菜单新增「导出为 zip…」，`NSSavePanel` 选位置后 `PluginInstaller.exportZip`（`ditto -c -k --keepParent`）打包该插件文件夹为 `<id>.zip`，完成后通知并在 Finder 中选中。Debug `BUILD SUCCEEDED`。
- 2026-07-19，插件卸载已实现：插件子菜单新增「卸载插件…」，确认弹窗后 `FileManager.trashItem` 将插件文件夹移到废纸篓（可恢复），完成后通知并刷新菜单。Debug `BUILD SUCCEEDED`。
- 2026-07-19，插件详情窗口 + `previewUrl` 消费已实现：新增 `Sources/PluginDetailWindow.swift`，插件子菜单新增「查看详情」，弹出窗口展示图标、标题、版本、作者、标签、简介与 `previewUrl` 预览图，并提供作者主页/查看说明/在 Finder 中显示入口；图标与预览图异步加载（网络图等待下载）。`PluginIconLoader` 拆分为同步 `menuIcon` 与异步 `resolveImage`，圆角 `rounded(_:side:)` 通用化。Debug `BUILD SUCCEEDED`。
- M6/M7 规划内的能力（含 `iconUrl` / `previewUrl` 消费、分享导出、卸载）均已实现，暂无待办。
- 2026-07-19，「新建插件」改为市场优先：优先走 `fetchFromMarket("TemplatePlugin")` 拉取最新模板，失败回退到内置 `Resources/TemplatePlugin`；两种来源统一放入插件目录（同名加时间戳后缀）。Debug `BUILD SUCCEEDED`。
- 2026-07-19，准备发布 v1.1.0：1.0.0 之后的能力（三源安装、图标/详情/预览、导出、卸载、新建市场优先、通知错峰、可粘贴输入框）已归档为 `CHANGELOG.md` 的 v1.1.0；待合入 master 并打 tag 出正式包。
- 状态校准（2026-12-16）：本节标题中的「分享/安装留待后续版本」与任务拆解里的「（后续）」是 2026-07-19 定稿时的记录，二者已由 M7（三源安装）与 v1.1.0 正式版落地；后续记录中的「待合入 master」也已于 v1.1.0 发版时完成。M6 无遗留待办。

## 2.8、M7：插件市场按 ID 安装（状态：已完成，联调通过并随 v1.1.0 发布）

目标：从插件市场公开仓库 `https://github.com/AndyM129/FinderWand-Plugins`（默认分支 `master`）按 id 安装插件到本地。详细设计见 `DESIGN.md` 第 4 节。

设计结论（2026-07-19，讨论已闭合）：

- 入口：菜单栏「已安装插件」下方新增「安装指定插件」，弹 `NSAlert` + 输入框（标题 / 副标题 / 输入框 / 取消 / 安装）。
- 拉取：下载 codeload tarball，用 `tar --strip-components=2` 只解出根目录下的 `<id>` 文件夹（无需鉴权，依赖仓库公开）；`id` 先做安全校验，tar 以参数数组调用避免注入。
- 校验：`id` 为文件系统安全 slug；拉取内容须含 `main.sh`；按 `minAppVersion` 语义化比较，过低则拒绝安装（校验在写盘前）。
- 冲突（目标已存在）：取消 / 备份后安装（`ditto` 压缩为 `<id>-bak<时间戳>.zip` 放插件目录根，再整体替换）/ 覆盖安装（overlay，同名覆盖、保留其它文件）。
- 反馈：后台执行，系统通知反馈成功/失败/未找到/版本过低，成功后刷新「已安装插件」。

任务拆解：

- 新增 `Sources/PluginInstaller.swift`：tarball 下载、`tar` 解压取子目录、id 与合法性校验、`minAppVersion` 校验、备份（ditto）、整体替换 / overlay 写入。
- `MenuBarController`：新增「安装指定插件」菜单项、输入对话框、冲突三选一对话框、结果通知与刷新。
- 语义化版本比较：复用/抽取版本比较工具（`UpdateChecker` 已有类似逻辑）。

进展记录：

- 2026-07-19，已实现（待运行验证）：
  - 新增 `Sources/PluginInstaller.swift`：`fetchAndValidate(id:)` 下载 codeload tarball 并用 `tar --strip-components=2` 只解出根目录下 `<id>` 到临时目录，做 id 安全校验、`main.sh` 合法性校验、`minAppVersion` 语义化比较；`installFresh` / `backupThenReplace`（`ditto -c -k --keepParent` 备份为 `<id>-bak<时间戳>.zip` 后整体替换）/ `overlayInstall`（`ditto` 合并覆盖）。tar/ditto 以参数数组调用避免注入。
  - `MenuBarController` 新增「安装指定插件」菜单项（位于「已安装插件」下方）：`NSAlert` + 输入框收集 id；后台拉取校验，回主线程按结果通知；已存在时弹「备份后安装 / 覆盖安装 / 取消」三选一；写盘在后台执行，成功后系统通知并刷新菜单。
  - 构建校验：Debug `BUILD SUCCEEDED`。
  - 前提：市场仓库 `AndyM129/FinderWand-Plugins` 需为 Public；待建好该仓库并放入示例插件后运行验证。
- 2026-07-19，联调修复：
  - 输入框无法粘贴：菜单栏 App 无主菜单，`NSAlert` 里普通 `NSTextField` 收不到 Cmd+V；新增 `EditableTextField`（`performKeyEquivalent` 手动派发剪切/复制/粘贴/全选）。
  - 下载报「The file "master" couldn't be opened」：根因是市场仓库当前仍为 private（匿名访问返回 404，经 `gh api` 确认 `private: true`），并非代码缺陷。下载改用 `URLSession` 并检查 HTTP 状态码，404 时给出明确提示「请确认市场仓库已设为公开、分支为 master」。仓库设为 Public 后即可正常拉取。
  - 构建校验：Debug `BUILD SUCCEEDED`。
- 2026-07-19，扩展为「安装插件」子菜单（三种来源）：
  - 菜单由单项「安装市场插件」改为「安装插件」子菜单，含「从插件市场安装」「从指定插件仓库安装」「从指定目录导入并安装」。
  - `PluginInstaller` 重构为统一 `FetchResult`（`success(stagedURL,id,alreadyInstalled)` / `failure(message)`），新增 `fetchFromRepo(input:)`（解析 owner/repo、取 default_branch、`tar --strip-components=1` 解整仓，落地名为仓库名）与 `importFromDirectory(_:)`（`ditto` 拷贝本地目录，落地名为目录名）；三者复用同一校验与冲突写入逻辑。
  - `MenuBarController`：三个入口 + 本地目录用 `NSOpenPanel`；结果处理与「备份后安装/覆盖安装/取消」冲突逻辑三源统一。
  - App 默认版本号提升为 1.0.0（`Base.xcconfig` 与 `project.yml`），便于本地安装要求 1.0.0+ 的插件。
  - 构建校验：Debug `BUILD SUCCEEDED`；插件市场按 id 安装已联调通过。
- 状态校准（2026-12-16）：本节「待运行验证」「前提：市场仓库需为 Public」均为 2026-07-19 实现当时的记录。市场仓库 `AndyM129/FinderWand-Plugins` 现已公开、默认分支 `master`，按 id 安装与三源安装已联调通过并随 v1.1.0 发布。M7 无遗留待办。

## 2.9、M8：Finder 工具栏按钮与终端分屏（状态：已完成，随 v1.6.0 发布）

目标：插件可声明用于 Finder 工具栏，一个插件一个按钮，点击执行插件；宿主提供「打开终端 + cd + 与 Finder 窗口等分屏幕」的通用能力。详细设计见 `DESIGN.md` 第 5 节。

设计结论（2026-11-27，与用户确认）：

- Finder Sync 原生工具栏项只有一个、点击只能弹菜单，不采用；改为每个插件生成一个启动器 App，用户按住 ⌘ 拖入工具栏。接受首次点击的「控制访达」自动化授权。不自动改 Finder 偏好加入工具栏。
- 元信息 `entries: [contextMenu, toolbar]`（缺省 contextMenu）声明使用方式；`toolbarIcon` 单独配置按钮图标，按模板图片渲染适配明暗模式。
- 只有一个一级菜单项时直接执行，否则弹出多级菜单。
- `split=true|vertical|horizontal` 作为宿主通用能力，默认竖直方向（上下分屏）；系统终端与 iTerm 都支持。OpenIn 插件本次不改。

进展记录：

- 2026-11-27，已实现：
  - 新增 target `FinderWandToolbarLauncher`（启动器模板，`LSBackgroundOnly`）、`ToolbarButtonManager`（生成、同步、按明暗模式重绘图标、ad-hoc 签名）、`ToolbarActionHandler`（读 Finder 上下文、运行插件、直接执行或弹菜单）、`ToolbarResolution`、`TerminalSplit`。
  - `PluginMetadata` 增加 `entries`、`toolbarIcon`；`PluginOutputParser` 增加 `split=`，`terminal=` 可不带 `bash=`；脚本环境增加 `FW_ENTRY`；右键菜单只加载声明了 `contextMenu` 的插件。
  - 终端命令行改由 osascript 参数传入；`Base.xcconfig` 增加 `NSAppleEventsUsageDescription`。
  - 菜单栏新增「Finder 工具栏」子菜单。
  - 单元测试 33 个全部通过（新增 entries 解析、split 解析、仅 terminal 打开终端、直接执行 / 弹菜单判定）。
- 2026-11-27，开发版自测（临时插件 `TerminalHere`、`ToolbarDemo`）：
  - 生成两个按钮，Info.plist、BundleID、签名、深色图标正确。
  - 单项插件点击直接执行：系统终端新窗口 cd 到 Finder 当前目录，Finder 在上、终端在下等分屏幕。
  - 多项插件弹出菜单（含二级、三级子菜单），选择「左右分屏（iTerm）」：Finder 在左、iTerm 在右，iTerm 位于 Finder 当前目录。
  - 选择「在终端运行 pwd」：终端里环境变量含 `FW_ENTRY=toolbar`，输出为 Finder 当前目录。
  - 右键菜单（模拟扩展请求）中 `contextMenu` 插件照常出现、只声明 `toolbar` 的 `TerminalHere` 不出现。
  - 踩坑：①启动器没有 `Contents/Resources` 目录，写图标失败，已在生成时创建；②启动器发通知后立即退出偶发丢通知，改为发完等 0.3s；③菜单栏 App 直接 `popUp(in: nil)` 的菜单会被立即关闭，改为等启动器退出、激活宿主后以鼠标处的透明面板为宿主弹出，启动器设为 `LSBackgroundOnly`。
- 2026-12-16，用户验收整体通过，反馈工具栏图标带灰色底板。根因确认：macOS 26 Tahoe 对不符合圆角方形规范的 App 图标自动补灰色底板（`NSWorkspace.icon(forFile:)` 取回的图标与截图一致，而按钮 icns 本身 90% 以上像素全透明，并非我们画的底色）；Finder 自定义图标不受该处理（已用副本实验验证）。
  - 修复：`ToolbarButtonManager` 在 codesign 之后用 `NSWorkspace.setIcon` 把同一着色图形设为 Finder 自定义图标；抽出 `iconColor` / `tintedImage` 复用着色逻辑；签名串新增 `iconStyle` 标识，触发已生成按钮原地重新生成（路径不变，已拖入工具栏的按钮继续有效）。
  - 验证：Debug `BUILD SUCCEEDED`；重启宿主后两个按钮均带 `Icon\r` / `com.apple.ResourceFork`，签名串含 `custom-icon-1`，`codesign --verify` 通过；`NSWorkspace.icon(forFile:)` 导出结果为纯图形、无底板；已 `killall Finder` 刷新图标缓存。
  - 踩坑：自定义图标写 resource fork，先 setIcon 再 codesign 会报「resource fork ... not allowed」导致签名失败，`--strict` 验证同样报残留，因此设置必须在签名之后；代价是按钮不做 strict 签名验证、自定义图标不跟随 Tahoe 的 Clear/Tinted/Dark 图标模式（深浅色仍由宿主重绘）。结论已写入 `DESIGN.md` 5.2。
- 2026-12-16，用户验收后反馈「图标比系统自带功能图标大了一点」。按验收截图逐图标测量：我们的图形 36px 高，系统图标多为 30-32px 高。`renderTemplate` 的图形占比由 0.8 调为 0.68，`iconStyle` 升为 `custom-icon-2` 触发按钮原地重新生成；预计约 30.6px，线条也随缩放变细。Debug `BUILD SUCCEEDED`，重启宿主后两个按钮签名串已更新，导出图标测得图形占比 57.4%（系统在自定义图标上另加边距，与调整系数成线性关系），已 `killall Finder` 刷新缓存，待用户复看观感。
- 2026-12-16，用户复看确认大小一致，但反馈「同样是线条图标，我们的比系统功能图标更细」。定量核对：把各字重的 SF Symbol 按同一管线渲染后归一化到 30px 高测线宽，`regular` 2.49px、`medium` 2.80px、`semibold` 3.12px、`bold` 3.55px；验收截图里系统图标线宽中位数约 3px（2-4px），当前 `regular` 实际导出为 2.50px，确认偏细约 20%。修复：`symbolImage` 的 `weight` 由 `.regular` 改 `.semibold`，`iconStyle` 升为 `custom-icon-3` 触发原地重新生成。Debug `BUILD SUCCEEDED`，重启宿主后两个按钮签名串已更新、`codesign --verify` 通过；实际按钮图标导出线宽 3.17px @30px 高、外接高度仅 +1%，大小一致性保持；已 `killall Finder` 刷新缓存。
- 2026-12-16，用户复看确认「基本可以了，但可以再细一点点」。按新截图逐图标测量，我们的锤子与系统图标线宽都约 3px（系统 2-4px），像素层面已对齐，属主观观感微调。先探测 `NSFont.Weight` 中间值（0.28/0.30/0.33/0.35/0.37）：glyphSize 与线宽呈阶梯、被吸附到 medium(2.80px) / semibold(3.12px) / bold(3.55px)，确认 SF Symbol 字重离散、无法连续插值；因此最小可调粒度就是降一档。`symbolImage` 的 `weight` 由 `.semibold` 改 `.medium`，`iconStyle` 升为 `custom-icon-4`。Debug `BUILD SUCCEEDED`，重启宿主后两个按钮签名串更新、`codesign --verify` 通过；实际按钮图标导出线宽 2.85px @30px 高、外接 588x557（与上一轮 590x559 基本一致，大小不变）；已 `killall Finder` 刷新缓存；用户确认「现在好多了」，四轮视觉修复随本次提交纳入 M8。

## 2.10、终端零回显与偏好存储改造（2026-12-16）

- 用户反馈：点工具栏「终端分屏」会闪过 `cd ...` 再被 clear 清掉；执行带命令项时终端回显完整的 `cd`、`FW_*` 前缀、真实命令与参数（zsh 续行显示 `cmdand>`）；另希望默认改用 iTerm。
- 调研结论：根因是 `PluginService.terminalCommandLine()` 把清屏 + cd + `FW_*` + 命令拼成续行字符串，交给「模拟键入」的 `do script`（系统终端）/ `write text`（iTerm），tty/zsh 行编辑器必然回显。iTerm2 3.7.10 的 `create window/tab with default profile command` 把命令作为会话启动命令直接执行；系统终端 sdef 的 `open` 接受 file 参数，配合可执行 `.command` 文件可在新窗口执行脚本内容，两者都能绕开键入。用户已在菜单栏把 dev 版「终端应用」切到 iTerm。
- 用户拍板：偏好文件用 `settings.json` / `settings-dev.json`、只放用户可见偏好、纳入 git 由用户自行维护（App 不初始化仓库）；插件目录可在 settings 中配置，默认 `~/.config/FinderWandPlugins`，`~/.config/FinderWand` 归 App；`run.log` 固定写 App 配置目录；终端缺省仍走全局设置（默认系统终端，不写死 iTerm）；两个终端一起做 + 驱动框架；日志内容不脱敏；本机只有用户一人使用，不需要旧路径兼容回退，用户已手动重命名目录。
- 实现：新增 `AppSettings`（串行队列 + 原子写、容错回退、旧 `FWTerminalApp` 一次迁移）、`TerminalLaunchScript`（临时目录 UUID `.command`、0700、自删 + `exec $SHELL -l`、超时残留清理）；把 `TerminalApp` 枚举重写为 `TerminalDriver` 协议 + `TerminalDriverRegistry` + 两个驱动；`TerminalChoice` 改为 `.specific(String)`，`terminal=<id>` 自动适配新增终端；`TerminalSplit` 只保留公共几何脚本；插件目录来源收敛到 `AppInfo.pluginDirectory`，`FWIPC` 回归纯 IPC 常量。
- 实证（走真实按钮 → 宿主 → osascript 链路）：iTerm 分屏 `exit=0`、脚本自删、截屏确认只有干净提示符；带 `bash=/bin/ls param0=-la` 的场景 `exit=0`、屏幕只有 `ls` 输出，无 `cd`/`FW_*`/命令文本；系统终端分支初次报 `不能获得 POSIX file ... (-1728)`，改为在 tell 之外先 `(POSIX file scriptPath) as alias` 后 `exit=0`，窗口只有一行 Terminal.app 自回显的脚本路径。
- 已知差异：Terminal.app 打开 `.command` 时会自行显示 `…fw-xxx.command ; exit;`（不含 `cd`、`FW_*`、命令与参数），iTerm 完全无回显；未用 clear 消除，避免重新引入闪烁。
- 副作用与恢复：验证时临时把 `pluginsDirectory` 指向测试目录，宿主启动同步按「插件已不存在」把两个按钮移入废纸篓；已用同名占位按钮触发 `sync` 原地重建，签名串、自定义图标与 `codesign --verify` 均与之前一致，并 `killall Finder` 刷新。
- 验证：`BUILD SUCCEEDED`；`xcodebuild test` 42 个测试全通过（新增 9 个脚本生成、驱动片段、终端 id 与路径解析断言）。改动按三个提交保存；push / 合入 master / 发版已获用户授权，见 2.11。

## 2.11、v1.6.0 发版（2026-12-16）

- 用户授权 push、合入 master 并发布正式版。发版前核对：`git fetch` 后远端 `master` 仍为 v1.5.2，`gh release list` 最新为 v1.5.2，无并发发版；`feature/finder-toolbar` 基于 `origin/master` 领先 6 个提交、工作区干净。
- 发版前本地跑 Release 配置编译；`./scripts/release-notes.sh 1.6.0` 输出非空且含完整新增/变更条目（额外补一条插件目录迁移的升级提示）。
- `CHANGELOG.md` 按既有惯例归档：未发布内容移入 `## 2.1、v1.6.0（2026-12-16，当前）`，历史版本与小节编号整体顺延一位，未发布节保留 `- 暂无。` 占位。
- 提交 `chore: 发布 v1.6.0` 后推送分支、快进合入 master、推送轻量 tag `v1.6.0`，由 `.github/workflows/build-release.yml` 构建 `.dmg` 与 `.sha256` 并创建 Release；正文由 `scripts/release-notes.sh` 取自 CHANGELOG 对应一节。
- 发版后修正（2026-12-16）：`scripts/release-notes.sh` 旧版只认 `## ` 标题、只去正文开头空行，导致 v1.6.0 Release 正文末尾多两个空行，且最后一版后若有 `# ` 一级标题会被带进正文。改为 `# ` / `## ` 都截断、END 里去首尾空行；本地用构造 CHANGELOG 验证一级标题边界、用线上 v1.6.0 正文（去掉 Full Changelog 行）比对一致。修正影响下一次发版，不改动已发布的 v1.6.0 Release。

## 2.12、B 类工程/文档收尾（2026-12-16）

- `1b3ddb9`（release-notes.sh 修复）已推送并快进合入 master；推送时检测到并发会话已完成该动作，本会话只核对本地 master、feature 分支与远端一致，未重复提交 / 合入。
- 市场仓库 `AndyM129/FinderWand-Plugins`：`f09595e` 新增 `TerminalHere` 工具栏按钮示例插件（`main.sh` + `README.md`，`minAppVersion: 1.6.0`），README「现有插件」补列 `CurrentPath` 与 `TerminalHere`。
- 文档状态校准：M6 标题与任务拆解、M7 标题、DESIGN 3.13「分享/安装待后续设计」均已改为闭合状态并附校准说明；M3 遗留「方向 2」落地为 `README.md` 3.2 第 4 条（正式使用只应启用对应的一套扩展）。
- 新增 `.github/workflows/build-check.yml`：push 到主要分支时只编译 Release（不签名、不打包），`paths-ignore` 排除纯文档改动、`concurrency` 取消同分支旧运行；团队包建议项落地。

## 2.13、v2.0.0 上下文契约重构立项（2026-12-16）

- 用户确认立项，按 fsd2 新建分支根 `.worktrees/feature/v2.0.0-contract/`：分支 `feature/v2.0.0-contract`，upstream `origin/master`，基线 `e730dcb`。`feature/finder-toolbar` 上 3 个待办 / 日志策略文档提交以 ff 方式合入该分支，随 v2.0.0 一起提交，未 push master。
- 设计定稿：`DESIGN.md` 新增第 6 节「上下文契约 v2 与结构化日志」（6.1 前提、6.2 上下文模型与字段分层、6.3 脚本可见形式、6.4 动作期新鲜度、6.5 分栏三 case 判据、6.6 JSONL 日志、6.7 兼容迁移、6.8 改动清单），原「文档维护约定」顺延为第 7 节；2.3 / 2.5 的 v1 现状条目加了取代标注。
- 日志策略按用户决策修订：每行一个 JSON 对象；只限单文件 1 MiB、无单日上限、零填充序号 `.001.jsonl`、7 天保留、单条 16 KiB 截断、超限告警不丢日志。此前「单日 5 MiB / 超限停止记录」建议值作废。
- 本轮只做设计定稿，未改代码、未 push、未发版。

## 2.14、v2.0.0 实现任务拆解（2026-12-16）

- 目的：把 `DESIGN.md` 第 6 节定稿拆成可逐项推进、可跨对话交接的任务，避免换对话后迷失。**每完成一项即更新本表状态列**，并同步 AI 笔记库 Topic「v2.0.0-升级重构&开发」handoff 第 10 节 checkbox。
- 分支根 `.worktrees/feature/v2.0.0-contract/`；基线 `origin/master`；Topic `2026-12-16_17-07-14_v2.0.0-升级重构&开发`（分支根 `.agents-vault.yml` 已绑定）。
- 顺序原则：T1→T2→T3 建立上下文链路；T4 日志骨架相对独立但与 T1/T2 共用入口；T5、T6 依赖 T2 环境变量定案；T7 收尾验证；T8 需用户确认后才执行。

| 编号 | 任务 | 主要改动 | 依赖 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- |
| T1 | `FWContext` 结构化上下文模型 + IPC 字段 | 新增 `Sources/FWContext.swift`；`Shared/FWIPC.swift` 增补字段常量；扩展 `menu(for:)` 采集 `menuKind`/`target`/`selected` 写入请求 JSON；主 App 解析请求 | — | 单测覆盖 JSON 编解码、无损多路径、`cwd` 兜底；Debug 编译通过 | **已完成** |
| T2 | 上下文文件生成/传递与脚本环境注入 | `FW_CONTEXT_FILE` 临时文件（0700、`requestId`、生命周期删除）；取消位置参数与有损 `FW_SELECTED_PATHS`；`FW_*` 便利视图；`TerminalLaunchScript` 同步；`FW_PLUGIN_DIR` 改取构建期插件目录 | T1 | 插件能读到结构化上下文；终端动作环境一致；`bash=/bin/ls` 不再漂移 | **已完成** |
| T3 | 动作期上下文重采样 | 扩展 action 请求回传当前采集值；`StoredAction` 去掉构建期快照；主 App 构造 `phase=action` 新上下文并记 `contextAgeMs`；`contextFallback=snapshot` 兜底 | T1、T2 | 菜单展开期间改选文件后点菜单项，动作按新上下文执行 | **已完成** |
| T4 | 结构化 JSONL 日志 | `PluginService.appendRunLog` 重写：每行一个 JSON 对象、`logs/run-YYYY-MM-DD.001.jsonl`、1 MiB 切段、单条 16 KiB 截断、7 天保留、超限告警、`logQueue` 串行；`AppInfo.logFileURL`、失败通知入口、`uninstall.sh` 同步 | T1（需 `context` 字段） | 单测覆盖切段命名/截断/保留期；`jq` 可逐行解析；点击提示打开当日首段 | **已完成** |
| T5 | `schema: 2` 与旧插件明确拒绝 | `PluginMetadata` 升 schema 并校验；宿主对 schema ≠ 2 给可操作提示，不静默失效；`minAppVersion: 2.0.0` 配合安装校验 | T2 | 单测覆盖拒绝分支与提示文案 | **已完成** |
| T6 | 插件生态迁移 | 内置 `Resources/TemplatePlugin`、市场仓库 `AndyM129/FinderWand-Plugins` 全部插件、本机插件目录内插件统一改为读 `FW_CONTEXT_FILE` / `FW_*` | T2、T5 | `bash -n` 全通过；本机插件在 v2 宿主下菜单正常 | **已完成** |
| T7 | 测试、文档、编译与三 case 实证 | 断言测试补齐；`README` 4.3、5.2、5.4、5.5、6.3、`DESIGN` 2.3、2.5、2.6、3.3、6.1、6.5、6.8、`CHANGELOG` 同步；`build.sh Debug/Release` 与 `xcodebuild test`；真机 26 次 build 请求（含 4 次 Peekaboo 后台自动化右键）+ 5 次动作实证并回写 `DESIGN` 6.2 / 6.3 / 6.5 / 6.6 | T1~T6 | 全测试通过、两配置编译通过、实证结论入文档 | **已完成**（编译/测试/文档/三 case 结论、两项严格版 case 定案、右键动作期重采样、工具栏链路均已验收） |
| T8 | RC 验收并发版 v2.0.0 | 先手动触发预发布做升级与 Finder 体验验收；通过后 `CHANGELOG` 归档 + push / ff 合入 master / 打正式 tag | T7 + 用户确认 + 用户插件迁移与体验确认 | RC 清单通过；正式 CI `success`、Release Latest、dmg 与 sha256 齐全 | 待开始（发布 RC 与正式版均须用户确认） |

- **T1 成果（2026-12-16）**：新增 `Sources/FWContext.swift`（`Codable` 模型 + 从 IPC 请求构造 + O(1) 派生 + `cwd` 三级兜底）与 `Tests/FWContextTests.swift`（7 个断言：字段解析、`NSNull` target、无损多路径 round-trip、`cwd` 优先级与真实目录/文件判定、缺 id 拒绝、旧形状请求默认值）；`Shared/FWIPC.swift` 新增 `RequestKey` / `MenuKind` / `Phase` / `Entry` 常量；扩展 `menu(for:)` 原样传 `menuKind` / `target`（nil 写 `NSNull`）/ `phase` / `entry` / `appearance`；主 App `processBuildRequests` 构造 `FWContext` 并改用 `context.cwd`（不再是可能为空串的 `currentDir`），`project.yml` 测试 target 引入新模型。验收：`build.sh Debug` **BUILD SUCCEEDED**、`xcodebuild test` **49 个测试全通过**（原 42 + 新 7）。
- **T1 遗留（交给 T2）**：`currentDir` 请求字段、位置参数 `[currentDir] + selected`、有损 `FW_SELECTED_PATHS` 仍存在，属 v1 过渡；T2 起移除并改用 `FW_CONTEXT_FILE` 注入。**T2 已全部清掉。**
- **T2 成果（2026-12-16）**：新增 `Sources/FWContextFile.swift`（`FWContextFile` + `FWScriptEnvironment` + 19 个 `FW_*` 键常量）与 `Tests/FWContextFileTests.swift`（6 个断言）；上下文落在 `~/.config/FinderWand/contexts/`（目录 0700、文件 0600，文件名 `ctx-<requestId>-<UUID>.json`），自动补齐 `app` 元信息，构建期与后台动作由宿主 `defer` 删除、终端动作由一次性脚本结束时删除，`cleanupStale()` 兜底 10 分钟残留。`PluginService` 改为 `buildNodes(context:)` / `serialize(nodes,context:)` / `run(...,context:)`，`StoredAction` 改存 `FWContext` + 构建期 `PluginInfo`；`MenuNode` 增 `pluginInfo` 供动作期注入 `FW_PLUGIN_*`。扩展移除 `currentDir` 字段与 `currentDirectoryPath()`；`FWIPC` 移除过渡字段并增 `MenuKind.toolbar`；`ToolbarActionHandler` 构造 `menuKind=toolbar` + `windowDir` 的独立上下文。`TerminalLaunchScript` 改为 export 同一份便利视图、脚本结束删上下文文件并 unset 全部键；`FW_PLUGIN_DIR` 不再由 `bash=` 命令路径推导。验收：`build.sh Debug` **BUILD SUCCEEDED**、`xcodebuild test` **55 个测试全通过**；`DESIGN.md` 6.2 / 6.3 补齐文件权限、工具栏语义、落地方式与 `FW_FIRST_PATH` 澄清，文档键集合与代码 19 键一致。
- **T2 遗留（交给 T3）**：动作期上下文仍由构建期 `StoredAction` 快照覆盖 `phase=action` 得到，尚未由扩展在 action 中重采样；`contextAgeMs` / `contextFallback` 未记录。**T3 已清掉。**
- **T3 成果（2026-12-16）**：新增 `Sources/FWActionContext.swift`（`Origin` / `Fallback` / `resolve` / `toolbar`）与 `Tests/FWActionContextTests.swift`（8 个断言），`project.yml` 测试 target 引入新文件；扩展抽出 `sampledRequestFields()` 供 `menu(for:)` 与 `runAction(_:)` 共用，action 请求带新 `id` / `phase=action` / 重采样值 / `resampled` 标记；`Shared/FWIPC.swift` 增 `RequestKey.resampled`；`FWContext` 增 JSON-only 的 `contextAgeMs` / `contextFallback`（不新增 `FW_*` 便利视图，19 键不变）。主 App `StoredAction` 改为只存动作规格 + `buildRequestId`，新增 `ActionInvocation`、`buildOrigins`（按 `buildRequestId` 有界保存 64 / 留 32）与 `appendActionLog`；`processActionRequests` 用 `FWActionContext.resolve` 构造 `phase=action` 上下文并记 `contextAgeMs`，`contextFallback=snapshot` 时才退回构建期快照，两者皆无则拒绝并记日志；`ToolbarActionHandler` 改用 `ToolbarOrigin` + `FWActionContext.toolbar`，点击时 AppleScript 采样值直接标 `phase=action`。`DESIGN.md` 6.3 / 6.4 补齐落地方式。验收：`build.sh Debug` **BUILD SUCCEEDED**、`xcodebuild test` **63 个测试全通过**（原 55 + 新 8）。
- **T3 遗留（交给 T4 / T7）**：`contextAgeMs` / `contextFallback` 目前写在 run.log 的 summary 文本里，T4 升为 JSONL 结构化字段；「菜单展开期间改选文件后点菜单项」的真机验收与 6.5 三 case 实证需 T6 生态迁移完成后在开发版宿主上做，本机 13 个插件仍是 v1 契约。**T4 已升为结构化字段；真机验收仍待 T6。**
- **T4 成果（2026-12-16）**：新增 `Sources/FWRunLog.swift`（`FWRunLogRecord` / `FWRunLog` / `FWRunLogEvent` / `FWRunLogLevel`）与 `Tests/FWRunLogTests.swift`（8 断言）；每行一个 JSON 对象、`logs/run-YYYY-MM-DD.001.jsonl`、写入前判断「当前段 + 本条 > 1 MiB」即切段、单条 `output` 16 KiB 截断（头尾各约 6 KiB + 省略标记，置 `truncated=true`）、按本地日历日保留 7 天（启动与写入时清理，整日删除）、单日段数超 100 时写一条 `event=logCap` 并发一次通知且**不丢日志**；全部判定在 `logQueue` 串行完成。`AppInfo.logFileURL` 改为当日首段，`failureNode` / 失败通知沿用该入口；`appendBuildLog` / `appendActionLog` 按阶段写结构化 `context`、新鲜度与动作字段；`scripts/uninstall.sh --purge-config` 注释明确清整个 `logs/`。验收：`build.sh Debug` **BUILD SUCCEEDED**、`xcodebuild test` **71 个测试全通过**（原 63 + 新 8，含逐行 JSON 解析、切段命名/切段不丢日志/截断仍是一行/保留期/告警一次）。`DESIGN.md` 6.6 补 T4 落地方式与 `contextFallback` 字段。
- **T4 遗留（交给 T7）**：`README` 4.3 / 5.4、`DESIGN` 2.3 / 2.5、`CHANGELOG`、`Resources/TemplatePlugin/README.md` 里的 `run.log` 与 1MB 轮转描述仍是 v1 现状，T7 统一改为 JSONL 目录与分段规则。
- **T5 成果（2026-12-16）**：`PluginMetadata` 增 `currentSchema = 2` / `isSchemaSupported` / `schemaRejection(pluginID:)`；四处明确拒绝面：`buildNodes` 注入「⚠️ <id>（需升级到 v2 契约）」提示项并写 `event=failure`、`ToolbarActionHandler` 点击发可操作通知、`PluginInstaller.validateStaged` 安装时拒绝、菜单栏「已安装插件」详情与「Finder 工具栏」列表展示升级提示且不为旧契约插件生成按钮（已有按钮仍可移除）。`Configs/Base.xcconfig` 的 `MARKETING_VERSION` 提前同步 2.0.0，使开发版宿主与 `minAppVersion: 2.0.0` 自洽。`Tests/PluginMetadataTests.swift` 增 3 断言并强化缺省断言，`DESIGN.md` 6.7 补落地方式。验收：`build.sh Debug` **BUILD SUCCEEDED**、`xcodebuild test` **74 个测试全通过**。
- **T5 遗留（交给 T6）**：本机 13 个插件与内置模板仍是 `schema: 1` 且读位置参数，当前开发版宿主会把它们全部标成「需升级到 v2 契约」，属预期。**T6 已迁移。**
- **T6 成果（2026-12-16）**：内置 `Resources/TemplatePlugin/main.sh` / `README.md` 重写为 v2 模板（`schema: 2`、`minAppVersion: 2.0.0`、`FW_CONTEXT_FILE` 说明、`fw_selected_paths()` 无损读取示例、JSONL 调试说明）；市场仓库 4 个插件（CurrentPath / ExamplePlugin / TemplatePlugin / TerminalHere）与本机 12 个活跃插件 + 本机 TemplatePlugin 副本统一改 `schema: 2` / `minAppVersion: 2.0.0` / `version: 2.0.0`。统一约定：用 `$PWD` 取代 `FW_CURRENT_DIR`，单路径与计数用 `FW_FIRST_PATH` / `FW_SELECTED_COUNT`，多选由 `fw_selected_paths()` 以 `/usr/bin/jq -j` 输出 NUL 分隔（无 jq 回退 `python3`）从 JSON 的 `selected` 数组无损还原为插件内部 `$@`；`--action` 自调用保留为插件内部约定。市场仓库提交并推送 `8c3d0d0`，本机插件目录改动前备份至 `/tmp/FinderWandPlugins-v1-backup-20261216`。验收：本机 12 个 + 市场 4 个 `main.sh` 的 `bash -n` 全通过；用模拟 v2 上下文（含 `FW_*` 与真实 cwd）逐个跑构建期，全部 `exit=0` 且条件显示符合预期（CurrentPath 19 行、ExamplePlugin 22 行、Photos 12 行、模板 8 行等）；含换行/引号/中文的三路径经 NUL 读取无损还原。`DESIGN.md` 6.7 补 T6 落地方式。
- **T6 遗留（交给 T7）**：真机（开发版宿主 + Finder 右键）三 case 实证与 T3 重采样验收仍需用户在 Finder 中操作并读 JSONL 日志；本轮只做了脚本级冒烟测试。
- **T7 成果（2026-12-16）**：文档全量校准到契约 v2——`README` 4.3 配置表改 `logs/run-YYYY-MM-DD.001.jsonl` 与 `contexts/` 并给 `jq -c` 查询示例、5.2 元信息示例与 `schema` 字段说明改为 `schema: 2` / `minAppVersion: 2.0.0`、5.4 改契约 v2 运行环境（19 个 `FW_*`、无位置参数、无损多选）、5.5 工具栏改 `FW_CONTEXT_FILE` 传递 AppleScript 上下文、6.3 调试日志改 JSONL；`DESIGN` 2.6 目录划分同步为 `logs/` + `contexts/`、3.3 元信息示例升 `schema: 2` 并注明按 6.7 同步、6.1 与 6.8 回写落地状态；6.5 补入三 case 实证的 `jq -c` 构建期/动作期查询命令与判读口径（`contextAgeMs` / `contextFallback` 一并验收 6.4 重采样）；`CHANGELOG` 新增「未发布（Unreleased）」v2.0.0 新增/变更/移除/升级提示。验收：`./scripts/release-notes.sh 1.6.0` 回归正常（输出从 `### 新增` 开始，未回归）；`./scripts/build.sh Debug` 与 `./scripts/build.sh Release` 均 **BUILD SUCCEEDED**；`xcodebuild test` **74 个测试、0 失败**；`git diff --check` 通过。代码侧仅存的 v1 关键词为 `schemaRejection` 提示文案、说明性注释与拒绝分支测试断言，属预期保留。
- **T7 自测补修（2026-12-16 19:07）**：重编译发现 `ValidateEmbeddedBinary` 告警「app extension 的 CFBundleShortVersionString('1.0.0') 必须与父 App('2.0.0') 一致」——T5 把 `Configs/Base.xcconfig` 的 `MARKETING_VERSION` 提到 2.0.0，但 `project.yml` 的 `FinderWandSync` target 仍硬编码 1.0.0。已把扩展 target 版本号对齐 2.0.0 并修正注释（CI 打包时仍由 xcodebuild 以 tag 版本统一覆盖两个 target）；重编译后 Debug / Release 告警数均为 0，两处产物版本同为 2.0.0。
- **T7 自测补修·2（2026-12-16 19:11）**：启动 v2 开发版宿主并模拟扩展写 build 请求 + 投递 Darwin 通知，链路确实跑通（请求被消费、响应写回、`contexts/` 0700 建立且执行后清空），但 **`logs/` 未生成**——`appendBuildLog` 只在插件超时/非 0 退出时调用，与 6.5「每次 build 请求把 `menuKind` / `target` / `selected` 原值长期写入」冲突，真机三 case 右键后 `jq` 查询会是空。已在 `processBuildRequests` 补一条请求级 `event=build` 日志（`level=info`、`summary="build request"`、无 `pluginId`、附 `context`），失败级日志保留（`warn` + `pluginId`）；`DESIGN.md` 6.6 改准确描述、6.5 查询加 `(.pluginId == null)` 过滤。重启新宿主复测：`logs/run-2026-12-16.001.jsonl` 落盘，`jq -c` 逐行解析出 `menuKind=container` / `target` 原值 / `selected=[]` / `cwd` / `cwdSource=targetDir`，实证所需数据形式已具备。
- **T7 真机实证结论（2026-12-16 19:29）**：退出正式版 v1.6.0 后由 dev 宿主（PID 94462）真机产出 `~/.config/FinderWand/logs/run-2026-12-16.001.jsonl`，16 行 / 12 KiB，逐行 JSON 均可解析、无控制字符；14 条请求级 `event=build`（`container` 8 / `items` 6）、2 条 `event=terminal`，`event=action` 为 0 条，`contexts/` 执行后为空。结论：① `target` 14/14 非 null 且均为目录级 URL（`targetIsDirectory=true`），`items` 下是所选项目所在容器目录而非被点项（3 次 `target` 不在 `selected`），**否定 6.5 原「`target` = C」假设**；② `container` 下 `selected` 仅 `[]`（1 次）或 `[当前目录自身]`（7 次，分栏父列高亮的文件夹），不保留既有文件多选；③ `items` 下 `selected` 无损承载 1 / 3 / 4 项；④ 右键链路 `windowDir` 14/14 为 null、`cwdSource` 14/14 为 `targetDir`。工具栏链路 2/2 通过（`menuKind=toolbar`、`phase=action`、`status=0`、`contextAgeMs` 570 / 186、`contextFallback` null、`cwdSource=windowDir`，`selected` 1 / 4 项无损，output「已在iTerm中打开」）。代码是 `targetedURL()` 原值透传，无实现缺陷；已按实证校准 `DESIGN` 6.2 的 `target` / `windowDir` / `cwd` 定义、6.3 JSON 示例、6.5 判定表与实证记录，并把「核心增量」表述改为「语义分层 + 无损数组 + 动作期重采样」。
- **T7 实证补充（2026-12-16 19:50）**：用户把旧插件目录改名为 `~/.config/FinderWandPlugins-v1`、新建只含 `TerminalHere` 的目录，并把该插件 `main.sh` 改为 `entries: [contextMenu, toolbar]` 双入口（按 `FW_ENTRY` 分流：工具栏只输出一个可执行项保证点击即执行，右键菜单额外输出三条 `disabled=true` 上下文信息项）。真机日志累计 27 行 / 20 KiB：22 条请求级 `event=build`（`container` 15 / `items` 7）、5 条 `event=terminal`（`contextMenu` 2 / `toolbar` 3），`event=action` 0 条。**右键动作期重采样已验收**：2 条 `entry=contextMenu` 均 `phase=action`、`contextFallback` null、`contextAgeMs` 7346 / 3588 ms、`status=0`、`output=已在iTerm中打开`，走的是 `FWActionContext.resolve` 重采样成功分支而非快照兜底。工具栏链路 3/3 通过（`age` 570 / 186 / 172、`cwdSource=windowDir`、`target=null`）。校准两处口径：① `event` 按动作类型分流，`terminal=` 写 `event=terminal`、普通动作才写 `event=action`，故查全部动作期记录改用 `select(.phase == "action")`（`DESIGN` 6.5 查询命令与 6.6 已改准，此前给用户的 `.event == "action"` 口径会漏终端类动作）；② `container` 下 `selected` 是「父列高亮的单个文件夹」，后期样本出现 `target=…/FinderWand/contexts` 而 `selected=[…/FinderWand]`，不再是「恰等于 target」。另新增一条否定证据：`items` 下 `target=~/.config/FinderWandPlugins`、`selected=[…/FinderWandPlugins-v1]`。
- **T7 第三轮·后台自动化验证（2026-12-16 20:03~20:07）**：按 fsd2 `teams/independent/stacks/macos/verify.md` 的 Peekaboo CLI（4.9.10，屏幕录制 / 辅助功能 / Event Synthesizing 均 Granted）做「不抢鼠标」的交互自测：`see --window-id --no-elements --json` 取 exact-window snapshot，`click --right --at ... --snapshot ...` 后台投递。**4 次真实 Finder 右键均触发扩展 `menu(for:)`**，新增 4 条请求级 `event=build`（3 `items` + 1 `container`），累计 26 条 build / 5 条 terminal、31 行 23 KiB；全量字段一致性通过（26/26 `phase=build`、`summary=build request`、`cwd` 非空、`windowDir` 为 null，`contexts/` 执行后为空）。边界：后台 `click` 点文件行报 `No pressable accessibility element`，后台 `press` 的 focused-element receipt 不稳，后台 `drag` 框选与 `cmd+a` 都未造出多文件选中；`--foreground --input-strategy synthOnly` 会切前台并用真实鼠标，按该规范须先征得用户同意，本轮未使用。详见 `DESIGN.md` 6.5「第三轮：后台自动化验证与边界」。
- **T7 第四轮·授权前台档后的严格版实证（2026-12-16 20:21~20:34）**：用户删除旧日志并手动右键两次后明确授权由我操作，据此用 Peekaboo `--foreground` 档键盘事件造多选、后台投递右键。**两项严格版均已定案**：① Case 2 严格版——`cmd+a` 造 4 项多选后空白右键，`menuKind=container`、`selected=[target 自身]` 单项，关菜单后 4 项多选仍在，证明 `container` 下既有文件多选确不保留；② Case 3 收敛版——`up` + `shift+up` 造 `[logs, settings-dev.json]` 两项选中后，按元素 ID 后台右键未选中的 `settings.json`，`menuKind=items`、`target=…/FinderWand/logs`（容器目录）、`selected` 收敛为 `[settings.json]` 单项，既有选中被被点项替换。新日志 7 行 / 5085 字节（6 条 `event=build`、1 条 `event=terminal`），逐行 JSON 可解析、`contexts/` 执行后为空；另补到 32.6 秒长间隔的动作期重采样样本（`contextAgeMs=32635`、`contextFallback` 键缺失、`status=0`、`output=已在iTerm中打开`），说明菜单展开超 30 秒仍走重采样成功分支。自动化边界：foreground `synthOnly` 左键点击不生效、显式 `--bridge-socket` 配 `synthOnly` 被策略拒绝，但同档 `press` 键盘事件有效、后台 `click --right --on <elem>` 比坐标版精准；后台改选文件仍报 `No pressable accessibility element`。详见 `DESIGN.md` 6.5「第四轮」。
- **T7 代码审查补修（2026-12-17）**：修复四项 v2.0.0 重构缺口。① `FWContextFile` 用加锁的活跃文件登记排除仍在执行的长任务，残留清理不再按 10 分钟阈值误删，并在复用已有 `contexts/` 时显式修复 0700 权限；② 工具栏 Finder 采样从换行拼接 AppleScript 改为 JXA JSON，保留含换行、引号、中文与首尾空格的路径；③ `FWContext` 落地与 `selected` 同序的 `items[]` 富化（目录、扩展名、大小、UTI、标签），同时兼容读取缺少 `items` 的早期 v2 JSON；④ 清理两处 Swift 编译警告。新增 6 个回归测试，`osacompile` 验证 JXA 语法通过，`xcodebuild test` **80 个测试、0 失败**，Debug / Release 均 **BUILD SUCCEEDED**，`git diff --check` 通过。
- **开发版单实例修复（2026-12-17）**：实证三个 `io.github.andym129.dev.finder-wand` 分别来自 worktree 与两套 `/private/tmp` DerivedData，确认同 Bundle ID 不会自动约束 Xcode 直接启动的不同 App 副本。新增启动前 `SingleInstanceCoordinator`：用真实 PID 与启动时间选出最新实例，向旧 PID 发 `SIGTERM`、超时后 `SIGKILL`，并用 `kill(pid, 0)` 等待内核状态，避免启动前 `NSRunningApplication.current` 返回 PID -1 及 `isTerminated` 无事件循环不刷新的问题。双路径直接执行实测由旧 PID 切到新 PID 后保持 `count=1`，当前唯一实例恢复到 worktree 构建路径；新增 4 个胜者选择测试，完整测试 **84/84**、Debug 构建与 `git diff --check` 通过。
- **NewFile 原生重命名链路修复（2026-12-17）**：日志确认插件子进程 `/usr/bin/osascript` 因无辅助功能权限报 `1002`，故停止在脚本内通过 `System Events` 发送 Return。宿主新增受限参数 `finderRename=true`：命令成功后只接受一个 NUL 结尾的绝对路径，验证文件存在，用 `NSWorkspace` 选中文件，再由 FinderWand 进程向 Finder PID 定向发送 Return；首次缺权限时请求 FinderWand 辅助功能授权并给出通知，不开放任意按键能力。新增 4 个解析与路径契约测试，完整测试 **88/88**、Debug / Release 构建、插件 `bash -n`、空白文件与模板文件隔离创建及内容一致性均通过。用户首次复验时日志仍为 `action=bash=/bin/bash`，且自动选中也回归丢失；进程时间线确认当时宿主 PID 43008 于 15:28 启动，早于 15:59 生成的新二进制，实际仍在执行内存中的旧代码。16:04 已正常退出旧实例并从 worktree 产物重启为 PID 48829；重启后日志进入 `action=finderRename`，首次因 FinderWand-Dev 未获辅助功能权限返回 `status=-1`。用户按通知完成授权并重新执行，确认文件可自动选中并进入 Finder 原生重命名模式，链路实测闭环。
- **菜单图标尺寸与 NewFile 菜单收尾（2026-12-17）**：截图实证插件 `sfimage` 使用默认 SF Symbol 画布时明显大于 Finder 系统菜单图标；即使配置 `pointSize: 16`，`doc.badge.plus` 的 `NSImage.size` 仍为 20×22pt。新增共享 `MenuItemImage`，在右键菜单与工具栏弹出菜单中统一使用 16pt 最长边并按原宽高比缩放；`image=` 编码改为在 32×32 像素画布中等比居中，不再把非方形位图拉成正方形。新增 2 个回归测试，完整测试 **90/90**，Debug / Release 均 **BUILD SUCCEEDED**。生效目录的 `NewFile` 升至 1.0.3：固定标题改为 `New File…` / `New File`，父项保留图标，所有子项移除图标，用户自定义模板名保持原文；`bash -n` 与菜单输出核对通过。已用后台启动方式将宿主切到新 PID 8507，并终止旧 Finder Sync 扩展进程，等待下次打开菜单自动加载。
- **Option 交互与终端布局扩展（2026-12-17）**：扩展在右键菜单构建与动作阶段用 `CGEventSource.flagsState(.combinedSessionState)` 采样 Option 状态，经 IPC / `FWContext.optionKey` 传入脚本并提供 `FW_OPTION_KEY=true|false`；工具栏沿用启动器传入的 Option 状态。`split=center` 新增为终端布局：Finder 不变，终端在当前屏幕居中，优先使用可用高度的 80% 并保持 3:2，宽度超出可用屏幕时等比收缩。`TerminalHere` 默认交互保持上下分屏，Option 触发直接显示三个带图标的一级布局动作；内置和生效 `TemplatePlugin` 同步了 Option 示例、`split=center` 与开发文档。用户实测发现 Finder 标签被关闭风险及前两个布局图标互换：宿主移除分屏前置 Finder 窗口的操作，居中模式找不到目标窗口时仅读取当前 Finder 窗口来定位屏幕、绝不新建 Finder 窗口；TerminalHere 图标已互换正确。新增回归断言，Debug 构建及完整 104/104 单测通过，待物理复验。
- **T7 剩余（可选，不阻塞代码与发版准备）**：若要严格证明「菜单展开期间改选文件」生效，可对比一次 build 与 action 的 `selected` 差异；本轮后台改选未成功，属自动化能力边界，非实现缺陷。**T8 发版按 fsd2 规则仍需用户确认后执行**（push / ff 合入 master / 打 tag）；用户已明确本轮节奏为「先针对性迁移部分旧插件（并非全部）、体验 OK 后再发布」。

# 3、待办与待决策清单

## 3.0、Sparkle 更新接入（v2.3.0，待随版发布）

- 菜单栏和设置页的「检查更新」统一调用 Sparkle 2.11.1。Sparkle 显示检查结果、下载进度及安装确认。设置页保留自动检查、频率和预览版选择，插件编辑仍走宿主的保存确认。缺少配置的本地构建通过 Sparkle 显示提示，发布工作流要求配置更新清单与公钥。
- 2026-12-25 基于 v2.3.0 预览提交 e74ff0a，隔离 Debug 包验证 Sparkle 发现新版窗口和缺配置提示。126 项 XCTest 通过，arm64 与 x86_64 Release 构建通过。
- v2.3.0 的宿主以简体中文为开发语言，Sparkle 通过 macOS 的本地化机制选用自带译文。当前仅声明简体中文。后续做应用语言切换时，添加对应语言资源并在重启后验证 Sparkle 界面；隔离包临时加入英文资源后，已验证英文启动参数可切换新版提示。
- 2026-12-25 本机 macOS 26.7.3 验证。119 项 XCTest 通过。使用正式分发脚本所用的 Apple Development 签名身份，为独立 Debug 测试包制作签名 ZIP，使用 localhost 清单从构建号 1 升至 2。验证发现、下载、安装、重新启动及严格签名校验。双架构 Release 在关闭 Swift batch mode 后构建通过。
- 随版发布时设置仓库变量 FW_SPARKLE_FEED_URL 与 FW_SPARKLE_PUBLIC_KEY，使用对应私钥对最终产物签名。按 Sparkle 发布文档生成清单，将默认渠道留给正式版，预览条目标记为 beta。保留旧版可识别的 DMG 和 SHA-256，先发布并核对资产，再发布清单。
- 发布验收覆盖已发布版本进入 Sparkle 的迁移、正式包 DMG 更新、预览版到同营销版本正式版、编辑保护，以及安装后 Finder Sync、辅助功能授权和插件设置复用。
- v2.3.0 分发包允许 Sparkle 显示「以后自动下载并安装更新」，默认由用户自行勾选。
- 用占位 HTTPS 地址和测试公钥执行现有打包脚本，通用 Release 构建、严格签名校验、DMG 生成及 SHA-256 核验均通过。产物仅用于本地验证。

## 3.1、工具栏按钮「修饰键分流」（状态：已完成；2026-12-17）

- 诉求：工具栏按钮区分「立即执行指定操作」与「显示更多菜单项」。左/右键仍不可识别：Finder 消费鼠标事件，启动器无事件循环；本功能只以 Option 修饰键分流。
- 实现：启动器启动瞬间读取 `CGEventSource.flagsState(.combinedSessionState)`；已运行宿主经分布式通知 `userInfo` 接收，冷启动宿主经 `-FWToolbarOptionKey YES|NO` 参数接收。普通点击优先直接执行唯一有效的一级 `primary=true` 动作；未声明 primary 时兼容原有「唯一项直执行」规则；⌥ 点击强制展示完整菜单。
- 实证：Finder 工具栏上按住物理 ⌥ 点击启动器仍正常拉起 App；开发版 `新建文件.app` 的 ⌥ 点击显示含 `New File…` 父项的完整菜单，证明启动器读取并传递的 flagsState 可用。合成自动化 ⌥ 事件不进入 `flagsState`，因此未将其作为判据。
- 验收：Debug / Release 构建通过；101 项单元测试通过，覆盖 `primary=true` 解析、多项菜单的默认直执行与 ⌥ 强制完整菜单。
- 不采用：全局 `CGEventTap` / 辅助功能监听（需辅助功能授权、常驻监听、AX 遍历定位点中的工具栏项，脆弱且与轻量定位冲突）；「两个按钮分别执行 / 弹菜单」零开发，但要写成两个插件。

## 3.2、右键菜单上下文参数契约重构（状态：已实现 T1~T7、三 case 及两项严格版补做与动作期重采样均已实证；待 v2.0.0 发版；2026-12-16 登记）

- 背景：现有契约只向插件传「当前目录 + 选中项」扁平视图。扩展侧 `menuKind` 与 `targetedURL()` 原始值在「扩展 → IPC → 主 App → 脚本」链路中被丢弃；`FW_ENTRY` 无法区分构建期与动作期；`FW_SELECTED_PATHS` 以换行拼接、多路径有损；终端动作下 `FW_PLUGIN_DIR` 由 `bash=` 命令路径推导（如 `/bin/ls` 得到 `/bin`），语义漂移。因此「空白处 / 选中项 / 边栏显示不同菜单」「点中目标与选中项分离」「按插件或宿主版本分支」等需求无法实现。
- 设计前提（2026-12-16 用户确认）：App 与插件仅本人使用，**不要求兼容现有插件**，优先考虑合理性与最佳实践；现有插件后续随契约改造。因契约破坏性变更，本次重构**发布 v2.0.0**；所有设计与实现都应是最佳设计，**不采用短期临时方案**（含一次性诊断代码）。仍属硬约束的是：`FW_` 前缀、构建期 2.5s / 单脚本 1.5s 时限、扩展沙箱只采集不富化、日志体积控制。
- 契约 v2 方向：宿主写一份结构化上下文文件，以 `FW_CONTEXT_FILE` 传路径；高频标量仍用环境变量但标注为「便利视图」，结构化信息以 JSON 为准。参数分「强保证」（`FW_MENU_KIND`、`FW_TARGET_PATH`、选中项数组、`FW_PHASE`）与「尽力而为」（窗口目录、外观、文件属性），插件只对强保证项做关键分支。
- 实证门槛（Finder 分栏模式三个 case，2026-12-16 提出）：`contextualMenuForContainer` 下 `targetedURL()` 是否返回被点目录还是 nil；空白处右键是否保留既有选中；右键点击未选中项时 `selectedItemURLs()` 是收敛为该项还是保持多选。三项决定「窗口目录」参数能否给出、以及 `FW_TARGET_PATH` 与选中项的关系。**实证不作为临时改动**：v2 结构化日志把每次构建请求的 `menuKind` / `targetURL` / `selected` 原值作为正式字段长期写入，三个 case 右键一次读日志即可定案。2026-12-16 真机 26 次右键（含 4 次后台自动化）已定案主体结论：`container` 下 `targetedURL()` 返回被点目录（26/26 非 null 且为目录），空白右键 `selected` 为 `[]` 或单个父列高亮文件夹、未观察到既有文件多选被保留；并否定了「`items` 下 `target` = 被点项」的假设（10 次 `items` 中 7 次 `target` 为容器目录且不在 `selected`），被点项目由 `selected` 给出。**严格版两项已于 20:34 授权自动化补做并定案**（前台键盘造多选 + 后台投递右键）：4 项多选存在时空白右键 `selected` 仍为 `[target 自身]` 单项；`[logs, settings-dev.json]` 两项选中时右键未选中项 `settings.json`，`selected` 收敛为 `[settings.json]` 单项、`target` 仍为容器目录 `…/FinderWand/logs`。即 `container` 不保留既有文件多选、`items` 未选中项右键会替换既有选中，两项均从观察值升为定案。右键动作期重采样已于 19:50 实证通过（`contextFallback` 为 null、`contextAgeMs` 7346 / 3588 ms），第四轮再补 32635 ms 长间隔样本；详见 `DESIGN.md` 6.5「第四轮」与 2.14 T7 结论段。
- 预估改动：扩展 `menu(for:)` 与 request JSON、`Shared/FWIPC.swift`、`PluginService` 上下文结构体、`TerminalLaunchScript`、`PluginOutputParser`、内置模板、现有插件、断言测试与 `README` 5.4 / `DESIGN` 2.3、2.5。
- 设计定稿（2026-12-16）：`DESIGN.md` 第 6 节；分支根 `.worktrees/feature/v2.0.0-contract/`。契约 v2 关键取舍：不再用位置参数传上下文、取消有损的多路径环境变量、多选一律读 `FW_CONTEXT_FILE`、`cwd` 兜底不允许空串、动作期由扩展在 action 中重采样而非复用构建期快照、分栏三 case 由结构化日志正式字段实证。

## 3.3、运行日志按天保存（状态：已实现 T4；保留期/分段大小自定义仍为待办；2026-12-16 定稿）

- 决策（2026-12-16 用户）：日志改为按天保存，默认最多保留 7 天；取代现有 `run.log` 单文件 + 超过 1MB 轮转为 `run.log.1` 的机制。沿用「日志不脱敏」的既有决定。
- **结构化 JSONL 定义**：每行是一个完整 JSON 对象（newline-delimited JSON），整个文件不是单个 JSON 文档、不加数组包裹与逗号；append-only 单行写入，崩溃最多损坏最后一行，且分段边界天然落在行边界上。每行含 `ts`/`phase`/`pluginId`/`requestId`/`context`（含 `menuKind`/`target`/`selected` 原值）/`action`/`status`/`output`/`truncated`/`summary`，既便于排查也承载上下文契约的实证数据。
- **体积策略（2026-12-16 用户修订定稿）**：只限制**单文件**，**不设单日上限**——日志用于追查问题，可追溯期内必须完整；取消此前「单日 5 MiB 上限、超限停止记录并累计丢弃计数」的建议。
  - 单条 `output` 截断到 16 KiB（头尾各留约 6 KiB + 省略标记），并置 `truncated=true`；这是防单条撑爆的硬约束。
  - 分段大小 1 MiB；写入前判断「当前段 + 本条 > 1 MiB」即切到下一段，绝不覆盖、绝不删当天已有段。
  - 命名统一带零填充序号：`logs/run-YYYY-MM-DD.001.jsonl`、`.002`、`.003`…（首段也带 `.001`）。相比 `-1`/`-2` 示意，字典序即时间序，`cat run-2026-12-16.*.jsonl` 可直接按序拼接；3 位序号覆盖单日约 1 GiB，足够。按本地日历日切分，跨天新建当天 `.001`。
  - 唯一的总体积约束是**保留期**：按天保留 7 天，删除第 8 天及更早那一整天的全部分段；不因体积大而提前删当天日志。极端异常（单日段数超阈值）只发一次系统通知告警，不丢日志。
  - 全部判定/切段/清理在现有串行 `logQueue` 内完成，避免并发动作同时切段的竞态。
- **后续待办**：支持用户自定义保留天数与单文件大小（如 `settings.json` 增加 `logRetentionDays` / `logSegmentBytes`），本轮只登记、不开发。
- 影响面：`PluginService.appendRunLog` 与 `logRotationSize`、`AppInfo.logFileURL`、`failureNode` / `notifyActionFailure` 的日志入口、`scripts/uninstall.sh --purge-config`、`README` 4.3、`DESIGN` 2.3。

## 3.4、v2.0.0 发版与插件生态迁移（状态：生态迁移已实现 T5/T6，发版 T8 待用户确认；2026-12-16 登记）

- 决策（2026-12-16 用户）：上下文契约破坏性变更，本次重构发布 **v2.0.0**。
- 迁移清单：元信息 `schema` 升到 2 并让宿主按 schema 明确拒绝旧契约插件（给出可操作提示，不静默失效）；`minAppVersion: 2.0.0` 配合现有安装校验；内置 `Resources/TemplatePlugin`、市场仓库 `AndyM129/FinderWand-Plugins` 全部插件、本机插件目录内插件同步改造；`CHANGELOG.md` 写清 v1.6.0 → v2.0.0 的升级提示。
- 发版链路无需改动：`v2.0.0` tag 触发 `.github/workflows/build-release.yml`，正式版版本号取 tag 名；`Configs/Base.xcconfig` 的 `MARKETING_VERSION` 同步到 2.0.0 以免手动触发的测试版不一致。
- **RC 不占正式版本号**：从目标分支手动触发 `Build and Release`，生成 GitHub prerelease 与独立 tag `v2.0.0-beta-<commit>-<timestamp>`；App 的 `CFBundleShortVersionString` 为目标版本 `2.0.0`，但不会创建正式 tag `v2.0.0`、不会成为 Latest Release。预发布说明读取 `CHANGELOG.md` 的 `Unreleased` 段；正式发布仍在归档后单独推送 `v2.0.0`。
- **RC 更新边界**：已发布的正式版 v1.6.0 只请求 GitHub `releases/latest`，无法发现 prerelease；不能为了验收把 RC 冒充 Latest。RC 阶段使用基于 v1.6.0 数据与安装状态的升级测试构建验证迁移，并单独确认 RC 能发现后续 RC 与同为 `2.0.0` 的正式版；正式 `v2.0.0` 发布后，再用原版 v1.6.0 完成真实应用内升级验收。
- **RC 验收清单**：确认设置、插件目录、Finder 扩展和已有工具栏按钮不丢失；验证冷启动、登录启动和不同 App 路径启动始终单实例；逐个体验当前生效插件的右键菜单与工具栏英文显示；覆盖 `AppActions` 的 Force Quit 正常/未运行失败、Remove Quarantine、点击后目标消失或被替换；模拟下载失败、SHA-256 失败与替换失败并确认旧版本仍可启动；正式版发布后补做原版 v1.6.0 → v2.0.0 应用内升级。
- **迭代节奏（2026-12-16 用户确认）**：待本轮自动化测试通过后，先**针对性迁移旧插件（并非全部）**——本机旧插件已整体重命名为 `~/.config/FinderWandPlugins-v1`，新目录 `~/.config/FinderWandPlugins` 目前只有 `TerminalHere`（已改为「右键菜单 + 工具栏」双入口）；用户按需逐个迁移并体验，体验 OK 后再发布 v2.0.0。市场仓库 `AndyM129/FinderWand-Plugins` 因插件市场尚未正式开启而暂停维护，T6 已推送的 `8c3d0d0` 保持现状、不再同步双入口改造。**T8 发版顺位在插件迁移与体验确认之后**，且仍须按 fsd2 规则由用户确认 push / ff 合入 master / 打 tag。

## 3.5、v2.0.0 后续待办（2026-12-17 登记）

- `AppActions` 破坏性动作确认：研究宿主协议级 `confirm=` 或插件内确认，覆盖 Force Quit 的未保存数据风险与 Remove Quarantine 的安全属性变更；不在 v2 契约发布前仓促扩字段。
- 工具栏修饰键分流：已在 3.1 完成，普通点击执行主操作、Option 点击打开完整菜单。
- 日志可配置：按 3.3 的既有登记，后续按真实需求开放 `logRetentionDays` / `logSegmentBytes`，当前 7 天 / 1 MiB 默认值保持不变。

## 3.6、设置窗口原生框架（已完成；2026-12-22）

- 用户要求基于 `master` 单独开发设置页，使用原生 AppKit，并以 macOS 系统设置的侧栏、详情页与历史导航为交互基线。分支根为 `.worktrees/feature/settings-window-native/`，分支 `feature/settings-window-native`，基线 `c3083bb`。
- 首个可验收模块选定为「通用 → 默认终端」：设置窗口提供固定侧栏、App 图标与版本信息、原生工具栏前进/后退，以及可重用的页面路由历史。菜单栏新增「打开应用设置…」。
- 默认终端直接复用 `TerminalDriverRegistry` 与 `AppSettings`：系统终端和 iTerm 按实际安装状态展示，未安装项禁用；选择后即时原子写入开发版 `settings-dev.json`，后续终端动作立即使用新设置。其它一级项目前只呈现明确的未实现页，不伪造配置行为。
- 验证：`./scripts/build.sh Debug` 通过；`xcodebuild -project FinderWand.xcodeproj -scheme FinderWand -configuration Debug -derivedDataPath .build/DerivedData test -quiet` 通过（含新增导航历史单测）。尚待用户目测验收窗口布局与交互。
- 2026-12-21 视觉基线：用户确认侧栏、分区卡片、页头渐隐、滚动条与列表等宽的布局后，打本地标记 `settings-ui-baseline-20261221`（`fbf87b9`）供后续回滚。
- 2026-12-21 设置项补全：插件页接入新建、GitHub 安装、本地目录导入、详情、在 Finder 中显示、导出 ZIP、卸载与 Finder 工具栏生成、重生成、移除；通用页支持选择或恢复插件目录，保存后提示重启生效，并展示工具栏 App 目录。
- 高级页支持日志总大小、清理全部日志、保留天数与单文件上限；配置写入 `settings*.json` 并保留未知字段，恢复默认会恢复终端、插件目录、日志、更新与开机自动运行，不移动插件文件。关于页支持自动检查更新、检查频率与接收预览版，正式版仅在开启后查询预发布 Release。
- 2026-12-22（基于 v2.0.0 的开发版）：用户验收侧栏样式，存为本地标记 `settings-ui-sidebar-approved`（`3a2b73b`）。随后更新品牌副标题。插件目录和工具栏 App 目录统一在重启时生效，页面显示当前及待生效路径。工具栏默认跟随插件目录的 `.ToolbarApps/`，可单独覆盖。正式版与开发版按宿主 Bundle ID 区分，新生成的开发版启动器使用 `.dev.app`，历史目录中的按钮在原处继续管理。插件详情显示工具栏状态和 Finder 入口，新建或安装成功后进入详情。编辑时显示主脚本语法高亮，退出应用也检查未保存内容。诊断邮件以草稿状态为准，日志清理后重新读取实际大小。
- 手动或自动检查发现更新后，若已开启自动下载安装，下载校验完成后可自动安装并重启。有未保存的插件编辑时停在「可以开始安装了」，由用户明确处理编辑内容后继续。若旧进程未退出，辅助脚本取消替换。
- 插件列表补充图标和作者主页入口。Markdown 编辑接入实时预览，直接编辑排版后的内容仍待实现。主脚本可调用本机 shfmt 格式化草稿，保留元信息块。权限页接入辅助功能、输入监控和完全磁盘访问的拖拽引导原型。帮助页新增诊断记录子页和待反馈计数。
- Debug 构建、112 项单测和 Release 构建通过。macOS 26.7.3 已启动开发版并确认新副标题及两个生效路径的显示。待验收项包括目录切换后的历史工具栏按钮及 Option 点击、`.dev.app` 的 Finder 显示与拖入、权限拖拽、实际 shfmt 输出、邮件客户端附件、诊断报告完整性和更新覆盖安装。
- 2026-12-22 设置页布局复验。重新打开时在指针所在屏幕的可用区域内居中。通用页两种目录统一显示只读路径框和目录操作。插件页将新增、刷新和打开目录移入已安装列表标题右侧，作者主页改为图标，开关右对齐。已在开发版检查两页布局、新增菜单与刷新入口，112 项单测通过。
- 修复 v2.0.0 开发版手动重新生成工具栏 App 的目标目录。手动生成在生效目录内创建或替换，后台同步继续原地维护旧按钮。使用独立临时目录和真实启动器模板验证了历史按钮已存在时，新按钮出现在自定义目录，再次生成会替换同一路径下的按钮。
- v2.0.0 开发版插件列表改为单独固定右侧开关，作者链接移到标题旁并加点状下划线。详情页工具栏说明使用按钮左侧的可用宽度。手动生成以插件 ID 命名，历史按钮原路径保留。实机确认列表对齐、说明完整显示，以及新生成的 NewFile.dev.app 与显示名 NewFile。112 项单测通过。
- v2.0.0 开发版设置页复验。Finder 扩展按当前内嵌副本的 PlugInKit 状态校正，自动化静默检查 Finder，完全磁盘访问通过打开受保护目录的句柄检查。实机确认六项均显示已授权，点击刷新可重新检查。运行日志说明移至分区页脚，快速上手改为默认折叠且同时只展开一项。112 项单测通过。

- 2026-12-22 设置页最终验收并发版 v2.1.0：统一标题栏按钮的样式与尺寸，修复边栏收起时历史导航不可见及上下边距不一致，移除按钮高亮态并补齐两种状态图标；边栏收起和展开使用 0.25 秒 EaseInOut 过渡。完成主题层与 4 pt 栅格整理，112 项单测通过。发布提交经 master 合并后打 v2.1.0 标签，由 GitHub Actions 构建 DMG 与 SHA-256。

## 3.7、引导式授权探索与开发（进行中；2026-12-23）

- 用户要求基于 `master` 新建 Worktree，推进 FinderWand 所需权限的「如视频效果」引导式授权。分支根为 `.worktrees/feature/guided-permission-authorization/`，分支 `feature/guided-permission-authorization`，基线 `origin/master` `2b47816`（v2.1.0）。
- 视频目标：点击「去授权」后打开对应系统设置页，在系统设置窗口上方持续显示说明浮层，并允许用户把当前 FinderWand App 拖入系统权限列表，减少手动添加步骤。
- 现状核对：`Sources/SettingsPagesViewController.swift` 已有第一版隐私页深链、浮动 `NSPanel` 和 `PermissionGuideAppIcon` 拖拽源；自动化、通知与 Finder 扩展不适合套用同一拖拽提示，继续走各自系统流程。
- 本轮完善：用 `PermissionGuideKind` 明确区分引导类型；辅助功能、输入监控、完全磁盘访问显示拖拽浮层，浮层支持全空间/全屏辅助、窗口拖动且不会成为激活窗口；补充图标圆角与拖拽提示，并移除说明中未使用的变量。
- 验证：`./scripts/build.sh Debug` 通过；`xcodebuild test` 112 项、0 失败；Release 编译通过；`git diff --check` 通过。Peekaboo 已确认权限页入口与六行权限状态正常显示；当前开发版权限均已开启，未点击已授权按钮复现未授权弹窗。
- 待用户实机验收：在关闭相关权限后点击「去授权」，确认系统设置定位、浮层位置、跨 Space 显示及拖拽 App 到系统列表的效果。
- 2026-12-23（基于 v2.1.0）按图 2 修正浮层：改为贴在系统设置窗口底部的无标题栏横条，顶部显示向上箭头、指引和关闭按钮，整块 App 胶囊可拖动。macOS 26.7.3 已从辅助功能入口打开并截到浮层，最终 Debug 测试 112 项、Release 构建通过。系统列表实际接收拖放与授权回刷待复验。
- 2026-12-23（基于 v2.1.0）补齐 Finder 扩展入口的底部浮层。浮层提示在系统设置的「Finder 扩展」中开启当前版本的扩展，使用文字指引。
- 2026-12-23（基于 v2.1.0）移除毛玻璃上的深色遮罩。浮层靠系统设置窗口右下方，向上箭头、两行以内的说明、可拖拽应用胶囊与关闭按钮同排对齐。两类浮层共用 4 pt 栅格尺寸。
- 2026-12-23（基于 v2.1.0）按权限列表左缘调整浮层起点。关闭按钮移至右上角，拖拽胶囊靠右，两者的交互区域分开。布局沿用 4 pt 栅格，列表过窄时保留引导所需宽度。已在 macOS 26.7.3 的「辅助功能」页核对布局，112 项测试和 Release 构建通过。
- 2026-12-23（基于 v2.1.0）将关闭按钮移到左上角。拖拽胶囊高度调整为 40 pt，上、右、下各留 16 pt，沿用 4 pt 栅格。
- 2026-12-23（基于 v2.1.0）降低关闭图标对比度。引导说明根据可用宽度自然换行。
- 2026-12-23（基于 v2.1.0）关闭授权指引说明文字的选中行为。

## 3.8、Finder 右键菜单版本自动切换（v2.3.0）

- 已实现开发版优先接管、退出后回到分发版，以及无宿主时直接显示单个启动入口。每次构建菜单重新检查宿主和扩展运行状态。
- Debug、Release 构建与签名校验通过，126 项 XCTest 通过。Finder 实机菜单切换待解锁后复验。

## 3.9、设置窗口与插件编辑快捷键（v2.3.0）

- 注册 AppKit 主菜单，恢复设置窗口的关闭及编辑快捷键。⌘Q 先确认退出，随后仍检查未保存编辑。菜单栏的「退出 FinderWand」沿用原行为。
- macOS 26.7.3 实测关闭窗口、取消退出、确认退出以及未保存保护。已在主脚本验证粘贴、输入和删除，并在说明及更新日志验证粘贴。Debug 测试 126 项和 Release 构建通过。
- 同版复验辅助功能入口打开系统设置、显示浮层和返回后收起浮层。2026-12-25 用户确认引导式授权已验收。

## 3.10、设置窗口标题栏双击（v2.3.0）

- 透明标题栏空白区域按 macOS 的双击偏好执行窗口操作。使用 AppKit 缩放记录并恢复原来的窗口位置与尺寸。
- macOS 26.7.3 已验证侧栏展开、收起时均可双击填充并还原。侧栏按钮仍可点击。Debug、Release 构建通过，126 项 XCTest 通过。

## 3.11、工具栏编译警告（v2.3.0）

- 菜单弹出时显式丢弃未使用的返回值。读取辅助功能父节点时先校验返回值及类型，异常值按无父节点处理。
- 本地 Release 构建通过，日志中未再出现上述两条 Swift 警告。

## 3.12、菜单栏图标下拉菜单快捷键（v2.3.0）

- 打开菜单后，⌘O 打开插件目录，⌘U 立即检查更新，⌥⌘U 切换自动检查更新，⌥⌘L 切换开机启动。设置和退出分别使用 ⌘, 和 ⌘Q。版本号仅用于展示。
- Debug、Release 构建通过，126 项 XCTest 通过。用户已确认开发版，可合入 develop。

# 4、脚本说明

所有脚本在 `scripts/` 下，均以 zsh 编写，从项目根目录执行。

## 4.1、build.sh

- 用途：生成 `.xcodeproj`（XcodeGen）并本地编译。
- 用法：`./scripts/build.sh [Debug|Release]`（默认 Debug）。
- 说明：自动探测 Xcode.app 设置 `DEVELOPER_DIR`（本机 `xcode-select` 指向 CommandLineTools）；DerivedData 固定到 `./.build/DerivedData`。

## 4.2、package-dmg.sh

- 用途：编译 Release 通用二进制并打包 `.dmg`（本地/CI 通用）。
- 用法：`CHANNEL=stable MARKETING_VERSION=0.1.8 BUILD_NUMBER=N LABEL=v0.1.8 ./scripts/package-dmg.sh`；`CHANNEL=beta` 出测试版。
- 说明：注入渠道/commit/时间戳到 Info.plist；从内到外 ad-hoc 重签（先带 entitlements 签扩展，再签 App，禁用 `--deep`）；`hdiutil` 产出 `.dmg` 与 `.sha256`。dmg 卷图标复用 App 的 `AppIcon.icns`（与 App 图标一致）；安装窗口背景以 `Resources/finderwand-dmg-bg@2x.png`（@2x，权威源）合成 HiDPI TIFF（下采样得 @1x，`tiffutil -cathidpicheck` 合成），窗口点数取 @2x 尺寸的一半，Retina 下铺满；缺 @2x 时回退用 `finderwand-dmg-bg.png` 当 @1x。打包流程为「UDRW 挂载 → 设卷图标属性与 Finder 窗口布局 → 转 UDZO」；窗口布局依赖 GUI 会话，本机因 TCC 限制 `hdiutil` 可能失败，实际出包以 CI 为准。

## 4.3、uninstall.sh

- 用途：清理开发调试期残留（App、构建产物、沙箱容器、偏好、缓存等），保证全新安装不受影响。
- 用法：`./scripts/uninstall.sh [--dry-run] [--purge-config]`。默认保留 App 配置目录 `~/.config/FinderWand`（含 `settings*.json`、`run.log`）与插件目录 `~/.config/FinderWandPlugins`；加 `--purge-config` 才删除这两个默认目录，`settings.json` 里自定义的插件目录只提示、不删除。
- 说明：日志用 emoji 标识（🗑️✅ 删除成功、🗑️❌ 失败、⚠️ 警告/系统保护跳过）；会重建 LaunchServices 并重启 Finder；沙箱容器受 SIP 保护删不掉属正常（可在 Finder 里拖废纸篓）；「登录项与扩展」僵尸项可注销重登或 `sfltool resetbtm` 清除。

## 4.4、gen-appicon.sh

- 用途：基于 1024px 源图生成 macOS App 图标集。
- 用法：`./scripts/gen-appicon.sh [源图路径]`（默认 `Resources/finderwand-icon-1024.png`）。
- 说明：输出到 `Sources/Assets.xcassets/AppIcon.appiconset/`，标准 10 槽位（16/32/128/256/512 @1x/@2x）；写合法 JSON（真实换行），并确保 Asset Catalog 根 `Contents.json` 存在。

## 4.5、gen-menubar-icon.sh

- 用途：基于 1024px 源图生成菜单栏模板图标。
- 用法：`./scripts/gen-menubar-icon.sh [源图路径]`（默认 `Resources/finderwand-menubar-icon-1024-light.png`）。
- 说明：输出到 `Sources/Assets.xcassets/MenuBarIconTemplate.imageset/`，universal 1x/2x（18pt），模板渲染（`template-rendering-intent=template`），供 `NSImage(named:)` 加载后随深浅色自适应。

## 4.6、发布流程（CI）

- 触发：推送 tag `vX.Y.Z` → GitHub Actions（`.github/workflows/build-release.yml`）构建正式版并创建 Release 上传 `.dmg`；`workflow_dispatch` 手动触发出测试版。
- 便捷做法（gh 已登录）：`gh api --method POST repos/AndyM129/FinderWand/git/refs -f ref="refs/tags/vX.Y.Z" -f sha="$(git rev-parse HEAD)"` 创建 tag 触发；`gh run watch <id> --exit-status` 跟踪。
