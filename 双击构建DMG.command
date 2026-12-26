#!/bin/bash
# 双击运行：编译 Skyfade.app 并打包 DMG（放在桌面）
# Apple Silicon 和 Intel 分开两个 DMG：Skyfade-AppleSilicon.dmg / Skyfade-Intel.dmg
set -e
cd "$(dirname "$0")"

APP_NAME="Skyfade"
DEST="${SKYFADE_OUTPUT:-${SOLUNA_OUTPUT:-$HOME/Desktop}}"
mkdir -p "$DEST"
BUILD_DIR="$(pwd)/build"

build_dmg() {
  local arch="$1" label="$2"
  local app_path="$BUILD_DIR/$label/$APP_NAME.app"
  local dmg_path="$DEST/$APP_NAME-$label.dmg"
  echo "== 构建 $label ($arch) =="
  mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
  swiftc -O -parse-as-library \
    -target "$arch-apple-macos15.0" \
    Skyfade/*.swift \
    -o "$app_path/Contents/MacOS/$APP_NAME"
  swiftc -O -target "$arch-apple-macos15.0" Helpers/RegisterPhoto.swift -o "$app_path/Contents/MacOS/RegisterPhoto"
  codesign --force --sign - "$app_path/Contents/MacOS/RegisterPhoto"
  cp Skyfade/Info.plist "$app_path/Contents/Info.plist"
  cp "$BUILD_DIR/icon/Assets.car" "$BUILD_DIR/icon/$APP_NAME.icns" "$app_path/Contents/Resources/"
  codesign --force --deep --sign - "$app_path"
  python3 Installer/package.py "$app_path" "$dmg_path" "$BUILD_DIR/Background.tiff"
  echo "完成：$dmg_path"
}

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/icon"
if ! python3 -c 'import dmgbuild' 2>/dev/null; then
  python3 -m pip install --target "$BUILD_DIR/tools" dmgbuild==1.6.5 ds_store==1.3.1 mac_alias==2.2.2
  export PYTHONPATH="$BUILD_DIR/tools${PYTHONPATH:+:$PYTHONPATH}"
fi
swift Installer/Background.swift "$BUILD_DIR/Background.tiff"
xcrun actool "Skyfade/$APP_NAME.icon" --app-icon "$APP_NAME" \
  --platform macosx --minimum-deployment-target 15.0 \
  --compile "$BUILD_DIR/icon" --output-partial-info-plist "$BUILD_DIR/icon.plist"
build_dmg arm64 AppleSilicon
build_dmg x86_64 Intel
[ -z "$CI" ] && open "$DEST/$APP_NAME-AppleSilicon.dmg" || true
