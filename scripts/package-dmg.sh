#!/bin/zsh
# FinderWand 打包脚本：编译正式版（通用二进制）并生成 .dmg
# 用法：
#   CHANNEL=stable MARKETING_VERSION=0.1.0 ./scripts/package-dmg.sh
#   CHANNEL=beta ./scripts/package-dmg.sh
# 环境变量：
#   CHANNEL           stable | beta（默认 stable）
#   MARKETING_VERSION 版本号，如 0.1.0（为空则用 xcconfig 默认值）
#   FW_BUILD_TIMESTAMP 构建时间（默认北京时间，格式 yyyyMMddHHmmss）
# 产物：
#   .build/dist/FinderWand-<label>.dmg 及其 .sha256
#   正式版 label 形如 v0.1.0，测试版形如 v0.1.0-beta-<短哈希>-<时间戳>

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
ROOT="${SCRIPT_DIR:h}"
cd "$ROOT"

CHANNEL="${CHANNEL:-stable}"
if [[ "$CHANNEL" != stable && "$CHANNEL" != beta ]]; then
  print -u2 'CHANNEL 必须为 stable 或 beta。'
  exit 1
fi
MARKETING_VERSION="${MARKETING_VERSION:-}"

APP_NAME="FinderWand"
DERIVED_DATA="$ROOT/.build/DerivedData"
DIST="$ROOT/.build/dist"

# 选择 Xcode（未显式设置 DEVELOPER_DIR 时自动选择，规则见 select-xcode.sh）
source "$SCRIPT_DIR/select-xcode.sh"

GIT_SHA="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
TIMESTAMP="${FW_BUILD_TIMESTAMP:-$(TZ=Asia/Shanghai date +%Y%m%d%H%M%S)}"
if [[ ! "$TIMESTAMP" =~ '^[0-9]{14}$' ]]; then
  echo "构建时间必须是 14 位数字（yyyyMMddHHmmss）。" >&2
  exit 1
fi

echo "==> 渠道           = $CHANNEL"
echo "==> 版本号         = ${MARKETING_VERSION:-<xcconfig 默认>}"
echo "==> 构建号         = $TIMESTAMP"
echo "==> commit         = $GIT_SHA"

# 生成工程
xcodegen generate

# 组装 xcodebuild 版本与签名覆盖参数
# 使用固定 Apple Development 证书签名，保留主程序及扩展的签名身份。
# 让 Xcode 在构建期就为 App 与内嵌扩展签名并带上各自的 entitlements（扩展需 app-sandbox 才能被加载）。
BUILD_SETTINGS=(
  ARCHS="arm64 x86_64"
  ONLY_ACTIVE_ARCH=NO
  CODE_SIGN_IDENTITY="Apple Development: andy_m129@163.com (VRLXD5P3P7)"
  CODE_SIGN_STYLE=Manual
  DEVELOPMENT_TEAM=9X349G8KD4
  CODE_SIGNING_REQUIRED=YES
  CURRENT_PROJECT_VERSION="$TIMESTAMP"
)
if [[ -n "$MARKETING_VERSION" ]]; then
  BUILD_SETTINGS+=(MARKETING_VERSION="$MARKETING_VERSION")
fi

# 编译正式版（通用二进制）
rm -rf "$DERIVED_DATA/Build/Products/Release"
xcodebuild \
  -project FinderWand.xcodeproj \
  -scheme FinderWand \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  "${BUILD_SETTINGS[@]}" \
  build

APP="$DERIVED_DATA/Build/Products/Release/$APP_NAME.app"
PLIST="$APP/Contents/Info.plist"
SHORT_VER="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
if [[ -n "${LABEL:-}" ]]; then
  # 由调用方（如 CI）显式指定 label，保证 dmg 命名、App 元信息与 Release tag 一致
  LABEL="$LABEL"
elif [[ "$CHANNEL" == "beta" ]]; then
  LABEL="v${SHORT_VER}-beta-${GIT_SHA}-${TIMESTAMP}"
else
  LABEL="v${SHORT_VER}"
fi

# 注入构建渠道与元信息，供 App 内版本显示（M2 使用）
EXPECTED_LABEL="v$SHORT_VER"
if [[ "$CHANNEL" == beta ]]; then
  EXPECTED_LABEL="v$SHORT_VER-beta-$GIT_SHA-$TIMESTAMP"
fi
if [[ "$LABEL" != "$EXPECTED_LABEL" || ! "$SHORT_VER" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
  print -u2 "发布标签 $LABEL、渠道 $CHANNEL 与版本 $SHORT_VER 不一致。"
  exit 1
fi
plutil -replace FWBuildChannel -string "$CHANNEL" "$PLIST"
plutil -replace FWGitCommit -string "$GIT_SHA" "$PLIST"
plutil -replace FWBuildTimestamp -string "$TIMESTAMP" "$PLIST"
plutil -replace FWReleaseTag -string "$LABEL" "$PLIST"

verify_metadata() {
  local field="$1" expected="$2" actual
  actual="$(plutil -extract "$field" raw "$PLIST")"
  if [[ "$actual" != "$expected" ]]; then
    print -u2 "发布元信息 $field 不匹配，预期 $expected，实际 $actual。"
    return 1
  fi
}

verify_metadata FWBuildChannel "$CHANNEL"
verify_metadata FWGitCommit "$GIT_SHA"
verify_metadata FWBuildTimestamp "$TIMESTAMP"
verify_metadata FWReleaseTag "$LABEL"

# 公钥与 HTTPS 更新清单地址必须同时配置。私钥只用于签署发布产物。
if [[ -n "${FW_SPARKLE_FEED_URL:-}" || -n "${FW_SPARKLE_PUBLIC_KEY:-}" ]]; then
  if [[ "${FW_SPARKLE_FEED_URL:-}" != https://?* || ! "${FW_SPARKLE_PUBLIC_KEY:-}" =~ '^[A-Za-z0-9+/]{43}=$' ]]; then
    print -u2 'Sparkle 需要 HTTPS 更新清单地址和有效的 EdDSA 公钥。'
    exit 1
  fi
  plutil -replace SUFeedURL -string "$FW_SPARKLE_FEED_URL" "$PLIST"
  plutil -replace SUPublicEDKey -string "$FW_SPARKLE_PUBLIC_KEY" "$PLIST"
  plutil -replace SUEnableAutomaticChecks -bool NO "$PLIST"
  # 显示 Sparkle 的自动安装选项，默认由用户自行勾选。
  plutil -replace SUAllowsAutomaticUpdates -bool YES "$PLIST"
  plutil -replace SUAutomaticallyUpdate -bool NO "$PLIST"
  plutil -replace SUAllowsPackageUpdates -bool NO "$PLIST"
  plutil -replace SUVerifyUpdateBeforeExtraction -bool YES "$PLIST"
  plutil -replace SUAllowsKeyRotationBeforeExtraction -bool NO "$PLIST"
fi

# 修改了 App 顶层 Info.plist 后需重新签名。
# 从内到外签名（禁止 --deep）：
#   1. 先重签内嵌扩展，并显式带上其 entitlements（含 app-sandbox），
#      否则扩展缺少沙箱权限会被系统拒绝加载（右键无任何菜单）。
#   2. 再签外层 App。
APPEX="$APP/Contents/PlugIns/FinderWandSync.appex"
EXT_ENTITLEMENTS="$ROOT/FinderSyncExtension/FinderWandSync.entitlements"
codesign --force --sign "Apple Development: andy_m129@163.com (VRLXD5P3P7)" --timestamp=none --entitlements "$EXT_ENTITLEMENTS" "$APPEX"
codesign --force --sign "Apple Development: andy_m129@163.com (VRLXD5P3P7)" --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"

# 组装 dmg 内容：App + 指向 /Applications 的软链 + 「已阻止打开」的修复说明
STAGING="$DIST/staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
GUIDE_NAME="如果提示已阻止打开.txt"
cp "$ROOT/Resources/$GUIDE_NAME" "$STAGING/$GUIDE_NAME"

# 卷图标：复用 App 编译产出的 AppIcon.icns，保证 dmg 图标与 App 图标一致
VOL_ICON_SRC="$APP/Contents/Resources/AppIcon.icns"
if [[ -f "$VOL_ICON_SRC" ]]; then
  cp "$VOL_ICON_SRC" "$STAGING/.VolumeIcon.icns"
else
  echo "警告: 未找到 $VOL_ICON_SRC，dmg 卷图标将使用默认图标"
fi

# 背景图：合成 HiDPI TIFF（@1x + @2x），避免在 Retina 屏上被按 1x 缩小、只占窗口一角。
# 来源优先级：
#   1) finderwand-dmg-bg@2x.png（@2x，权威源）：由它下采样得到 @1x，窗口点数 = @2x 尺寸 / 2。
#   2) finderwand-dmg-bg.png（@1x）：视为窗口点数尺寸，放大 2 倍得到 @2x。
BG_SRC="$ROOT/Resources/finderwand-dmg-bg.png"
BG_SRC_2X="$ROOT/Resources/finderwand-dmg-bg@2x.png"
HAS_BG=0
BG_FINDER_REF=""
BG_W=""
BG_H=""
BG_1X_FILE="$DIST/bg_1x.png"
BG_2X_FILE="$DIST/bg_2x.png"

if [[ -f "$BG_SRC_2X" ]]; then
  # 以 @2x 为权威源：窗口点数 = @2x / 2，@1x 由下采样生成
  SRC2X_W="$(sips -g pixelWidth "$BG_SRC_2X" 2>/dev/null | awk '/pixelWidth/{print $2}')"
  SRC2X_H="$(sips -g pixelHeight "$BG_SRC_2X" 2>/dev/null | awk '/pixelHeight/{print $2}')"
  BG_W=$(( ${SRC2X_W:-1280} / 2 ))
  BG_H=$(( ${SRC2X_H:-800} / 2 ))
  cp "$BG_SRC_2X" "$BG_2X_FILE"
  sips -z "$BG_H" "$BG_W" "$BG_SRC_2X" --out "$BG_1X_FILE" >/dev/null 2>&1
elif [[ -f "$BG_SRC" ]]; then
  # 以 @1x 为源：窗口点数 = @1x 尺寸，@2x 由放大生成
  BG_W="$(sips -g pixelWidth "$BG_SRC" 2>/dev/null | awk '/pixelWidth/{print $2}')"
  BG_H="$(sips -g pixelHeight "$BG_SRC" 2>/dev/null | awk '/pixelHeight/{print $2}')"
  BG_W="${BG_W:-640}"
  BG_H="${BG_H:-400}"
  cp "$BG_SRC" "$BG_1X_FILE"
  sips -z "$(( BG_H * 2 ))" "$(( BG_W * 2 ))" "$BG_SRC" --out "$BG_2X_FILE" >/dev/null 2>&1
fi

if [[ -f "$BG_1X_FILE" && -f "$BG_2X_FILE" ]]; then
  mkdir -p "$STAGING/.background"
  if tiffutil -cathidpicheck "$BG_1X_FILE" "$BG_2X_FILE" -out "$STAGING/.background/bg.tiff" >/dev/null 2>&1; then
    BG_FINDER_REF=".background:bg.tiff"
  else
    echo "警告: 合成 HiDPI 背景失败，回退为普通 PNG（Retina 上可能偏小）"
    cp "$BG_1X_FILE" "$STAGING/.background/bg.png"
    BG_FINDER_REF=".background:bg.png"
  fi
  HAS_BG=1
else
  echo "警告: 未找到背景图（finderwand-dmg-bg@2x.png 或 finderwand-dmg-bg.png），dmg 将不设置背景"
fi
rm -f "$BG_1X_FILE" "$BG_2X_FILE"

mkdir -p "$DIST"
DMG="$DIST/FinderWand-${LABEL}.dmg"
rm -f "$DMG"

# 先做可读写 dmg，挂载后设置卷图标与窗口布局，再转成压缩只读 dmg
RW_DMG="$DIST/rw-${LABEL}.dmg"
rm -f "$RW_DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -fs HFS+ -format UDRW -ov "$RW_DMG"

MOUNT_DIR="/Volumes/$APP_NAME"
hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || true
hdiutil attach "$RW_DMG" -mountpoint "$MOUNT_DIR" -nobrowse -noverify -noautoopen

# 设置卷图标属性（需要 SetFile；失败不阻断打包）
if [[ -f "$MOUNT_DIR/.VolumeIcon.icns" ]]; then
  xcrun SetFile -a C "$MOUNT_DIR" 2>/dev/null || echo "警告: 设置卷图标属性失败（SetFile）"
fi

# 通过 Finder 设置窗口大小、背景图与图标位置（依赖 GUI 会话，失败不阻断打包）
if [[ "$HAS_BG" == "1" ]]; then
  BG_W="${BG_W:-640}"
  BG_H="${BG_H:-400}"

  APP_X=$(( BG_W * 10 / 100 ))
  APP_Y=$(( BG_H * 10 / 100 ))
  ALIAS_X=$(( BG_W * 40 / 100 ))
  ALIAS_Y=$(( BG_H * 10 / 100 ))
  GUIDE_X=$APP_X
  GUIDE_Y=$(( BG_H * 60 / 100 ))
  WIN_R=$(( 100 + BG_W ))
  WIN_B=$(( 100 + BG_H ))

  osascript <<EOF 2>/dev/null || echo "警告: Finder 窗口布局设置失败（可能无 GUI 会话）"
tell application "Finder"
  tell disk "$APP_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {100, 100, $WIN_R, $WIN_B}
    set theViewOptions to the icon view options of container window
    set arrangement of theViewOptions to not arranged
    set icon size of theViewOptions to 128
    set background picture of theViewOptions to file "$BG_FINDER_REF"
    set position of item "$APP_NAME.app" of container window to {$APP_X, $APP_Y}
    set position of item "Applications" of container window to {$ALIAS_X, $ALIAS_Y}
    set position of item "$GUIDE_NAME" of container window to {$GUIDE_X, $GUIDE_Y}
    -- 显示隐藏文件时，把背景图等隐藏项挪到窗口外，避免挡住说明文件
    repeat with hiddenName in {".background", ".VolumeIcon.icns", ".fseventsd"}
      try
        set position of item hiddenName of container window to {$(( BG_W + 200 )), $(( BG_H + 200 ))}
      end try
    end repeat
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
fi

sync
hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true

# 转成压缩只读 dmg
hdiutil convert "$RW_DMG" -format UDZO -o "$DMG"
rm -f "$RW_DMG"
# 校验文件只写产物文件名，下载到任意目录后都可直接执行 `shasum -a 256 -c`。
(cd "$DIST" && shasum -a 256 "${DMG:t}" > "${DMG:t}.sha256")

rm -rf "$STAGING"

ARCHITECTURES="$(lipo -archs "$APP/Contents/MacOS/$APP_NAME")"
if [[ " $ARCHITECTURES " != *" arm64 "* || " $ARCHITECTURES " != *" x86_64 "* ]]; then
  print -u2 "安装包缺少通用架构：$ARCHITECTURES"
  exit 1
fi
hdiutil verify "$DMG" >/dev/null
(cd "$DIST" && shasum -a 256 -c "${DMG:t}.sha256")
echo "==> 打包完成: $DMG"
echo "==> 发布校验通过 | commit=$GIT_SHA | channel=$CHANNEL | tag=$LABEL | arch=$ARCHITECTURES | 签名、DMG、SHA-256 已验证"
