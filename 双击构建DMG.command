#!/bin/bash
# 双击运行：编译 Soluna.app 并打包 DMG（放在桌面）
# Apple Silicon 和 Intel 分开两个 DMG：Soluna-AppleSilicon.dmg / Soluna-Intel.dmg
set -e
cd "$(dirname "$0")"

APP_NAME="Soluna"
DEST="${SOLUNA_OUTPUT:-$HOME/Desktop}"
mkdir -p "$DEST"
BUILD_DIR="$(pwd)/build"

# 图标：仓库里存的是 base64 文本，构建时还原成 PNG
if [ ! -f Soluna/AppIcon.png ]; then
  cat Soluna/AppIcon.b64.part* | base64 -D -o Soluna/AppIcon.png
fi

build_dmg() {
  local arch="$1" label="$2"
  local app_path="$BUILD_DIR/$label/$APP_NAME.app"
  local dmg_path="$DEST/$APP_NAME-$label.dmg"
  echo "== 构建 $label ($arch) =="
  mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
  swiftc -O -parse-as-library \
    -target "$arch-apple-macos15.0" \
    Soluna/*.swift \
    -o "$app_path/Contents/MacOS/Soluna"
  cp Soluna/Info.plist "$app_path/Contents/Info.plist"
  local iconset="$BUILD_DIR/$label/AppIcon.iconset"
  mkdir -p "$iconset"
  for size in 16 32 64 128 256 512; do
    sips -z $size $size Soluna/AppIcon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double Soluna/AppIcon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$iconset" -o "$app_path/Contents/Resources/AppIcon.icns"
  codesign --force --deep --sign - "$app_path"
  local stage="$BUILD_DIR/$label/dmg"
  mkdir -p "$stage"
  cp -R "$app_path" "$stage/"
  ln -s /Applications "$stage/Applications"
  rm -f "$dmg_path"
  hdiutil create -volname "$APP_NAME" -srcfolder "$stage" -ov -format UDZO "$dmg_path" >/dev/null
  echo "完成：$dmg_path"
}

rm -rf "$BUILD_DIR"
build_dmg arm64 AppleSilicon
build_dmg x86_64 Intel
[ -z "$CI" ] && open "$DEST/$APP_NAME-AppleSilicon.dmg" || true
