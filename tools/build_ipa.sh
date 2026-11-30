#!/usr/bin/env bash
#
# 在 Mac 上一键出 .ipa。
#
#   export TEAM_ID=ABCDE12345        # Xcode → Settings → Accounts 里能看到的 10 位 Team ID
#   ./tools/build_ipa.sh
#
# 产物：build/ipa/TeslaDrug.ipa
#
# 免费 Apple ID 只有 7 天有效期，过期重跑一次即可。想长期用就换付费账号，
# 或者用 SideStore / AltStore 自动续签（见 SIDELOAD.md）。

set -euo pipefail

cd "$(dirname "$0")/.."

PROJECT="TeslaDrug.xcodeproj"
SCHEME="TeslaDrug"
BUILD_DIR="build"
ARCHIVE="$BUILD_DIR/TeslaDrug.xcarchive"
EXPORT_DIR="$BUILD_DIR/ipa"

if [ -z "${TEAM_ID:-}" ]; then
  echo "缺少 TEAM_ID。" >&2
  echo "先执行：export TEAM_ID=你的10位TeamID" >&2
  echo "不知道的话在 Xcode → Settings → Accounts 里看，或者 xcrun security find-identity -v -p codesigning 看证书名括号里那串。" >&2
  exit 1
fi

BUNDLE_ID="${BUNDLE_ID:-com.tesladrug.app}"
METHOD="${METHOD:-development}"

echo "==> Team: $TEAM_ID"
echo "==> Bundle ID: $BUNDLE_ID"
echo "==> method: $METHOD"

rm -rf "$ARCHIVE" "$EXPORT_DIR"
mkdir -p "$BUILD_DIR"

echo "==> 归档（Release）"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  CODE_SIGN_STYLE=Automatic \
  archive

echo "==> 导出 ipa"
# 导出用的 plist 里塞实际的 Team ID 与 method
OPTS="$BUILD_DIR/ExportOptions.plist"
sed -e "s/__TEAM_ID__/$TEAM_ID/" -e "s/__METHOD__/$METHOD/" tools/ExportOptions.plist > "$OPTS"

xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$OPTS" \
  -exportPath "$EXPORT_DIR" \
  -allowProvisioningUpdates

IPA=$(find "$EXPORT_DIR" -name '*.ipa' | head -n 1)
if [ -z "$IPA" ]; then
  echo "没找到 ipa，检查上面的报错。" >&2
  exit 1
fi

SIZE=$(du -h "$IPA" | cut -f1)
echo
echo "完成：$IPA  ($SIZE)"
echo
echo "装到手机上："
echo "  1) 用 Apple Configurator / Xcode → Window → Devices and Simulators 拖进去；或"
echo "  2) 先 AirDrop 到 iPhone，再用 AltStore / SideStore 打开安装；或"
echo "  3) 上传到自建地址，用 SideStore 的 source 安装（见 SIDELOAD.md）。"
