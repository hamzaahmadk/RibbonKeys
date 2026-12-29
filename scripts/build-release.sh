#!/bin/zsh
# Builds dist/RibbonKeys-<version>.zip for Apple silicon and Intel Macs.
# Replaces dist/RibbonKeys.app, so run it in a separate clone if you use that copy.
set -euo pipefail
cd "${0:A:h}/.."
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
pids=()
for arch in arm64 x86_64; do
  swift build -c release --product RibbonKeys --triple $arch-apple-macosx14.0 --scratch-path .build/$arch &
  pids+=($!)
done
for pid in $pids; do wait $pid; done
app=dist/RibbonKeys.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create .build/{arm64,x86_64}/release/RibbonKeys -output "$app/Contents/MacOS/RibbonKeys"
strip -S -x "$app/Contents/MacOS/RibbonKeys"
cp Resources/Info.plist "$app/Contents/"
cp Resources/keymaps.json Resources/AppIcon.icns "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/"
codesign --force --sign - "$app"
zip="dist/RibbonKeys-$version.zip"
rm -f "$zip"
ditto -c -k --norsrc --keepParent "$app" "$zip"
echo "Built $PWD/$zip"
