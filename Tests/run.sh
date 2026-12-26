#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
bash Tests/Controls.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -parse-as-library -D TESTING Skyfade/*.swift Tests/Checks.swift Tests/Custom.swift -o "$tmp/checks"
"$tmp/checks"
