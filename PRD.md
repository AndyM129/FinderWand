# 1、项目目标

我想通过 AI Coding，从零开发一款 Mac APP，说明如下：

- APP 名称：FinderWand
- 意思：访达的魔杖
- 作用：

  - 支持在 Finder 的右键菜单中，添加任意个一级菜单项，每个一级/子级菜单项 都支持添加任意个子级菜单项

  - 每个菜单项 都支持点击时 执行指定动作，如 执行指定的 shell / python / nodejs 等命令
- 架构：

  - 基于 Swift + AppKit 实现

- 功能设计：
  - 先不用实现配置页，APP 启动后，会在系统 菜单栏中显示 APP 的图标，点击后显示子菜单，包括：

    - 刷新：重新加载相关配置，以便在有配置更新时 立即生效

    - 打开插件目录：点击后，自动在 Finder 中打开 `settings.json` 配置的插件目录（缺省 `~/.config/FinderWandPlugins`）

    - —————— （分割线）

    - 检查更新：点击后 立即查看当前 GitHub 代码库中是否有新的安装包，如果有，则弹窗提示，包括：
      - 新版的 版本号
      - 更新说明
      - 立即安装按钮
      - PS：该功能 可以复用开源的 通用组件来实现

    - 开机自动运行：点击时 可以切换「开机自动运行」的状态，默认在 APP 首次运行时，自动开启该配置&功能

    - 关于 FinderWand (vX.Y.Z)：标题带当前版本号（正式版如 `v1.5.1`，测试版如 `v1.5.1 beta-fb4fdff`，本地开发如 `v1.5.1 dev`）；点击时，直接在浏览器中 打开当前项目的 GitHub 仓库主页

    - —————— （分割线）

    - 退出 FinderWand：点击后，直接退出当前 APP

  - 在任意路径下，每次呼出 Finder 的右键菜单时，都遍历插件目录下的 `.sh` 文件，并将当前所在路径，以及所有选中的文件的路径传入 `.sh` 文件
    - 每个 `.sh` 文件，为一个一级菜单项，其内容的具体规则，请参考 xbar 的设计&文档 https://github.com/matryer/xbar-plugins/blob/main/CONTRIBUTING.md
    - 在上述文档&设计的基础上，支持：
      - 在每次呼出 Finder 的右键菜单时，都能基于传入的当前所在路径，以及所有选中的文件的路径传入 `.sh` 文件，自行处理 要显示的 一级或子级的菜单项（或不显示）
- 附加说明：
  - 我是个人开发者，没有任何付费的 Apple 开发者账号，后续仅通过三方平台，直接提供`.dmg` 安装包进行分发
  - 在该 APP 使用的过程中，涉及文件夹权限时，不要有文件夹授权弹窗或提示
  - 我需要该 APP 是可以在每个「阶段/版本」完成开发后，进行打包为 `.dmg` 安装包，并可以在该项目的 GitHub 代码库的 releases 页下载、安装的
    - 具体可以参考 同为 MacOS APP 的开源项目  EdgeMark 的配置
      - 其代码库地址为 https://github.com/Ender-Wang/EdgeMark/tree/main
      - 其 `.github/workflows` 配置地址为 https://github.com/Ender-Wang/EdgeMark/tree/main/.github/workflows




# 2、插件元信息、目录化与分享安装

> 目标：为后续「插件分享与一键安装」打基础，让每个插件自带展示信息与安装约束，并规范插件在磁盘上的组织形式。详细设计见 `DESIGN.md`。

## 2.1、插件形态：由单文件升级为目录化

- 一个插件 = 一个文件夹，放在插件目录（缺省 `~/.config/FinderWandPlugins/`）下，目录可在 `settings.json` 的 `pluginsDirectory` 中指定。
- 文件夹名即插件 id，作为插件的运行期身份与去重标识。
- 入口脚本固定为 `main.sh`；插件相关资源（图标、预览图等）放在同一文件夹内。
- 插件目录可含 `README.md` 作为该插件的使用说明（人读，可选），与 `main.sh` 头部的元信息（机读）分离。
- 右键菜单只加载「含 `main.sh` 的插件文件夹」；顶层散放的 `.sh` 不再加载（破坏性变更，需迁移进文件夹）。

## 2.2、插件元信息

- 在 `main.sh` 头部（紧跟 shebang）以注释块声明元信息，供分享、安装、管理时的信息显示与校验。
- 因为是注释，脚本执行时会被 shell 跳过，不影响执行效率。
- 字段：`schema`、`id`、`title`、`description`、`iconUrl`、`previewUrl`、`tags`、`version`、`author`、`authorUrl`、`minAppVersion`、`enabled`、`timeout`、`entries`、`toolbarIcon`。
- 图片字段 `iconUrl`、`previewUrl` 同时支持网络图（`http(s)://`）与插件文件夹内相对图。

## 2.3、启用开关

- `enabled` 取值 `true` / `false`。
- 当且仅当存在该项且值为 `false` 时，右键菜单逻辑不加载该插件（不执行、不出现在菜单）。
- 缺省（未声明）视为启用。

## 2.4、安装插件（三种来源）

- 入口:菜单栏「已安装插件」下方为「安装插件」子菜单,含三项:
  - 从插件市场安装:输入插件 id,从市场公开仓库 `https://github.com/AndyM129/FinderWand-Plugins`(默认分支 `master`)拉取根目录下同名 `<id>` 文件夹。
  - 从指定插件仓库安装:输入仓库地址(`owner/repo` 或完整 GitHub 地址),拉取整个仓库到插件目录,插件文件夹名即仓库名(Repository name)。
  - 从指定目录导入并安装:选择本地目录,拷贝到插件目录,插件文件夹名即所选目录名。
- 安装校验:落地文件夹名须为文件系统安全标识(拒绝路径穿越);内容须含 `main.sh`;按其 `minAppVersion` 校验当前 App 版本,过低则拒绝并提示。
- 已存在时冲突处理(三种来源统一):弹窗给出三个选项:
  - 取消:放弃本次安装。
  - 备份后安装:先将现有插件文件夹压缩为 `<id>-bak<时间戳>.zip`(与插件同级放在插件目录根下),再整体替换为新版本。
  - 覆盖安装:用新内容的同名文件覆盖现有,现有的其它文件保持不动(overlay 合并)。
- 结果以系统通知反馈,并刷新「已安装插件」列表。

## 2.5、Finder 工具栏按钮

- 插件用元信息 `entries` 声明使用方式：「Finder 右键菜单」`contextMenu`（缺省）、「Finder 工具栏」`toolbar`，可多选；只声明 `toolbar` 的插件不出现在右键菜单。
- 一个工具栏插件对应一个工具栏按钮，可有多个。插件只有一个一级菜单项时，点击直接执行；有多个时弹出下拉菜单，支持多级子菜单。
- 菜单栏「Finder 工具栏」子菜单列出工具栏插件，可生成、重新生成、移除按钮；生成后在 Finder 中选中按钮，用户按住 ⌘ 拖到工具栏。
- 按钮图标用元信息 `toolbarIcon` 单独配置（插件文件夹内图片或 SF Symbol），按模板图片渲染，随明暗模式切换。
- 插件运行时可通过 `FW_ENTRY` 区分触发方式（`contextMenu` / `toolbar`）。
- 第一次点击时系统会请求「自动化」授权以控制「访达」（读取当前窗口路径与选中项），这是自动化授权，不是文件夹权限。

## 2.6、终端分屏（v2.3.0）

- 输出协议支持 `split=` 与 `splitSize=`，打开指定终端并按指定位置和尺寸布局。
- `split` 支持 `left`、`right`、`top`、`bottom`。旧值 `true`、`vertical`、`horizontal` 继续兼容为 50% 分栏。
- `splitSize` 支持点数、百分比和分数，例如 `480`、`50%`、`1/3`。
- `finderFrame=x,y,width,height` 与 `openWindowFrame=x,y,width,height` 可分别控制 Finder 与新窗口，四项同样支持点数、百分比和分数。
- `openApp=<Bundle ID>` 与 `openTarget=<路径或 URL>` 可打开任意 App。
- `terminal=` 不带 `bash=` 时只打开终端并 cd 到当前目录。
- 终端执行不得把 `cd`、`FW_*` 环境变量、命令与参数以「模拟键入」方式回显到终端；终端里只出现命令的输出与干净提示符。

# 3、其它已明确的产品要求（补充）

- 品牌图标：App 图标与菜单栏模板图标使用品牌图，菜单栏图标随系统深浅色自适应。
- 右键占位引导：主 App 未运行（扩展请求无响应）时，右键显示「请先启动 FinderWand」引导；主 App 在运行但无插件可显示项时，显示「FinderWand（无可用菜单）」。
- 开发版与正式版区分：扩展显示名按构建配置区分（开发版「FinderWand-Dev」、正式版「FinderWand」），避免在系统「登录项与扩展」里混淆。
- 插件目录属用户数据：插件目录（缺省 `~/.config/FinderWandPlugins/`）与 `~/.config/FinderWand/settings*.json` 的内容为用户数据，程序不得擅自覆盖用户手改的内容。

# 4、工程配置

- 系统兼容性：
  - Deployment Target：macOS 14.0（最低支持版本）。
  - 推荐运行环境：macOS 15 及以上。
- 编译、构建缓存路径：
  - 指定到当前项目根路径下的特定文件夹中（如 `./.build` / `./DerivedData`），独立维护，避免使用 Xcode 默认全局 DerivedData 而受其他项目影响或被清理删除。
- Target 与 BundleID：
  - 开发版：
    - target：Debug
    - BundleID：`io.github.andym129.dev.finder-wand`
    - APP Name：FinderWand-Dev
  - 正式版：
    - target：Release
    - BundleID：`io.github.andym129.finder-wand`
    - APP Name：FinderWand




# 5、AI Coding 说明

- `PRD.md` 是整个项目的目标 & 需求文档
- `Plans & Progress.md` 是对`PRD.md` 中任务的拆解：
  - 以便后续逐个任务推进
  - 并在各子任务下 记录、维护当前的：
    - 计划/开发/测试进展&进度，
    - 相关决定、结论，避免后面遗忘 或反复改
- `AGENT.md` 是 AI Coding 中要遵守的要求，包括但不限于：
  - 先检查，再汇报
  - 一次只改当前任务
  - 禁止：擅自删除或覆盖
- `CHANGELOG.md` 是发版日志，包括每个版本的 版本号、日期、更新内容等（具体可参考行业规范）
- `DESIGN.md` 是整个项目的设计方案文档，持续更新维护，记录架构现状与各项功能的设计结论（如插件元信息、目录化、分享安装等）



