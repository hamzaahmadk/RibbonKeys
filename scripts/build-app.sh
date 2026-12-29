#!/bin/zsh
# Builds dist/RibbonKeys.app. Rebuilding changes the ad hoc signature, so macOS
# will ask for Accessibility permission again.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product RibbonKeys --scratch-path .build/rel
app=dist/RibbonKeys.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --scratch-path .build/rel --show-bin-path)/RibbonKeys" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/keymaps.json Resources/AppIcon.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $PWD/$app"
