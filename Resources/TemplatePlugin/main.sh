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
# enabled: false
# entries: [contextMenu, toolbar]
# toolbarIcon: sf:wand.and.stars
# ---
# 开发规范见同目录 DEVELOPMENT.md

# NUL 分隔读取 selected（含换行 / 引号 / 中文路径无损）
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

# 动态标题只做显示替换，避免路径中的换行或竖线破坏菜单协议。
display_dir="${PWD//$'\n'/␊}"
display_dir="${display_dir//$'\r'/␍}"
display_dir="${display_dir//|/｜}"

printf '%s\n' 'My Plugin | sfimage=wand.and.stars'
printf '%s\n' "--Current Directory: ${display_dir} | disabled=true sfimage=folder"
printf '%s\n' "--Selected Items: ${FW_SELECTED_COUNT:-0} | disabled=true sfimage=checkmark.circle"
printf '%s\n' '--Example: Run echo in Background | bash=/bin/echo param0=hello sfimage=play.fill'
printf '%s\n' '--Example: Open Project Homepage | href=https://github.com/AndyM129/FinderWand sfimage=safari'
printf '%s\n' '--Example: Disabled Item | disabled=true'
printf '%s\n' '-----'
printf '%s\n' 'Example: Open in Terminal | terminal=true split=bottom splitSize=50% primary=true'

# Option 右键菜单可按需追加二级菜单；工具栏 Option 的完整菜单由宿主自动展开。
if [ "${FW_OPTION_KEY:-false}" = "true" ]; then
  printf '%s\n' 'Option Key Example | sfimage=option'
  printf '%s\n' '--Centered Terminal | terminal=true split=center'
fi
