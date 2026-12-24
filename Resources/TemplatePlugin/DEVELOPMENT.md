# 插件开发文档

本文是 `TemplatePlugin` 面向 FinderWand `v2.0.0`（插件契约 `schema: 2`）的开发规范：目录结构、元信息、输出协议、入口、图标、运行环境与调试。`main.sh` 里的示例输出即按本文约定编写。

# 1、目录与启用

## 1.1、目录结构

每个插件占用插件根目录下的一个直接子目录。根目录默认为 `~/.config/FinderWandPlugins/`，也可通过 `~/.config/FinderWand/settings.json` 的 `pluginsDirectory` 自定义。以本模板为例：

```text
~/.config/FinderWandPlugins/
└── TemplatePlugin/       # 一个插件；目录名即安装后的插件 ID
    ├── main.sh           # 必需：固定入口；头部声明元信息，主体输出菜单
    ├── README.md         # 可选：面向用户的安装和使用说明
    ├── DEVELOPMENT.md    # 可选：面向开发者的开发与维护说明
    ├── icon.png          # 可选：本模板通过 iconUrl 引用的插件图标，尺寸 200*200 px
    └── preview.png       # 可选：本模板通过 previewUrl 引用的预览图
```

- **最小结构**只需要 `<插件 ID>/main.sh`。入口必须位于插件目录根部并具备执行权限（在插件目录运行 `chmod +x main.sh`）。不要把 `.sh` 散放在插件根目录，也不要多套一层目录，否则宿主找不到入口。
- **文档与资源**：宿主检测到根部的 `README.md` 时，会在「已安装插件」提供「查看说明」；`DEVELOPMENT.md` 不参与加载。`icon.png` 和 `preview.png` 不是固定文件名，使用本地图片时，把 `iconUrl`、`previewUrl` 指向插件目录内对应的相对路径，例如 `assets/icon.png`。
- **辅助脚本与资源**可以按需放在 `scripts/`、`assets/` 等子目录，宿主不会把辅助脚本当作入口。脚本访问随插件分发的文件时，用 `$FW_PLUGIN_DIR` 定位（例如 `"$FW_PLUGIN_DIR/scripts/helper.sh"`）；`$PWD` 是 Finder 上下文目录，不是插件目录。

## 1.2、安装与启用

复制模板时，把整个插件目录放入实际配置的插件根目录，按自己的插件 ID 重命名，并让 `main.sh` 的 `id` 与目录名一致。保留 `schema: 2` 和入口的执行权限。

模板默认设置 `enabled: false`，此时不会参与菜单构建。可将其改为 `true`、移除该字段，或在菜单栏「已安装插件」中启用。

# 2、元信息速查

`main.sh` 紧跟 shebang 的 `# --- ... # ---` 注释块，每行 `# key: value`，App 只读文本、不执行脚本。

| 字段 | 说明 |
| --- | --- |
| `schema` | 契约版本，固定为 `2` |
| `id` / `title` | 唯一标识与显示标题；标题也是工具栏按钮的文件名 |
| `description` / `tags` / `version` | 简介、标签（如 `[git, vcs]`）、版本 |
| `iconUrl` / `previewUrl` | 图标与预览图：插件内相对路径或 `http(s)://` 网络图 |
| `author` / `authorUrl` / `minAppVersion` | 作者信息、所需最低 App 版本 |
| `enabled` | 仅显式为 `false` 时停用 |
| `timeout` | 构建右键菜单的超时秒数，缺省 1.5，允许 0.1 ~ 2.0 |
| `entries` | **入口**：缺省 `[contextMenu]`；`[toolbar]` 只做工具栏按钮；`[contextMenu, toolbar]` 两者都用 |
| `toolbarIcon` | **工具栏按钮图标**：`sf:<SF Symbol 名>` 或插件文件夹内相对图片路径，规范见第 5 节 |

# 3、菜单输出语法

## 3.1、构建菜单项与子菜单

`main.sh` 的标准输出就是菜单定义。每个非空行对应一个菜单项，按输出顺序显示。普通项格式为 `标题 | key=value key=value`；不带参数时可只输出标题，例如只负责展开子菜单的父项。想在当前上下文隐藏整个插件时，正常退出且不输出菜单行；调试信息写到标准错误，避免被解析成菜单项。

**每个菜单项、子菜单项和分隔线都用一条 `printf '%s\n'` 独立输出。** 静态菜单文本用单引号。动态菜单文本用双引号，在对应位置直接展开 `${变量名}`，如 `printf '%s\n' "${title} | sfimage=${icon}"`。格式串固定，菜单文本只作为一个参数传入。禁止用一条 `printf`、`echo`、多行字符串或 here-doc 批量输出菜单。需要清理的显示文字或需要编码的动作参数先处理，再引用结果。循环每次迭代输出一个动态菜单项，分隔线单独输出。动作返回值、错误日志和数值格式化按各自协议选择格式串。

**同一条插件语句写在同一行。** 禁止用行尾反斜杠等方式把一条命令的格式串、参数或管道拆到多行。插件代码不设每行字数上限。语句过长、难以阅读或调试时，拆成含义清楚的独立步骤，每个步骤各占一行。

```bash
printf '%s\n' '我的工具 | sfimage=wrench.and.screwdriver'
printf '%s\n' '--查看状态 | disabled=true'
printf '%s\n' '-----'
printf '%s\n' '--打开项目主页 | href=https://github.com/AndyM129/FinderWand'
```

- **层级**：无前缀为一级，`--` 为二级，`----` 为三级，以此类推。先输出父项，再连续输出它的子项，每次只深入一级。空格缩进不代表层级。作为容器的父项不要同时挂点击动作。
- **分隔线**：一级用 `---`、二级用 `-----`、三级用 `-------`。单独一行写纯连字符，不带标题或参数。Finder 右键菜单里是模拟分隔线，不是原生分隔线。
- **说明项**：用 `disabled=true` 显示不可点击的状态或提示。若一项需要响应点击，须配置下节的一种动作。

以下是脚本应输出的文本，不是 Shell 命令：

```text
我的工具 | sfimage=wrench.and.screwdriver
--当前没有选中项 | disabled=true sfimage=info.circle
--开发工具 | sfimage=hammer
----后台运行示例 | bash=/bin/echo param0="hello FinderWand"
-----
--打开项目主页 | href=https://github.com/AndyM129/FinderWand sfimage=safari
---
在终端打开当前目录 | terminal=true split=bottom splitSize=50% sfimage=terminal
```

上例中 `-----` 与「开发工具」同属二级，`---` 则分隔两个一级项。

## 3.2、菜单参数

参数名使用下表的小写形式，参数之间用 ASCII 空格分隔。每项只选一种动作：打开 URL、执行命令、或仅打开终端。`terminal` 可以附加到 `bash` 动作上，指定运行位置。

| 参数 | 用法与示例 |
| --- | --- |
| `bash` | 指定可执行文件的绝对路径，例如 `bash=/bin/echo`，默认后台运行。它不是一整条 Shell 命令；命令和参数分开写。`shell` 是解析器支持的别名，新插件统一用 `bash`。 |
| `param0`、`param1`、… | 按顺序传给可执行文件，每个键对应一个参数。例如 `bash=/bin/echo param0="hello world" param1=FinderWand` 会传入两个参数。编号从 `0` 开始且不得跳号，解析在第一个缺失编号处停止。 |
| `href` | 打开 URL，例如 `href=https://example.com`。打开本地文件或目录时使用编码后的 `file://` URL，例如 `href=file:///tmp/My%20Folder`。不要与 `bash` 或 `terminal` 混用；当前解析器优先取 `href`。 |
| `terminal` | `true` 跟随 FinderWand 的终端设置，`iterm` 或 `terminal` 分别指定 iTerm 或系统终端，`false` 表示不走终端。配合 `bash` 时在终端执行；只有 `terminal` 时打开终端并进入上下文工作目录。 |
| `split` | 配合 `terminal` 使用：`vertical`（或 `true`）让 Finder 和终端上下分屏，`horizontal` 左右分屏，`center` 保持 Finder 不变并在当前屏幕居中显示 3:2 的终端窗口（优先取可用高度的 80%）。不走终端时无效。 |
| `disabled` | `disabled=true` 将项目置灰，适合只读信息或暂不可用的操作。 |
| `primary` | `primary=true` 标记工具栏普通点击优先直接执行的一级动作。只有一个有效的一级 primary 才生效；⌥ 点击始终显示完整菜单。右键菜单忽略该标记。 |
| `notify` | `notify=false` 关闭该动作的失败通知，不关闭日志。例如后台命令非零退出时不弹通知，但仍可查 JSONL。它不控制 `main.sh` 构建失败或超时的提示。 |
| `sfimage` | 菜单项使用 SF Symbol，例如 `sfimage=doc.on.doc` 为双页复制图标；不加 `sf:` 前缀。 |
| `image` | 菜单项使用插件目录内的相对图片路径（如 `image=assets/copy.png`）或 Base64 图片。和 `sfimage` 同时填写时，可用的自定义图片优先。不同于元信息里的 `iconUrl` 和 `toolbarIcon`。 |

## 3.3、动态标题与参数的边界

- **标题与参数只用一个 ` | ` 分隔**（竖线两侧各一个 ASCII 空格）。即使在双引号内，解析器也会把这个序列视为分隔符。动态标题须保持单行；遇到换行或 ` | ` 时，只替换显示文本，例如用 `␊` 和 ` ｜ `，不要改动动作使用的原始值。标题本身若以 `--` 开头，也要先加固定文案等前缀，避免被当成层级。
- **双引号仅用于包住含空格的参数值**，如 `param0="hello world"`；协议不是 Shell，不支持用单引号包值，也没有反斜杠转义双引号的语法。不要把任意路径直接拼进菜单参数或 `bash -c` 的命令文本。
- **动作所需的数据按用途传递**：要用点击时的最新选区，就在动作中读取 `FW_CONTEXT_FILE`（第 6 节）；要操作菜单标题显示的那条路径，就在构建时把原值编码成单行 Base64，经 `paramN` 传入动作后再解码。不要从缩略标题反推原路径，也不要执行解码所得的文本。

提交插件前，用 `bash -n main.sh` 检查语法，并检查脚本标准输出：至少覆盖正常菜单、条件隐藏、含空格或特殊字符的动态路径。涉及子菜单或终端时，再在对应入口点一次，核对层级和动作。构建失败或超时可查看第 6 节的 JSONL 日志。

# 4、两种入口怎么用

**右键菜单**（`entries` 含 `contextMenu`）：在任意目录或选中文件后呼出 Finder 右键菜单即可看到菜单项，改完 `main.sh` 下次呼出即生效。按住 ⌥ 呼出时，`FW_OPTION_KEY=true`；脚本可据此保留默认菜单，或额外输出二级菜单。模板的 `Option Key Example` 展示了后者。

**工具栏按钮**（`entries` 含 `toolbar`），一次性配置三步：

1. 元信息写好 `entries: [toolbar]`，按需加 `toolbarIcon`。
2. 菜单栏「Finder 工具栏」→ 该插件 →「生成按钮…」，Finder 会选中生成的 `.app`（dev 版在 `~/Applications/FinderWand-Dev Toolbar/`）。
3. 按住 ⌘ 拖到 Finder 工具栏；首次点击需允许「控制访达」。移除时按住 ⌘ 拖出，并用菜单「移除按钮」清掉文件。

点击时宿主以 `FW_ENTRY=toolbar` 运行插件：普通点击优先直接执行唯一有效的一级 `primary=true` 项；未声明 primary 时，保持「只有一个可执行一级项才直接执行」的原规则。按住 ⌥ 点击则始终弹出完整菜单。改 `main.sh` 内容不需要重新生成按钮；改标题、图标或切换明暗模式时，宿主会原地重新生成按钮，路径不变。需要按入口分流时判断 `FW_ENTRY`；工具栏默认动作写在一级并加 `primary=true`，将其余操作放入同一输出以供 ⌥ 点击选择。

# 5、工具栏按钮图标规范

- 取值：`sf:<SF Symbol 名>`，或插件文件夹内的相对图片路径（禁止 `..` 与绝对路径）；不设或读取失败时用缺省符号 `wand.and.stars`。
- 格式：NSImage 可读的位图，**必须带透明通道**（PNG 最稳妥）；不支持靠白色背景表示留白。
- 内容：**只用不透明度参与渲染**，所有非透明像素会被统一替换成深色模式浅灰 / 浅色模式深灰，因此原图颜色、渐变、阴影、文字都会丢失，白色底会变成实心灰方块。建议单色轮廓/线条图形、透明背景、图形居中且四周留白约 15-20%。
- 尺寸：无硬限制，渲染时按原图比例等比缩放（最长边占方形画布 68%），并输出 16/32/64/128/256/512/1024 多尺寸 icns 与 Finder 自定义图标；建议正方形、边长 ≥512px（最好 1024px），线条折算到屏幕约 30px 高时约 3px 宽，与系统图标观感一致。
- 更新：改图片文件（mtime 变化）、改 `toolbarIcon` 或切换明暗模式后，宿主启动或外观切换时自动原地重生成；也可手动「重新生成按钮」。

菜单项图标是另一套：`image=` 支持插件内相对路径或 base64，固定缩放为 16pt（2x 输出 32px）、保留原色；`iconUrl` 用于菜单栏插件图标，同样 16pt 并加圆角。

# 6、运行环境与调试

- 结构化上下文：写在 `FW_CONTEXT_FILE` 指向的 JSON 文件里（`schema` / `phase` / `menuKind` / `target` / `selected` / `cwd` / `plugin` / `app` 等字段）。宿主**不注入位置参数**，位置参数留给插件自定义用途；工作目录已设为 `context.cwd`（`targetDir` → `windowDir` → home，绝不为空）。
- `FW_*` 便利视图（缺失或可空时为空串）：`FW_ENTRY`、`FW_PHASE`、`FW_MENU_KIND`、`FW_TARGET_PATH`、`FW_TARGET_DIR`、`FW_FIRST_PATH`、`FW_SELECTED_COUNT`、`FW_REQUEST_ID`、`FW_PLUGIN_ID` / `_VERSION` / `_DIR`、`FW_APP_VERSION` / `FW_APP_CHANNEL`、`FW_PLUGINS_DIR`、`FW_CONFIG_DIR`、`FW_LOG_PATH`、`FW_APPEARANCE`、`FW_OPTION_KEY`、`FW_WINDOW_DIR`。`FW_OPTION_KEY` 恒为 `true` 或 `false`，用于构建 Option 交互菜单；多选一律读 JSON 的 `selected` 数组。
- `main.sh` 里的 `fw_selected_paths()` 用 `jq -j '.selected[]? | . + "\u0000"'` 输出 NUL 分隔，bash 用 `while IFS= read -r -d ''` 逐项读入 `SELECTED` 数组，保证路径含换行 / 引号 / 中文时无损；无 jq 时回退 `python3`。开发自己的插件可直接复用该函数。
- 本地看输出：先 `printf '{"selected":["/tmp/a"]}' > /tmp/ctx.json`，再 `FW_ENTRY=toolbar FW_CONTEXT_FILE=/tmp/ctx.json ./main.sh`；确认一级 `Example: Open in Terminal` 带 `primary=true`，语法检查 `bash -n main.sh`。真实验证时，普通点击工具栏按钮应直接运行该项，按住 ⌥ 点击应出现完整菜单。
- 执行记录：`~/.config/FinderWand/logs/run-YYYY-MM-DD.001.jsonl`，每行一个 JSON 对象，1 MiB 分段、单条输出 16 KiB 截断、保留 7 天；可用 `jq -c` 逐行查看。元信息是否解析正确看菜单栏「已安装插件」。
- 完整规范：App 仓库 `README.md` 5.2~5.5、`DESIGN.md` 第 6 节。

# 7、工具栏 Option 点击调试

工具栏按钮由独立启动器 `.app` 响应 Finder 点击。按住 Option 时，启动器会把修饰键状态传给宿主，Finder 仍可能继续处理原始鼠标事件，导致菜单已经显示但当前 Finder 标签页被关闭。插件本身无法拦截这类事件。

宿主已通过全局 `CGEventTap` 配合 Finder AX 命中识别目标按钮，只吞掉命中 FinderWand 工具栏按钮的 Option `mouseDown` 和对应 `mouseUp`。插件开发者只需保证工具栏入口按协议输出菜单，不能在插件脚本里用 `osascript` 或 `System Events` 规避该问题。

调试前在「系统设置」中检查当前使用的 FinderWand 或 FinderWand-Dev。

1. 在「隐私与安全性」→「辅助功能」中允许对应 App，供工具栏 Option 点击识别及 Finder 原生重命名使用。
2. 在「隐私与安全性」→「输入监控」中允许对应 App，供工具栏 Option 点击拦截使用。
3. 在「隐私与安全性」→「自动化」中允许对应 App 控制「访达」及所选终端。首次调用时也可能由系统弹窗请求。
4. 在「通用」→「登录项与扩展」→「Finder 扩展」中启用对应扩展，供右键菜单使用。
5. 重启对应 App，然后以物理 Option 点击工具栏按钮验证。签名身份切换时需重新检查授权，后续使用同一证书和 Bundle ID 的构建可复用已有授权。
