#!/bin/bash
# 双击运行：编译「Soluna.app」并打包成 DMG（放在桌面），然后打开 DMG
set -e
cd "$(dirname "$0")"

APP_NAME="Soluna"
BUILD_DIR="$(pwd)/build"
APP_PATH="$BUILD_DIR/$APP_NAME.app"
DMG_PATH="$HOME/Desktop/$APP_NAME.dmg"

echo "== 构建 $APP_NAME =="
rm -rf "$BUILD_DIR"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"

swiftc -O -parse-as-library \
  -target arm64-apple-macos15.0 \
  Soluna/main.swift \
  -o "$APP_PATH/Contents/MacOS/Soluna"

cp Soluna/Info.plist "$APP_PATH/Contents/Info.plist"

# 图标：仓库里存的是 base64 文本，构建时还原成 PNG
if [ ! -f Soluna/AppIcon.png ] && [ -f Soluna/AppIcon.png.b64 ]; then
  base64 -D -i Soluna/AppIcon.png.b64 -o Soluna/AppIcon.png
fi

# 图标：PNG -> icns
ICONSET="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 64 128 256 512; do
  sips -z $size $size Soluna/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double Soluna/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP_PATH/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP_PATH" 2>/dev/null || true

echo "== 打包 DMG =="
DMG_STAGE="$BUILD_DIR/dmg"
mkdir -p "$DMG_STAGE"
cp -R "$APP_PATH" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
rm -f "$DMG_PATH"
hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null

echo "完成：$DMG_PATH"
[ -z "$CI" ] && open "$DMG_PATH" || true
