#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="${1:?Supply a staging directory}"
mkdir -p "$dest"
dst="$dest/com.devore07.watcher.sdPlugin"
mkdir -p "$dst"
cp manifest.json gauge.svg "$dst"
xcrun swiftc -swift-version 6 -O -parse-as-library -target "$(uname -m)-apple-macos14.0" WatcherKeys.swift -o "$dst/WatcherKeys"
codesign --force --sign - "$dst/WatcherKeys"
codesign --verify --strict "$dst/WatcherKeys"
"$dst/WatcherKeys" --check
