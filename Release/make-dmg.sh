#!/bin/bash
# Builds Islo and packs it into dist/Islo-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
work=$(mktemp -d)
mount=/Volumes/Islo
trap 'hdiutil detach "$mount" -quiet 2>/dev/null || true; rm -rf "$work"' EXIT

if [ -e "$mount" ]; then echo "Eject the Islo disk first, then run this again." >&2; trap - EXIT; rm -rf "$work"; exit 1; fi

echo "Building…"
# Built outside the project: macOS tags apps inside Documents, and strict signature checks reject those tags.
xcodebuild -project Islo.xcodeproj -scheme Islo -configuration Release -derivedDataPath "$work/build" \
  ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64" build > "$work/build.log" 2>&1 || { grep -E "error:" "$work/build.log" >&2 || tail -20 "$work/build.log" >&2; exit 1; }
app=$work/build/Build/Products/Release/Islo.app
# The build leaves the folders of this Mac inside the app, account name included. Nobody needs those.
strip -S -x "$app/Contents/MacOS/Islo" 2>/dev/null
if LC_ALL=C grep -aq "$HOME" "$app/Contents/MacOS/Islo"; then echo "The app still contains $HOME." >&2; exit 1; fi
# One certificate for every version, so macOS keeps the permissions people gave to the last one.
Release/signing.sh "$app"
codesign --verify --deep --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")

echo "Packing…"
mkdir -p "$work/disk/.background" dist
cp -R "$app" "$work/disk/"
ln -s /Applications "$work/disk/Applications"
tiffutil -cathidpicheck Release/background.png Release/background@2x.png -out "$work/disk/.background/background.tiff" 2>/dev/null
hdiutil create -quiet -srcfolder "$work/disk" -volname Islo -fs HFS+ -format UDRW "$work/draft.dmg"
hdiutil attach -quiet -noautoopen "$work/draft.dmg"

# Finder saves the window size, background and icon positions inside the disk.
osascript <<'SCRIPT' || echo "Finder didn't arrange the window. The .dmg still works, it just looks plain." >&2
with timeout of 30 seconds
  tell application "Finder"
    tell disk "Islo"
      open
      set current view of container window to icon view
      set toolbar visible of container window to false
      set statusbar visible of container window to false
      set the bounds of container window to {300, 200, 900, 628}
      set options to the icon view options of container window
      set arrangement of options to not arranged
      set icon size of options to 116
      set text size of options to 13
      set background picture of options to file ".background:background.tiff"
      set position of item "Islo.app" of container window to {155, 200}
      set position of item "Applications" of container window to {445, 200}
      update without registering applications
      delay 1
      close
    end tell
  end tell
end timeout
SCRIPT
# Added last, because Finder removes it while arranging the window.
cp "$app/Contents/Resources/AppIcon.icns" "$mount/.VolumeIcon.icns"
xcrun SetFile -a C "$mount"
# Finder tags the app while arranging it, and strict signature checks reject those tags.
xattr -cr "$mount/Islo.app"
codesign --verify --deep --strict "$mount/Islo.app"
sync
hdiutil detach -quiet "$mount"
rm -f "dist/Islo-$version.dmg"
hdiutil convert -quiet "$work/draft.dmg" -format ULFO -o "dist/Islo-$version.dmg"
hdiutil verify -quiet "dist/Islo-$version.dmg"
echo "Done: $root/dist/Islo-$version.dmg"
