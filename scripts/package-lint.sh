#!/bin/bash
# package-lint.sh — 验收 RemoKey 分发产物。
#
# 默认：验收 Developer ID 签名并已公证的正式分发产物（需设置 REMOKEY_TEAM_ID）。
# --anonymous：验收匿名开源构建（纯 ad-hoc 签名、无团队 ID / 无证书、外层 DMG 未签名、零个人路径）。

set -euo pipefail
cd "$(dirname "$0")/.."

MODE="distribution"
case "${1:-}" in
    "") ;;
    --anonymous) MODE="anonymous" ;;
    *) echo "用法：$0 [--anonymous]" >&2; exit 2 ;;
esac
[ "$#" -le 1 ] || { echo "用法：$0 [--anonymous]" >&2; exit 2; }

TEAM_ID="${REMOKEY_TEAM_ID:-}"
if [ "$MODE" = "distribution" ] && [[ ! "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then
    echo "❌ 缺少或无效的 REMOKEY_TEAM_ID（需为 10 位大写字母或数字）。" >&2
    echo "   用法：REMOKEY_TEAM_ID=<YOUR_TEAM_ID> ./scripts/package-lint.sh" >&2
    exit 1
fi
APP="dist/RemoKey.app"
SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info-app.plist)"
BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Resources/Info-app.plist)"
ZIP="dist/RemoKey-$SHORT_VERSION.zip"
DMG="dist/RemoKey-$SHORT_VERSION.dmg"
FAIL=0

pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1" >&2; FAIL=1; }

[ -d "$APP" ] || { echo "❌ 找不到 $APP，请先完成打包。" >&2; exit 1; }
[ -f "$ZIP" ] || { echo "❌ 找不到 $ZIP，请先完成打包。" >&2; exit 1; }
[ -f "$DMG" ] || { echo "❌ 找不到 $DMG，请先完成打包。" >&2; exit 1; }

if codesign --verify --deep --strict --verbose=2 "$APP" 2>/dev/null; then
    pass "codesign 严格验签"
else
    fail "codesign 严格验签"
fi

if [ "$MODE" = "distribution" ]; then
    if codesign --verify --strict "$DMG" 2>/dev/null; then
        pass "DMG 严格验签"
    else
        fail "DMG 缺少有效签名"
    fi
    DMG_DETAILS="$(codesign -d --verbose=4 "$DMG" 2>&1 || true)"
    echo "$DMG_DETAILS" | grep -q '^Authority=Developer ID Application:' \
        && pass "DMG Developer ID Application 身份" || fail "DMG 签名身份错误"
    echo "$DMG_DETAILS" | grep -q "^TeamIdentifier=${TEAM_ID}$" \
        && pass "DMG 签名团队 $TEAM_ID" || fail "DMG 签名团队错误"
    echo "$DMG_DETAILS" | grep -q '^Timestamp=' \
        && pass "DMG 安全时间戳" || fail "DMG 缺少安全时间戳"
else
    if ! codesign -d "$DMG" >/dev/null 2>&1; then
        pass "外层 DMG 容器未签名"
    else
        fail "匿名外层 DMG 不应带有签名"
    fi
fi

if lipo "$APP/Contents/MacOS/miremote" -verify_arch arm64 2>/dev/null \
    && lipo "$APP/Contents/MacOS/miremote" -verify_arch x86_64 2>/dev/null; then
    pass "Universal 架构 arm64 与 x86_64"
else
    fail "缺少 arm64 或 x86_64 架构"
fi
DETAILS="$(codesign -d --verbose=4 "$APP" 2>&1)"
if [ "$MODE" = "distribution" ]; then
    echo "$DETAILS" | grep -q '^Authority=Developer ID Application:' \
        && pass "Developer ID Application 身份" || fail "签名身份不是 Developer ID Application"
    echo "$DETAILS" | grep -q "^TeamIdentifier=${TEAM_ID}$" \
        && pass "签名团队 $TEAM_ID" || fail "签名团队不是 $TEAM_ID"
    echo "$DETAILS" | grep -q '^Runtime Version=' \
        && pass "Hardened Runtime" || fail "缺少 Hardened Runtime"
    echo "$DETAILS" | grep -q '^Timestamp=' \
        && pass "安全时间戳" || fail "缺少安全时间戳"
else
    echo "$DETAILS" | grep -q '^Signature=adhoc$' \
        && pass "ad-hoc 匿名签名" || fail "App 签名不是 ad-hoc"
    echo "$DETAILS" | grep -q '^TeamIdentifier=not set$' \
        && pass "无 TeamIdentifier" || fail "App 不得包含 TeamIdentifier"
    ! echo "$DETAILS" | grep -q '^Authority=' \
        && pass "无实名证书 Authority" || fail "App 不得包含实名证书 Authority"
    ! echo "$DETAILS" | grep -q '^Runtime Version=' \
        && pass "未启用 Hardened Runtime" || fail "匿名 ad-hoc App 不得启用 Hardened Runtime"
fi

PLIST="$APP/Contents/Info.plist"
if plutil -lint "$PLIST" >/dev/null 2>&1; then
    pass "Info.plist 格式"
else
    fail "Info.plist 格式"
fi
BID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST" 2>/dev/null || true)"
[ "$BID" = "com.remokey.controller" ] \
    && pass "Bundle ID 为 com.remokey.controller" || fail "Bundle ID 漂移：${BID:-<空>}"
APP_SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST" 2>/dev/null || true)"
[ "$APP_SHORT_VERSION" = "$SHORT_VERSION" ] \
    && pass "版本号为 $SHORT_VERSION" || fail "版本号漂移：${APP_SHORT_VERSION:-<空>}"
APP_BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST" 2>/dev/null || true)"
[ "$APP_BUILD_VERSION" = "$BUILD_VERSION" ] \
    && pass "build 为 $BUILD_VERSION" || fail "build 漂移：${APP_BUILD_VERSION:-<空>}"

if [ "$MODE" = "distribution" ]; then
    if xcrun stapler validate "$APP" >/dev/null 2>&1; then
        pass "App 公证票据"
    else
        fail "App 缺少有效公证票据"
    fi
    if xcrun stapler validate "$DMG" >/dev/null 2>&1; then
        pass "DMG 公证票据"
    else
        fail "DMG 缺少有效公证票据"
    fi

    if spctl --assess --type execute --verbose=2 "$APP" >/dev/null 2>&1; then
        pass "Gatekeeper 接受 App"
    else
        fail "Gatekeeper 拒绝 App"
    fi
    if spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG" >/dev/null 2>&1; then
        pass "Gatekeeper 接受 DMG"
    else
        fail "Gatekeeper 拒绝 DMG"
    fi
else
    if python3 - "$APP" <<'PY'
import os, re, stat, struct, sys
from pathlib import Path

root = Path(sys.argv[1]).resolve(strict=True)
repo_root = Path.cwd().resolve()
THIN = {b"\xce\xfa\xed\xfe": ("<", False), b"\xcf\xfa\xed\xfe": ("<", True),
        b"\xfe\xed\xfa\xce": (">", False), b"\xfe\xed\xfa\xcf": (">", True)}
FAT = {b"\xca\xfe\xba\xbe": (">", False), b"\xbe\xba\xfe\xca": ("<", False),
       b"\xca\xfe\xba\xbf": (">", True), b"\xbf\xba\xfe\xca": ("<", True)}
path_tokens = ["/Users/", "/var/folders/", str(repo_root)]
path_pats = [re.compile(re.escape(t.encode(enc))) for t in path_tokens for enc in ("utf-8", "utf-16-le", "utf-16-be")]

def check_macho(data):
    if data[:4] not in THIN and data[:4] not in FAT:
        return 0
    bad = 0
    def scan(base, size):
        nonlocal bad
        magic = data[base:base+4]
        e, is64 = THIN[magic]
        hdr = 32 if is64 else 28
        ncmds, scmds = struct.unpack_from(e + "II", data, base + 16)
        pos = base + hdr
        for _ in range(ncmds):
            cmd, cmdsz = struct.unpack_from(e + "II", data, pos)
            if cmd in (0x1, 0x19):
                seg_sz, sect_sz, cnt_off = (72, 80, 64) if cmd == 0x19 else (56, 68, 48)
                nsects = struct.unpack_from(e + "I", data, pos + cnt_off)[0]
                if data[pos+8:pos+24].rstrip(b"\0") == b"__DWARF":
                    bad += 1
                for idx in range(nsects):
                    sp = pos + seg_sz + idx * sect_sz
                    if data[sp+16:sp+32].rstrip(b"\0") == b"__DWARF":
                        bad += 1
            elif cmd == 0x2:
                soff, scnt, _, _ = struct.unpack_from(e + "IIII", data, pos + 8)
                esz = 16 if is64 else 12
                for idx in range(scnt):
                    if data[base + soff + idx * esz + 4] in (0x64, 0x66):
                        bad += 1
            pos += cmdsz
    if data[:4] in THIN:
        scan(0, len(data))
    else:
        e, fat64 = FAT[data[:4]]
        cnt = struct.unpack_from(e + "I", data, 4)[0]
        esz = 32 if fat64 else 20
        for idx in range(cnt):
            off, sz = struct.unpack_from(e + ("QQ" if fat64 else "II"), data, 8 + idx * esz + 8)
            scan(off, sz)
    return bad

issues = 0
for dirpath, dirs, files in os.walk(root, followlinks=False):
    dp = Path(dirpath)
    for name in dirs + files:
        p = dp / name
        if p.suffix.lower() == ".dsym" or p.is_symlink():
            issues += 1
    for name in files:
        p = dp / name
        if p.is_symlink():
            continue
        data = p.read_bytes()
        for pat in path_pats:
            if pat.search(data):
                issues += 1
        issues += check_macho(data)
sys.exit(1 if issues else 0)
PY
    then
        pass "App 二进制与包体隐私审计（零路径／零调试段）"
    else
        fail "App 二进制与包体隐私审计存在命中"
    fi

    if [ -f "$APP/Contents/Resources/LICENSE" ] \
        && grep -q "MiRemote contributors" "$APP/Contents/Resources/LICENSE" \
        && grep -q "MIT License" "$APP/Contents/Resources/LICENSE"; then
        pass "App 内附完整 MIT LICENSE（含上游声明）"
    else
        fail "App 缺少完整 LICENSE 或上游 MIT 版权声明"
    fi

    if python3 - "$ZIP" <<'PY'
import struct, sys, zipfile
from pathlib import Path

zp = Path(sys.argv[1])
raw = zp.read_bytes()
if b"com.apple.provenance" in raw:
    print("found com.apple.provenance bytes in zip", file=sys.stderr)
    sys.exit(1)

with zipfile.ZipFile(zp, "r") as zf:
    infos = zf.infolist()
    if not infos:
        sys.exit(1)
    has_exec = False
    for zi in infos:
        name = zi.filename
        if "__MACOSX" in name or "/._" in name or name.startswith("._"):
            print("found AppleDouble entry:", name, file=sys.stderr)
            sys.exit(1)
        if zi.extra:
            print("unexpected extra metadata in central dir:", name, file=sys.stderr)
            sys.exit(1)
        # Inspect local file header extra length and raw header at zi.header_offset
        off = zi.header_offset
        if raw[off:off+4] != b"PK\x03\x04":
            print("bad local header:", name, file=sys.stderr)
            sys.exit(1)
        fn_len, ex_len = struct.unpack_from("<HH", raw, off + 26)
        if ex_len:
            ex = raw[off + 30 + fn_len : off + 30 + fn_len + ex_len]
            pos = 0
            while pos + 4 <= len(ex):
                tag, ln = struct.unpack_from("<HH", ex, pos)
                if tag in (0x7875, 0x5855, 0x5455, 0x000D):
                    print(f"forbidden uid/timestamp extra tag {hex(tag)} in {name}", file=sys.stderr)
                    sys.exit(1)
                pos += 4 + ln
        if name.endswith("Contents/MacOS/miremote") and ((zi.external_attr >> 16) & 0o100):
            has_exec = True
    if not has_exec:
        print("missing executable bit on miremote inside zip", file=sys.stderr)
        sys.exit(1)
PY
    then
        pass "ZIP 归档无 AppleDouble／UID／provenance 残留"
    else
        fail "ZIP 归档存在 AppleDouble、UID 或 provenance 残留"
    fi
fi

ROUNDTRIP="$(mktemp -d)"
MOUNT_PATH=""
cleanup() {
    [ -z "$MOUNT_PATH" ] || hdiutil detach "$MOUNT_PATH" >/dev/null 2>&1 || true
    rm -rf "$ROUNDTRIP"
}
trap cleanup EXIT

ditto -x -k "$ZIP" "$ROUNDTRIP"
if [ "$MODE" = "distribution" ]; then
    if codesign --verify --deep --strict "$ROUNDTRIP/RemoKey.app" 2>/dev/null \
        && xcrun stapler validate "$ROUNDTRIP/RemoKey.app" >/dev/null 2>&1; then
        pass "ZIP 往返后签名与公证票据有效"
    else
        fail "ZIP 往返后签名或公证票据无效"
    fi
else
    ZIP_DETAILS="$(codesign -d --verbose=4 "$ROUNDTRIP/RemoKey.app" 2>&1 || true)"
    if [ -x "$ROUNDTRIP/RemoKey.app/Contents/MacOS/miremote" ] \
        && codesign --verify --deep --strict "$ROUNDTRIP/RemoKey.app" 2>/dev/null \
        && echo "$ZIP_DETAILS" | grep -q '^Signature=adhoc$' \
        && echo "$ZIP_DETAILS" | grep -q '^TeamIdentifier=not set$'; then
        pass "ZIP 往返后 ad-hoc 匿名签名与可执行权限有效"
    else
        fail "ZIP 往返后匿名签名或权限无效"
    fi
fi

if hdiutil verify "$DMG" >/dev/null 2>&1; then
    pass "DMG 校验和"
else
    fail "DMG 校验和"
fi
ATTACH_INFO="$(hdiutil attach "$DMG" -nobrowse -readonly 2>/dev/null || true)"
MOUNT_PATH="$(echo "$ATTACH_INFO" | grep -o '/Volumes/.*' | head -1)"
if [ -n "$MOUNT_PATH" ] && [ -d "$MOUNT_PATH" ]; then
    pass "DMG 可挂载"
    [ -d "$MOUNT_PATH/RemoKey.app" ] && pass "卷内含 RemoKey.app" || fail "卷内缺少 RemoKey.app"
    [ -x "$MOUNT_PATH/RemoKey.app/Contents/MacOS/miremote" ] \
        && pass "卷内 App 二进制保持可执行权限" || fail "卷内 App 缺少可执行权限"
    [ "$(readlink "$MOUNT_PATH/Applications" 2>/dev/null)" = "/Applications" ] \
        && pass "卷内含 Applications 软链" || fail "卷内缺少 Applications 软链"
    if [ "$MODE" = "distribution" ]; then
        if codesign --verify --deep --strict "$MOUNT_PATH/RemoKey.app" 2>/dev/null \
            && xcrun stapler validate "$MOUNT_PATH/RemoKey.app" >/dev/null 2>&1; then
            pass "卷内 App 签名与公证票据有效"
        else
            fail "卷内 App 签名或公证票据无效"
        fi
    else
        [ -f "$MOUNT_PATH/LICENSE.txt" ] \
            && pass "卷内含 LICENSE.txt" || fail "卷内缺少 LICENSE.txt"
        if ! xattr -lr "$MOUNT_PATH" 2>/dev/null | grep -E -q 'com\.apple\.provenance|com\.apple\.FinderInfo'; then
            pass "DMG 卷内无 com.apple.provenance / FinderInfo 扩展属性"
        else
            fail "DMG 卷内仍含 com.apple.provenance 或 FinderInfo 扩展属性"
        fi
        DMG_APP_DETAILS="$(codesign -d --verbose=4 "$MOUNT_PATH/RemoKey.app" 2>&1 || true)"
        if codesign --verify --deep --strict "$MOUNT_PATH/RemoKey.app" 2>/dev/null \
            && echo "$DMG_APP_DETAILS" | grep -q '^Signature=adhoc$' \
            && echo "$DMG_APP_DETAILS" | grep -q '^TeamIdentifier=not set$'; then
            pass "卷内 App ad-hoc 匿名签名有效"
        else
            fail "卷内 App 匿名签名无效"
        fi
    fi
else
    fail "DMG 挂载失败"
fi

if [ "$FAIL" = "0" ]; then
    if [ "$MODE" = "distribution" ]; then
        echo "✅ 正式分发产物验收通过"
    else
        echo "✅ 匿名开源产物验收通过"
    fi
else
    echo "❌ 分发产物存在失败项" >&2
fi
exit "$FAIL"
