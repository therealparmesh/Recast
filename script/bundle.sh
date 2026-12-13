#!/usr/bin/env bash
# Builds dist/Recast.app from the Swift package.
#
# Usage: script/bundle.sh [debug|release] [signing identity]
#
# The identity defaults to "-", an ad-hoc signature that is enough to run the app
# on this Mac. Releases pass a Developer ID identity.
set -euo pipefail

config="${1:-release}"
identity="${2:--}"
root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/dist/Recast.app"

swift build --configuration "$config" --package-path "$root"
bin="$(swift build --configuration "$config" --package-path "$root" --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin/Recast" "$app/Contents/MacOS/"
cp "$root/Sources/Recast/Info.plist" "$app/Contents/"
cp "$root/Resources/AppIcon.icns" "$app/Contents/Resources/"
# The app loads Sparkle through the @executable_path/../Frameworks rpath set in Package.swift.
cp -R "$bin/Sparkle.framework" "$app/Contents/Frameworks/"

sign=(codesign --force --sign "$identity")
if [[ "$identity" != "-" ]]; then
    sign+=(--options runtime --timestamp)
fi

# Sign from the inside out: Sparkle's helpers, then the framework, then the app.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
for item in \
    "$sparkle/Versions/Current/XPCServices/Downloader.xpc" \
    "$sparkle/Versions/Current/XPCServices/Installer.xpc" \
    "$sparkle/Versions/Current/Autoupdate" \
    "$sparkle/Versions/Current/Updater.app" \
    "$sparkle" \
    "$app"; do
    "${sign[@]}" "$item"
done
codesign --verify --strict "$app"

echo "Built $app"
