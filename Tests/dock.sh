#!/bin/bash
# Run in a logged-in macOS session.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Skyfade.app"
mkdir -p "$app/Contents/MacOS"
cp Skyfade/Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string "test.Skyfade.Dock.$(uuidgen)" "$app/Contents/Info.plist"
swiftc -parse-as-library -target "$(uname -m)-apple-macos15.0" Skyfade/*.swift -o "$app/Contents/MacOS/Skyfade"
codesign --force --sign - "$app"
swift Tests/DockLaunch.swift "$app"
