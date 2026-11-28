#!/bin/bash
# make-dmg.sh — 把 dist/RemoKey.app 组装成 DMG。
#
# 默认（--distribution 链路）：只接受通过 REMOKEY_TEAM_ID 指定团队的 Developer ID Application 正式签名，并签名 DMG。
# --anonymous：匿名开源构建，校验 App 为纯 ad-hoc（无团队 ID / 无证书），产出未签名外层 DMG。
# --unsigned：仅用于 CI／开发预览，产物名带 -unsigned，不得对外分发。

set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID="${REMOKEY_TEAM_ID:-}"
DIST="dist"
APP="$DIST/RemoKey.app"
VOL_NAME="RemoKey"
MODE="distribution"

case "${1:-}" in
    "") ;;
    --anonymous) MODE="anonymous" ;;
    --unsigned) MODE="unsigned" ;;
    *) echo "用法：$0 [--anonymous|--unsigned]" >&2; exit 2 ;;
esac
[ "$#" -le 1 ] || { echo "用法：$0 [--anonymous|--unsigned]" >&2; exit 2; }

if [ "$MODE" = "distribution" ] && [[ ! "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then
    echo "❌ 缺少或无效的 REMOKEY_TEAM_ID（需为 10 位大写字母或数字）。" >&2
    echo "   用法：REMOKEY_TEAM_ID=<YOUR_TEAM_ID> $0" >&2
    exit 1
fi

[ -d "$APP" ] || { echo "❌ 找不到 ${APP}，先运行 scripts/package.sh。" >&2; exit 1; }

if [ "$MODE" = "distribution" ]; then
    codesign --verify --deep --strict --verbose=2 "$APP" >/dev/null
    SIGNATURE_DETAILS="$(codesign -d --verbose=4 "$APP" 2>&1)"
    echo "$SIGNATURE_DETAILS" | grep -q '^Authority=Developer ID Application:' \
        || { echo "❌ 正式 DMG 只接受 Developer ID Application 签名。" >&2; exit 1; }
    echo "$SIGNATURE_DETAILS" | grep -q "^TeamIdentifier=${TEAM_ID}$" \
        || { echo "❌ App 签名团队不是 $TEAM_ID。" >&2; exit 1; }
    echo "$SIGNATURE_DETAILS" | grep -q '^Runtime Version=' \
        || { echo "❌ App 未启用 Hardened Runtime。" >&2; exit 1; }
    echo "$SIGNATURE_DETAILS" | grep -q '^Timestamp=' \
        || { echo "❌ App 缺少安全时间戳。" >&2; exit 1; }
elif [ "$MODE" = "anonymous" ]; then
    codesign --verify --deep --strict --verbose=2 "$APP" >/dev/null
    SIGNATURE_DETAILS="$(codesign -d --verbose=4 "$APP" 2>&1)"
    echo "$SIGNATURE_DETAILS" | grep -q '^Signature=adhoc$' \
        || { echo "❌ 匿名 DMG 要求 App 为 ad-hoc 签名。" >&2; exit 1; }
    echo "$SIGNATURE_DETAILS" | grep -q '^TeamIdentifier=not set$' \
        || { echo "❌ 匿名 App 不得包含 TeamIdentifier。" >&2; exit 1; }
    ! echo "$SIGNATURE_DETAILS" | grep -q '^Authority=' \
        || { echo "❌ 匿名 App 不得包含证书身份 Authority。" >&2; exit 1; }
    ! echo "$SIGNATURE_DETAILS" | grep -q '^Runtime Version=' \
        || { echo "❌ 匿名 ad-hoc App 不得启用 Hardened Runtime。" >&2; exit 1; }
else
    echo "⚠️  --unsigned：跳过正式签名校验，产物仅供开发预览，切勿分发。"
fi

SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info-app.plist)"
SUFFIX=""
[ "$MODE" = "unsigned" ] && SUFFIX="-unsigned"
DMG="$DIST/RemoKey-$SHORT_VERSION$SUFFIX.dmg"

echo "-- 版本: $SHORT_VERSION"
echo "-- 目标: $DMG"

STAGE="$(mktemp -d)"
HYBRID_DIR="$(mktemp -d)"
HYBRID_MNT=""
cleanup_dmg() {
    [ -z "$HYBRID_MNT" ] || hdiutil detach "$HYBRID_MNT" >/dev/null 2>&1 || true
    rm -rf "$STAGE" "$HYBRID_DIR"
}
trap cleanup_dmg EXIT

ditto --norsrc --noextattr "$APP" "$STAGE/RemoKey.app"
[ -f "LICENSE" ] || { echo "❌ 缺少根目录 LICENSE 文件。" >&2; exit 1; }
ditto --norsrc --noextattr LICENSE "$STAGE/LICENSE.txt"
ln -s /Applications "$STAGE/Applications"

if [ "$MODE" = "anonymous" ]; then
cat > "$STAGE/README.txt" <<'TXT'
遥键 RemoKey 安装说明（匿名开源构建）
====================================

1. 把 RemoKey.app 拖到本窗口里的「Applications」文件夹。
2. 本安装包采用纯本地 ad-hoc 签名（不含实名 Developer ID 证书或 Apple 公证），
   外层 DMG 容器未签名。首次打开时如 macOS 提示未验证开发者：
   - 推荐（图形界面）：点击弹窗「完成」，前往「系统设置 -> 隐私与安全性」，
     滑到底部点击「仍要打开」。
   - 备选（终端，请先对照 Release 中的 SHA256SUMS.txt 校验哈希）：
     xattr -d com.apple.quarantine /Applications/RemoKey.app
3. 打开后按向导授予「蓝牙」「输入监控」「辅助功能」三项权限。

语音打字需要额外安装 BlackHole 2ch 虚拟声卡与兼容输入法，详见项目 README。

项目主页：https://github.com/maydaychen/remokey-macos
TXT
else
cat > "$STAGE/README.txt" <<'TXT'
遥键 RemoKey 安装说明
==================

1. 把 RemoKey.app 拖到本窗口里的「Applications」文件夹。
2. 在「应用程序」中双击 RemoKey.app 启动。
3. 按 App 的向导授予「蓝牙」「输入监控」「辅助功能」三项权限。

正式发布前，开发者必须完成 Apple Developer ID 签名、公证与票据附加。如系统提示
无法验证开发者，请不要绕过 Gatekeeper，并到项目 Releases 页面重新下载安装包。

语音打字需要额外安装 BlackHole 2ch 虚拟声卡与兼容输入法，详见项目 README。

项目主页：https://github.com/maydaychen/remokey-macos
TXT
fi

rm -f "$DMG"
if [ "$MODE" = "distribution" ]; then
    hdiutil create \
        -volname "$VOL_NAME" \
        -srcfolder "$STAGE" \
        -fs HFS+ \
        -format UDZO \
        -ov \
        "$DMG" >/dev/null
    SIGNING_IDENTITY="$(echo "$SIGNATURE_DETAILS" | sed -n 's/^Authority=Developer ID Application:/Developer ID Application:/p' | head -1)"
    codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$DMG"
    codesign --verify --strict --verbose=2 "$DMG"
else
    hdiutil makehybrid \
        -hfs \
        -hfs-volume-name "$VOL_NAME" \
        -o "$HYBRID_DIR/RemoKey-hybrid" \
        "$STAGE" >/dev/null
    hdiutil convert \
        "$HYBRID_DIR/RemoKey-hybrid.dmg" \
        -format UDRW \
        -o "$HYBRID_DIR/RemoKey-rw.dmg" >/dev/null
    HYBRID_ATTACH="$(hdiutil attach "$HYBRID_DIR/RemoKey-rw.dmg" -nobrowse)"
    HYBRID_MNT="$(echo "$HYBRID_ATTACH" | grep -o '/Volumes/.*' | head -1)"
    find "$HYBRID_MNT" ! -type l -exec xattr -d com.apple.FinderInfo {} + 2>/dev/null || true
    hdiutil detach "$HYBRID_MNT" >/dev/null
    HYBRID_MNT=""
    hdiutil convert \
        "$HYBRID_DIR/RemoKey-rw.dmg" \
        -format UDZO \
        -o "$DMG" >/dev/null
fi

echo "✅ 完成: $DMG"
if [ "$MODE" = "distribution" ]; then
    echo "➡️  下一步：NOTARY_PROFILE=<钥匙串配置名> ./scripts/notarize.sh"
elif [ "$MODE" = "anonymous" ]; then
    echo "➡️  下一步：./scripts/package-lint.sh --anonymous"
fi
