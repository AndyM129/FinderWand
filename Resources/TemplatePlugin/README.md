# 插件模板使用说明

这份文档说明「一个插件怎么写、怎么启用、怎么用」。开发自己的插件时，请把示例内容替换成插件自身的说明。

# 1、目录与启用

- 插件 = 插件目录（默认 `~/.config/FinderWandPlugins/`，可在 `~/.config/FinderWand/settings.json` 的 `pluginsDirectory` 修改）下的一个文件夹，文件夹名即插件 id。
- 文件夹里必须有可执行的 `main.sh`（`chmod +x main.sh`）；`README.md`、`icon.png`、`preview.png` 可选。
- 元信息 `enabled: false` 时不加载；改成 `true`、删掉该行，或在菜单栏「已安装插件」中启用即可。

# 2、元信息速查

`main.sh` 紧跟 shebang 的 `# --- ... # ---` 注释块，每行 `# key: value`，App 只读文本、不执行脚本。

| 字段 | 说明 |
| --- | --- |
| `id` / `title` | 唯一标识与显示标题；标题也是工具栏按钮的文件名 |
| `description` / `tags` / `version` | 简介、标签（如 `[git, vcs]`）、版本 |
| `iconUrl` / `previewUrl` | 图标与预览图：插件内相对路径或 `http(s)://` 网络图 |
| `author` / `authorUrl` / `minAppVersion` | 作者信息、所需最低 App 版本 |
| `enabled` | 仅显式为 `false` 时停用 |
| `timeout` | 构建右键菜单的超时秒数，缺省 1.5，允许 0.1 ~ 2.0 |
| `entries` | **入口**：缺省 `[contextMenu]`；`[toolbar]` 只做工具栏按钮；`[contextMenu, toolbar]` 两者都用 |
| `toolbarIcon` | **工具栏按钮图标**：`sf:<SF Symbol 名>` 或插件文件夹内相对图片路径，规范见第 5 节 |

# 3、输出协议速查

`main.sh` 每次被调用时按行向标准输出打印菜单项：

- 每个非空行一项；前导 `--` 对表示层级（无前缀一级、`--` 二级、`----` 三级）；纯 `---` 是分隔线。
- 标题与参数用 ` | ` 分隔，参数写 `key=value`（值可用双引号包裹）。
- 常用参数：`bash=` 配合 `param0..paramN=` 后台执行；`terminal=true|iterm|terminal` 在终端执行（可叠加 `split=true|vertical|horizontal` 分屏）；`href=` 打开链接或目录；`disabled=true` 置灰；`notify=false` 失败不通知；`sfimage=` / `image=` 菜单项图标。
- 不输出任何行即不显示，可用于条件显示；脚本非零退出或超时会发通知并写入 `run.log`。

# 4、两种入口怎么用

**右键菜单**（`entries` 含 `contextMenu`）：在任意目录或选中文件后呼出 Finder 右键菜单即可看到菜单项，改完 `main.sh` 下次呼出即生效。

**工具栏按钮**（`entries` 含 `toolbar`），一次性配置三步：

1. 元信息写好 `entries: [toolbar]`，按需加 `toolbarIcon`。
2. 菜单栏「Finder 工具栏」→ 该插件 →「生成按钮…」，Finder 会选中生成的 `.app`（dev 版在 `~/Applications/FinderWand-Dev Toolbar/`）。
3. 按住 ⌘ 拖到 Finder 工具栏；首次点击需允许「控制访达」。移除时按住 ⌘ 拖出，并用菜单「移除按钮」清掉文件。

点击时宿主以 `FW_ENTRY=toolbar` 运行插件：只有一个可执行的一级项就直接执行，唯一一项带子菜单就直接弹该子菜单，其余情况弹出整份菜单。改 `main.sh` 内容不需要重新生成按钮；改标题、图标或切换明暗模式时，宿主会原地重新生成按钮，路径不变。

# 5、工具栏按钮图标规范

- 取值：`sf:<SF Symbol 名>`，或插件文件夹内的相对图片路径（禁止 `..` 与绝对路径）；不设或读取失败时用缺省符号 `wand.and.stars`。
- 格式：NSImage 可读的位图，**必须带透明通道**（PNG 最稳妥）；不支持靠白色背景表示留白。
- 内容：**只用不透明度参与渲染**，所有非透明像素会被统一替换成深色模式浅灰 / 浅色模式深灰，因此原图颜色、渐变、阴影、文字都会丢失，白色底会变成实心灰方块。建议单色轮廓/线条图形、透明背景、图形居中且四周留白约 15-20%。
- 尺寸：无硬限制，渲染时按原图比例等比缩放（最长边占方形画布 68%），并输出 16/32/64/128/256/512/1024 多尺寸 icns 与 Finder 自定义图标；建议正方形、边长 ≥512px（最好 1024px），线条折算到屏幕约 30px 高时约 3px 宽，与系统图标观感一致。
- 更新：改图片文件（mtime 变化）、改 `toolbarIcon` 或切换明暗模式后，宿主启动或外观切换时自动原地重生成；也可手动「重新生成按钮」。

菜单项图标是另一套：`image=` 支持插件内相对路径或 base64，固定缩放为 16pt（2x 输出 32px）、保留原色；`iconUrl` 用于菜单栏插件图标，同样 16pt 并加圆角。

# 6、运行环境与调试

- 位置参数：`$1` 当前目录，`$2..` 选中项；无对应目录（如「最近使用」）时取桌面。
- 环境变量：`FW_CURRENT_DIR`、`FW_SELECTED_PATHS`（每行一个）、`FW_PLUGIN_DIR`（引用自带资源）、`FW_ENTRY`（`contextMenu` / `toolbar`）。
- 本地看输出：`FW_ENTRY=toolbar ./main.sh ~/Downloads`；语法检查 `bash -n main.sh`。
- 执行记录：`~/.config/FinderWand/run.log`；元信息是否解析正确看菜单栏「已安装插件」。
- 完整规范：App 仓库 `README.md` 5.2~5.5、`DESIGN.md`。

# 7、作者

- 作者：AndyM129
- 主页：https://github.com/AndyM129
