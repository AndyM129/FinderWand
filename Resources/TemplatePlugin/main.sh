#!/bin/bash
# ---
# schema: 1
# id: TemplatePlugin
# title: 插件模板
# description: 在这里填写插件简介
# iconUrl: icon.png
# previewUrl: preview.png
# tags: [Template]
# version: 1.0.0
# author: AndyM129
# authorUrl: https://github.com/AndyM129
# minAppVersion: 1.0.0
# enabled: true
# ---
#
# ===== 快速上手（正式开发时可删掉以下注释）=====
# 1. 文件夹名即插件 id；main.sh 必须有可执行权限（chmod +x main.sh）。
# 2. 元信息：紧跟 shebang，用 # --- 包裹，每行 # key: value。
#    - enabled: false 时插件不加载，改 true 或删掉该行即启用。
#    - entries 决定入口：缺省 [contextMenu] 只出现在 Finder 右键菜单；
#      改成 [toolbar] 只做工具栏按钮；[contextMenu, toolbar] 两者都用。
#    - toolbarIcon 为工具栏按钮图标：sf:<SF Symbol 名> 或插件文件夹内相对图片路径。
#      图片须透明背景的单色形状（只用不透明度上色），建议正方形且不小于 512px。
#      工具栏插件还要在菜单栏「Finder 工具栏」→ 本插件 →「生成按钮…」，再按 ⌘ 拖入工具栏。
# 3. 运行环境：$1 是当前目录，$2.. 是选中项；
#    环境变量 FW_CURRENT_DIR / FW_SELECTED_PATHS / FW_PLUGIN_DIR / FW_ENTRY，
#    其中 FW_ENTRY 为 contextMenu 或 toolbar，可用它按入口输出不同菜单。
# 4. 输出协议：每行一个菜单项，前导 -- 对表示层级（-- 二级、---- 三级），
#    --- 是分隔线；标题与参数用 " | " 分隔，写法见下方示例与 README.md。
#    只输出一个可执行项时工具栏按钮点击即执行，多个项则弹出菜单。
#    常用参数：bash= + paramN=（后台执行）、terminal=true|iterm|terminal（终端执行）、
#    split=true|vertical|horizontal（终端分屏）、href=（打开链接或目录）、
#    disabled=true（置灰）、notify=false（失败不通知）、sfimage= / image=（菜单项图标）。
# 5. 调试：FW_ENTRY=toolbar ./main.sh ~/Downloads 直接看输出；
#    执行记录见 ~/.config/FinderWand/run.log；完整规范见 README.md 5.2~5.5 与 DESIGN.md。
# ================================================

echo "我的插件 | sfimage=wand.and.stars"
echo "--示例：后台执行 echo | bash=/bin/echo param0=hello sfimage=play.fill"
echo "--示例：打开主页 | href=https://github.com/AndyM129/FinderWand sfimage=safari"
echo "---"
echo "--示例：在终端打开 | terminal=true split=vertical"
echo "--示例：置灰（演示） | disabled=true"
