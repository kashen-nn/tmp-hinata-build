#!/usr/bin/env bash
set -e

cd "$(dirname "$0")"

DERIVED="build/DD"

rm -rf "$DERIVED"

xcodebuild \
  -project HinataBrowser.xcodeproj \
  -scheme HinataBrowser \
  -sdk iphoneos \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  build

APP_PATH=$(find "$DERIVED/Build/Products/Release-iphoneos" -maxdepth 1 -name "*.app" | head -1)
if [ -z "$APP_PATH" ]; then
  echo "未找到 .app 产物"
  exit 1
fi

echo "App: $APP_PATH"

mkdir -p build/Payload
rm -rf build/Payload/*
cp -R "$APP_PATH" build/Payload/

cd build
rm -f HinataBrowser-unsigned.ipa
zip -qr HinataBrowser-unsigned.ipa Payload
cd ..

echo "✅ 已生成：build/HinataBrowser-unsigned.ipa"
echo "请自行签名后安装（AltStore / SideStore / 你的签名工具）。"
