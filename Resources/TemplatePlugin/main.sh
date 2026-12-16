#!/bin/bash
# ---
# schema: 2
# id: TemplatePlugin
# title: 插件模板
# description: 在这里填写插件简介
# iconUrl: icon.png
# previewUrl: preview.png
# tags: [Template]
# version: 2.0.0
# author: AndyM129
# authorUrl: https://github.com/AndyM129
# minAppVersion: 2.0.0
# enabled: true
# ---
#
# ===== 快速上手（正式开发时可删掉以下注释）=====
# 1. 文件夹名即插件 id；main.sh 必须有可执行权限（chmod +x main.sh）。
#    schema 必须为 2（v1 插件会被宿主明确拒绝并提示升级），minAppVersion 建议 2.0.0。
# 2. 元信息：紧跟 shebang，用 # --- 包裹，每行 # key: value。
#    - enabled: false 时插件不加载，改 true 或删掉该行即启用。
#    - entries 决定入口：缺省 [contextMenu] 只出现在 Finder 右键菜单；
#      改成 [toolbar] 只做工具栏按钮；[contextMenu, toolbar] 两者都用。
#    - toolbarIcon 为工具栏按钮图标：sf:<SF Symbol 名> 或插件文件夹内相对图片路径。
#      图片须透明背景的单色形状（只用不透明度上色），建议正方形且不小于 512px。
#      工具栏插件还要在菜单栏「Finder 工具栏」→ 本插件 →「生成按钮…」，再按 ⌘ 拖入工具栏。
# 3. 运行环境（契约 v2）：结构化上下文写在 FW_CONTEXT_FILE 指向的 JSON 文件里，
#    宿主不注入位置参数、不提供有损的多路径环境变量；工作目录已设为 context.cwd。
#    常用标量见 FW_* 便利视图：FW_ENTRY / FW_PHASE / FW_MENU_KIND / FW_TARGET_PATH /
#    FW_TARGET_DIR / FW_FIRST_PATH / FW_SELECTED_COUNT / FW_PLUGIN_DIR / FW_APP_VERSION /
#    FW_APPEARANCE / FW_REQUEST_ID。多选一律读 JSON 的 selected 数组，见下方 fw_selected_paths。
# 4. 输出协议：每行一个菜单项，前导 -- 对表示层级（-- 二级、---- 三级），
#    --- 是分隔线；标题与参数用 " | " 分隔，写法见下方示例与 README.md。
#    只输出一个可执行项时工具栏按钮点击即执行，多个项则弹出菜单。
#    常用参数：bash= + paramN=（后台执行）、terminal=true|iterm|terminal（终端执行）、
#    split=true|vertical|horizontal（终端分屏）、href=（打开链接或目录）、
#    disabled=true（置灰）、notify=false（失败不通知）、sfimage= / image=（菜单项图标）。
# 5. 调试：先造一份上下文 JSON（例：printf '{"selected":["/tmp/a"]}' > /tmp/ctx.json），
#    再 FW_ENTRY=toolbar FW_CONTEXT_FILE=/tmp/ctx.json ./main.sh 看输出；bash -n main.sh 查语法。
#    执行记录见 ~/.config/FinderWand/logs/run-YYYY-MM-DD.001.jsonl（每行一个 JSON 对象）。
#    完整规范见 README.md 第 3、6 节与 App 仓库 DESIGN.md 第 6 节。
# ================================================

# ===== 契约 v2：无损读取 selected 数组（含换行 / 引号 / 中文路径）=====
# jq -j + "\u0000" 输出 NUL 分隔，bash 用 read -r -d '' 逐项读取；无 jq 时回退 python3。
fw_selected_paths() {
  [ -r "${FW_CONTEXT_FILE:-}" ] || return 0
  if [ -x /usr/bin/jq ]; then
    /usr/bin/jq -j '.selected[]? | . + "\u0000"' "$FW_CONTEXT_FILE" 2>/dev/null
  else
    /usr/bin/python3 -c 'import json, sys
for p in json.load(open(sys.argv[1])).get("selected", []):
    sys.stdout.buffer.write(p.encode("utf-8") + b"\0")' "$FW_CONTEXT_FILE" 2>/dev/null
  fi
}

SELECTED=()
while IFS= read -r -d '' p; do SELECTED+=("$p"); done < <(fw_selected_paths)

echo "我的插件 | sfimage=wand.and.stars"
echo "--当前目录: ${PWD} | disabled=true sfimage=folder"
echo "--已选 ${FW_SELECTED_COUNT:-0} 项 | disabled=true sfimage=checkmark.circle"
echo "--示例：后台执行 echo | bash=/bin/echo param0=hello sfimage=play.fill"
echo "--示例：打开主页 | href=https://github.com/AndyM129/FinderWand sfimage=safari"
echo "---"
echo "--示例：在终端打开 | terminal=true split=vertical"
echo "--示例：置灰（演示） | disabled=true"
