#!/bin/zsh
# 从 CHANGELOG.md 取出指定版本的更新说明，输出为 Release 正文（Markdown）
# 用法：./scripts/release-notes.sh <版本号，如 1.4.0 | unreleased>
# 说明：
#   - 取「## x.y、v<版本号>（…）」到下一个「# 」或「## 」标题之间的内容；
#   - `unreleased` 取「# x、未发布」到下一个一级标题之间的内容，供 RC 预发布使用；
#   - 去掉小节标题里的编号（「### 2.1.1、新增」→「### 新增」）；
#   - 去掉正文首尾空行；找不到该版本时输出为空、退出码 0，不阻断发版。

set -euo pipefail

VERSION="${1:?用法: release-notes.sh <版本号 | unreleased>}"
ROOT="${0:A:h:h}"

awk -v requested="${VERSION}" -v ver="v${VERSION}" '
  /^#{1,2} / {
    if (found && requested == "unreleased" && $0 ~ /^# /) exit
    if (found && requested != "unreleased") exit
    if (requested == "unreleased" && $0 ~ /^# [0-9.]+、未发布/) { found = 1; next }
    if (requested != "unreleased" && $0 ~ /^## / && (index($0, ver "（") > 0 || $0 ~ ("、" ver "$"))) { found = 1; next }
  }
  found {
    sub(/^## [0-9.]+、/, "## ")
    sub(/^### [0-9.]+、/, "### ")
    lines[++n] = $0
  }
  END {
    first = 1; while (first <= n && lines[first] ~ /^[[:space:]]*$/) first++
    last = n; while (last >= first && lines[last] ~ /^[[:space:]]*$/) last--
    for (i = first; i <= last; i++) print lines[i]
  }
' "$ROOT/CHANGELOG.md"
