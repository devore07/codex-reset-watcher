#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
PRODUCT_NAME="CodexResetWatcher"
APP_NAME="Codex Reset Watcher"
BUNDLE_ID="com.jordanedai.codex-reset-watcher"
VERSION="0.11.5"
RELEASE_SUMMARY="Show just the icon and percentage left in the menu bar. See Codex and Claude limits on Stream Deck, check for signed updates and update the Claude Code helper without reconnecting."
MIN_SYSTEM_VERSION="14.0"
CONFIGURATION="${CONFIGURATION:-debug}"
SCRATCH_PATH="${SWIFTPM_SCRATCH_PATH:-/tmp/codex-reset-watcher-build}"
SWIFT_BUILD_JOBS="${SWIFT_BUILD_JOBS:-1}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_HELPERS="$APP_CONTENTS/Helpers"
APP_BINARY="$APP_MACOS/$PRODUCT_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
APP_ICON="$ROOT_DIR/Assets/AppIcon.icns"
HEADER_ARTWORK="$ROOT_DIR/Assets/UsageHeader.png"

# A separately installed watcher may already be running. Only relaunch this build.
local_app_pids() {
  local pid
  while read -r pid; do
    if [[ "$(/bin/ps -p "$pid" -o comm=)" == "$APP_BINARY" ]]; then
      echo "$pid"
    fi
  done < <(/usr/bin/pgrep -x "$PRODUCT_NAME" || true)
}

case "$MODE" in
  run|--debug|debug|--logs|logs|--telemetry|telemetry|--verify|verify)
    while read -r pid; do kill "$pid"; done < <(local_app_pids)
    ;;
  --package|package) ;;
  *) echo "usage: $0 [run|--debug|--logs|--telemetry|--verify|--package]" >&2; exit 2 ;;
esac

if [[ "$CONFIGURATION" == "release" ]]; then
  RELEASE_BUILD_ARGS=(
    --scratch-path "$SCRATCH_PATH"
    --jobs "$SWIFT_BUILD_JOBS"
    -c release
    --arch arm64
    --arch x86_64
  )
  swift build "${RELEASE_BUILD_ARGS[@]}"
  BUILD_BIN_PATH="$(swift build "${RELEASE_BUILD_ARGS[@]}" --show-bin-path)"
  BUILD_BINARY="$BUILD_BIN_PATH/$PRODUCT_NAME"
  HELPER_BINARY="$BUILD_BIN_PATH/ClaudeUsageBridge"
else
  swift build --scratch-path "$SCRATCH_PATH" --jobs "$SWIFT_BUILD_JOBS"
  BUILD_BINARY="$SCRATCH_PATH/debug/$PRODUCT_NAME"
  HELPER_BINARY="$SCRATCH_PATH/debug/ClaudeUsageBridge"
fi

if [[ ! -x "$BUILD_BINARY" ]]; then
  echo "Built executable not found: $BUILD_BINARY" >&2
  exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS" "$APP_RESOURCES" "$APP_HELPERS"
SPARKLE_ARTIFACTS=("$SCRATCH_PATH"/artifacts/*/Sparkle)
[[ ${#SPARKLE_ARTIFACTS[@]} == 1 && -f "${SPARKLE_ARTIFACTS[0]}/LICENSE" ]] || {
  echo "Missing or ambiguous SwiftPM Sparkle artifact." >&2
  exit 1
}
SPARKLE="${SPARKLE_ARTIFACTS[0]}"
mkdir -p "$APP_CONTENTS/Frameworks"
ditto "$SPARKLE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$APP_CONTENTS/Frameworks/Sparkle.framework"
cp "$SPARKLE/LICENSE" "$APP_RESOURCES/Sparkle-LICENSE.txt"
cp "$BUILD_BINARY" "$APP_BINARY"
cp "$HELPER_BINARY" "$APP_HELPERS/ClaudeUsageBridge"
chmod +x "$APP_BINARY"
# Resolve the shipped framework directly, independent of SwiftPM's build-directory rpaths.
SPARKLE_LIB="Sparkle.framework/Versions/B/Sparkle"
xcrun install_name_tool -change "@rpath/$SPARKLE_LIB" "@executable_path/../Frameworks/$SPARKLE_LIB" "$APP_BINARY"
# Xcode 27 SwiftPM records the minimum macOS as the SDK; macOS then draws the dashboard over its title bar buttons.
SDK_VERSION="$(/usr/bin/xcrun --sdk macosx --show-sdk-version)"
RECORDED_SDKS="$(/usr/bin/xcrun vtool -show-build "$APP_BINARY" | /usr/bin/awk '$1 == "sdk" { print $2 }' | /usr/bin/sort -u)"
if [[ "$RECORDED_SDKS" != "$SDK_VERSION" ]]; then
  # The app is re-signed below, so vtool's invalid-signature warning does not apply.
  /usr/bin/xcrun vtool -set-build-version macos "$MIN_SYSTEM_VERSION" "$SDK_VERSION" -replace \
    -output "$APP_BINARY.stamped" "$APP_BINARY"
  mv "$APP_BINARY.stamped" "$APP_BINARY"
fi
chmod +x "$APP_HELPERS/ClaudeUsageBridge"
if [[ "$CONFIGURATION" == "release" ]]; then
  /usr/bin/strip -S -x "$APP_BINARY"
  /usr/bin/strip -S -x "$APP_HELPERS/ClaudeUsageBridge"
  RELEASE_ARCHS="$(/usr/bin/lipo -archs "$APP_BINARY")"
  for REQUIRED_ARCH in arm64 x86_64; do
    if [[ " $RELEASE_ARCHS " != *" $REQUIRED_ARCH "* ]]; then
      echo "Release executable is missing $REQUIRED_ARCH: $RELEASE_ARCHS" >&2
      exit 1
    fi
  done
  HELPER_ARCHS="$(/usr/bin/lipo -archs "$APP_HELPERS/ClaudeUsageBridge")"
  for REQUIRED_ARCH in arm64 x86_64; do
    if [[ " $HELPER_ARCHS " != *" $REQUIRED_ARCH "* ]]; then
      echo "Claude helper is missing $REQUIRED_ARCH: $HELPER_ARCHS" >&2
      exit 1
    fi
  done
fi
if [[ -f "$APP_ICON" ]]; then
  cp "$APP_ICON" "$APP_RESOURCES/AppIcon.icns"
fi
if [[ -f "$HEADER_ARTWORK" ]]; then
  cp "$HEADER_ARTWORK" "$APP_RESOURCES/UsageHeader.png"
fi
for PROVIDER_MARK in OpenAI Claude; do
  cp "$ROOT_DIR/Assets/ProviderMarks/$PROVIDER_MARK.pdf" "$APP_RESOURCES/$PROVIDER_MARK.pdf"
done
cp "$ROOT_DIR/LICENSE" "$APP_RESOURCES/LICENSE.txt"
cp "$ROOT_DIR/Assets/ProviderMarks/LICENSE-LobeHub" "$APP_RESOURCES/ProviderMarks-LICENSE.txt"
cp "$ROOT_DIR/Assets/ProviderMarks/README.md" "$APP_RESOURCES/ProviderMarks-Attribution.md"

/usr/bin/plutil -create xml1 "$INFO_PLIST"
/usr/bin/plutil -insert CFBundleExecutable -string "$PRODUCT_NAME" "$INFO_PLIST"
/usr/bin/plutil -insert CFBundleIdentifier -string "$BUNDLE_ID" "$INFO_PLIST"
/usr/bin/plutil -insert CFBundleIconFile -string "AppIcon" "$INFO_PLIST"
/usr/bin/plutil -insert CFBundleName -string "$APP_NAME" "$INFO_PLIST"
/usr/bin/plutil -insert CFBundleDisplayName -string "$APP_NAME" "$INFO_PLIST"
/usr/bin/plutil -insert CFBundlePackageType -string "APPL" "$INFO_PLIST"
/usr/bin/plutil -insert CFBundleShortVersionString -string "$VERSION" "$INFO_PLIST"
/usr/bin/plutil -insert CFBundleVersion -string "$VERSION" "$INFO_PLIST"
/usr/bin/plutil -insert WatcherReleaseSummary -string "$RELEASE_SUMMARY" "$INFO_PLIST"
/usr/bin/plutil -insert SUFeedURL -string "https://github.com/devore07/codex-reset-watcher/releases/latest/download/appcast.xml" "$INFO_PLIST"
/usr/bin/plutil -insert SUPublicEDKey -string "$(cat "$ROOT_DIR/Assets/SparklePublicKey.txt")" "$INFO_PLIST"
/usr/bin/plutil -insert SUScheduledCheckInterval -integer 86400 "$INFO_PLIST"
/usr/bin/plutil -insert SUSignedFeedFailureExpirationInterval -integer 0 "$INFO_PLIST"
for key in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction; do
  /usr/bin/plutil -insert "$key" -bool YES "$INFO_PLIST"
done
for key in SUEnableAutomaticChecks SUAllowsAutomaticUpdates SUAllowsPackageUpdates SUAllowsKeyRotationBeforeExtraction SUEnableSystemProfiling SUShowReleaseNotes; do
  /usr/bin/plutil -insert "$key" -bool NO "$INFO_PLIST"
done
/usr/bin/plutil -insert LSApplicationCategoryType -string "public.app-category.developer-tools" "$INFO_PLIST"
/usr/bin/plutil -insert LSMinimumSystemVersion -string "$MIN_SYSTEM_VERSION" "$INFO_PLIST"
/usr/bin/plutil -insert NSPrincipalClass -string "NSApplication" "$INFO_PLIST"
/usr/bin/plutil -insert NSHumanReadableCopyright -string "Copyright © 2026 Jordan Wilson. Released under the MIT License." "$INFO_PLIST"

/usr/bin/codesign --force --sign - "$APP_HELPERS/ClaudeUsageBridge" >/dev/null
/usr/bin/codesign --force --sign - "$APP_BUNDLE" >/dev/null

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$PRODUCT_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 2
    test -n "$(local_app_pids)"
    ;;
  --package|package)
    echo "$APP_BUNDLE"
    ;;
esac
