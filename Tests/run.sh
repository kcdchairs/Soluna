#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -parse-as-library -D TESTING Soluna/*.swift Tests/Checks.swift -o "$tmp/checks"
"$tmp/checks"
