#!/usr/bin/env bash
#
# 本地出 ipa，不需要证书、不需要开发者账号。
# TrollStore / AltStore 会自己重签，所以未签名完全够用。
#
#   chmod +x tools/build_unsigned_ipa.sh
#   ./tools/build_unsigned_ipa.sh
#
# 产物：build/TeslaDrug-unsigned.ipa

set -euo pipefail

cd "$(dirname "$0")/.."

PROJECT="TeslaDrug.xcodeproj"
SCHEME="TeslaDrug"

echo "==> 编译（Release，关闭签名）"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  build

APP="build/Build/Products/Release-iphoneos/$SCHEME.app"
if [ ! -d "$APP" ]; then
  echo "没找到 $APP，看上面的报错。" >&2
  exit 1
fi

echo "==> 打包"
rm -rf build/out
mkdir -p build/out/Payload
cp -R "$APP" build/out/Payload/
( cd build/out && zip -qry "$SCHEME-unsigned.ipa" Payload )

IPA="build/out/$SCHEME-unsigned.ipa"
SIZE=$(du -h "$IPA" | cut -f1)

echo
echo "完成：$IPA  ($SIZE)"
echo
echo "装法："
echo "  TrollStore  直接打开这个 ipa"
echo "  AltStore    用你的 Apple ID 重签后安装"
echo "  Xcode       Window → Devices and Simulators → + → 选这个 ipa"
