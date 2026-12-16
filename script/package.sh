#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ $# -gt 1 || ($# == 1 && "$1" != --notarize) ]]; then
  echo "usage: $0 [--notarize]" >&2
  exit 2
fi
if [[ ${1:-} == --notarize ]]; then
  : "${DEVELOPER_ID_APPLICATION:?Set the Developer ID Application certificate name}"
  : "${NOTARY_PROFILE:?Set the notarytool Keychain profile name}"
  if [[ "$DEVELOPER_ID_APPLICATION" != "Developer ID Application: "?* || ${CONFIGURATION:-release} != release ]]; then
    echo "Notarization requires a release build and a Developer ID Application identity." >&2
    exit 2
  fi
fi

CONFIGURATION="${CONFIGURATION:-release}" ./script/build_and_run.sh --package >/dev/null

APP_BUNDLE="$ROOT_DIR/dist/Codex Reset Watcher.app"
ZIP_PATH="$ROOT_DIR/dist/Codex Reset Watcher.zip"

VERSION="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$APP_BUNDLE/Contents/Info.plist")"
VERSIONED_ZIP_PATH="$ROOT_DIR/dist/Codex.Reset.Watcher.v$VERSION.zip"

WORK="$(mktemp -d "$ROOT_DIR/dist/package.XXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT
resource_flag=--norsrc
if [[ ${1:-} == --notarize ]]; then
  # Preserve signing metadata outside the app's ZIP tree.
  resource_flag=--sequesterRsrc
  framework="$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
  nested="$framework/Versions/B"
  /usr/bin/codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" \
    --preserve-metadata=entitlements "$nested/XPCServices/Downloader.xpc"
  for target in "$nested/XPCServices/Installer.xpc" "$nested/Autoupdate" "$nested/Updater.app" \
    "$framework" "$APP_BUNDLE/Contents/Helpers/ClaudeUsageBridge" "$APP_BUNDLE"; do
    /usr/bin/codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$target"
  done
  /usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"
  bash script/verify_claude_package.sh "$APP_BUNDLE"
  ditto -c -k "$resource_flag" --keepParent "$APP_BUNDLE" "$WORK/submission.zip"
  xcrun notarytool submit "$WORK/submission.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP_BUNDLE"
fi

ditto -c -k "$resource_flag" --keepParent "$APP_BUNDLE" "$WORK/final.zip"
if [[ ${1:-} == --notarize ]]; then
  ditto -x -k "$WORK/final.zip" "$WORK/check"
  extracted="$WORK/check/Codex Reset Watcher.app"
  /usr/bin/codesign --verify --deep --strict "$extracted"
  xcrun stapler validate "$extracted"
  /usr/sbin/spctl --assess --type execute --verbose "$extracted"
fi
mv "$WORK/final.zip" "$VERSIONED_ZIP_PATH"
cp "$VERSIONED_ZIP_PATH" "$ZIP_PATH"

echo "$APP_BUNDLE"
echo "$ZIP_PATH"
echo "$VERSIONED_ZIP_PATH"
