# 遥键 RemoKey 发布操作卡

`build.sh` 分别编译 arm64 与 x86_64 并合并 Universal 二进制；公开产物验收必须确认两个架构均存在。Intel 真机蓝牙、语音和权限行为仍需单独验收。

公开开源站外分发默认使用**匿名构建（`--anonymous`）**：`RemoKey.app` 采用纯本地 ad-hoc 签名（`Signature=adhoc`、`TeamIdentifier=not set`、不启用 Hardened Runtime、不含任何团队 ID 或个人身份），外层 `.dmg` 容器不签名，并附 `SHA256SUMS.txt` 与首次打开放行指引。`-development` 与 `-unsigned` 预览产物均不得作为公开 Release 上传。

## 1. 公开匿名开源发布（默认）

```bash
APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info-app.plist)"
BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Resources/Info-app.plist)"
VER="v$APP_VERSION"
echo "准备匿名发布 $VER (build $BUILD_VERSION)"

./scripts/package.sh --anonymous
./scripts/make-dmg.sh --anonymous
./scripts/package-lint.sh --anonymous

(
  cd dist
  shasum -a 256 "RemoKey-$APP_VERSION.dmg" "RemoKey-$APP_VERSION.zip" > SHA256SUMS.txt
)
```

流程会依次完成：

1. 执行 Universal release 构建并使用 `ditto --norsrc --noextattr` 组装 `dist/RemoKey.app`。
2. 对 `RemoKey.app` 执行纯 ad-hoc 签名（不启用 `--options runtime`，`TeamIdentifier=not set`，无 `Authority=`），产出 `dist/RemoKey-<ver>.zip`。
3. 生成外层未签名的 `dist/RemoKey-<ver>.dmg`（卷内附带匿名开源版 `README.txt` 与 `Applications` 软链）。
4. `./scripts/package-lint.sh --anonymous` 依次验收：ad-hoc 签名属性、Universal 双架构、`Info.plist`、`DMG` 未签名状态、二进制／包体零个人路径与零调试段隐私审计，以及 ZIP 解压往返和 DMG 只读挂载往返。

只有 `./scripts/package-lint.sh --anonymous` 全绿后才能创建或更新 GitHub Release：

```bash
git push origin "$VER"
gh release create "$VER" \
  "dist/RemoKey-${APP_VERSION}.dmg" \
  "dist/RemoKey-${APP_VERSION}.zip" \
  "dist/SHA256SUMS.txt" \
  --title "遥键 RemoKey $VER" \
  --notes-file RELEASE_NOTES.md
```

Release Notes 应同时说明：
- 该版本为匿名开源构建（`Signature=adhoc`、`TeamIdentifier=not set`、外层 `.dmg` 未签名）；
- 首次打开放行指引：**系统设置 -> 隐私与安全性 -> 仍要打开**，或核对 `SHA256SUMS.txt` 后执行 `xattr -d com.apple.quarantine /Applications/RemoKey.app`；
- 对应的 `SHA-256` 校验值。

应用版本与 build 号以 `Resources/Info-app.plist` 为唯一事实源，分发文件名使用应用版本号；执行发布前先核对 `dist/` 中的准确名称，不要使用可能夹带 `-development` 或 `-unsigned` 的通配符。

## 2. 本机开发包（可选）

> 仓库内不保存任何真实 Apple Developer 团队 ID 或钥匙串配置名；所有官方签名与公证命令均需显式传入 `REMOKEY_TEAM_ID=<YOUR_TEAM_ID>`。

```bash
export REMOKEY_TEAM_ID="<YOUR_TEAM_ID>"
./scripts/setup-signing.sh
./scripts/package.sh
```

使用 `REMOKEY_TEAM_ID` 指定团队的 `Apple Development` 身份，生成 `dist/RemoKey.app` 和带 `-development` 后缀的 ZIP，仅用于本机开发与真机验收，不得作为公开 Release。

## 3. 可选：自有 Apple Developer ID 签名与公证

如维护者希望使用自有证书签发带 Apple 公证的站外分发包：

### 3.1 检查证书与公证凭据

```bash
export REMOKEY_TEAM_ID="<YOUR_TEAM_ID>"
./scripts/setup-signing.sh --distribution
```

需确保钥匙串存在同团队 `Developer ID Application` 私钥，并使用钥匙串保存凭据（或复用 ASC CLI）：

```bash
# App Store Connect API Key。命令执行时替换本机私钥路径、Key ID 和 Issuer ID。
xcrun notarytool store-credentials "<YOUR_NOTARY_PROFILE>" \
  --key "/path/to/AuthKey_KEYID.p8" \
  --key-id "KEYID" \
  --issuer "ISSUER_UUID"

# 或 Apple ID + App 专用密码。省略 --password 后由 notarytool 安全提示输入。
xcrun notarytool store-credentials "<YOUR_NOTARY_PROFILE>" \
  --apple-id "YOUR_APPLE_ID" \
  --team-id "<YOUR_TEAM_ID>"
```

### 3.2 正式签名、公证与验收

```bash
export REMOKEY_TEAM_ID="<YOUR_TEAM_ID>"
./scripts/package.sh --distribution
NOTARY_PROFILE="<YOUR_NOTARY_PROFILE>" ./scripts/notarize.sh
./scripts/package-lint.sh
```

流程会依次完成 Developer ID + Hardened Runtime + 安全时间戳签名、App 公证与 stapling、正式 DMG 生成与公证 stapling，以及 `codesign`／`stapler`／`spctl`／ZIP／DMG 最终验收。任一步失败即停止，不得上传未通过产物。

## 4. GitHub Actions 边界

`.github/workflows/release.yml` 只验证 tag 对应源码并保存短期的 `-unsigned` 预览 artifact，不自动创建公开 Release。

## 5. 禁止项

- 不上传文件名含 `-development` 或 `-unsigned` 的产物。
- 不上传未通过二进制／包体零路径与零团队标识隐私检查的产物。
- 不把 `.p8`、`.p12`、证书密码、Apple ID 密码、App 专用密码、真实团队 ID 或 Notary 凭据写入仓库。
- 在自有 Developer ID 正式公证流程中，不用“右键打开”或“仍要打开”绕过 Gatekeeper 失败。
