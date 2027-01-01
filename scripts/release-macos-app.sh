#!/bin/sh
# Copyright (C) 2026 Henrique Cícero
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds the package for a macOS release in dist/: a disk image inside a zip, with its checksum.
# Nothing is published.
#
#   scripts/release-macos-app.sh              signs with the Developer ID certificate, sends nothing
#   scripts/release-macos-app.sh --notarize   also sends the image to Apple and staples the result
#
# Before the first --notarize, store an app-specific password in the keychain. It asks for everything:
#   xcrun notarytool store-credentials bloodshot-notary
set -eu
cd "$(dirname "$0")/.."

fail() { echo "$1" >&2; exit 1; }

notarize=
case "${1:-}" in
    "") ;;
    --notarize) notarize=yes ;;
    *) fail "usage: $0 [--notarize]" ;;
esac

# A release has to match a commit, so that its source can be published next to it.
if [ -n "$notarize" ] && [ -n "$(git status --porcelain)" ]; then
    fail "commit or stash the changes before notarizing"
fi

identities=$(security find-identity -v -p codesigning | sed -n 's/^ *[0-9]*) \([0-9A-F]*\) "Developer ID Application: .*/\1/p')
[ -n "$identities" ] || fail "no Developer ID Application certificate in the keychain"
[ "$(echo "$identities" | wc -l)" -eq 1 ] || fail "more than one Developer ID Application certificate in the keychain"

scripts/build-macos-app.sh
version=$(plutil -extract CFBundleShortVersionString raw dist/Bloodshot.app/Contents/Info.plist)
name=Bloodshot-$version-macos-arm64
package=dist/$name.zip
rm -f "$package" "$package.sha256"

# A copy, so that dist/Bloodshot.app keeps the local signature and its permissions.
work=$(mktemp -d)
volume="Bloodshot $version"
disk=/Volumes/$volume
[ ! -e "$disk" ] || fail "eject \"$volume\" first"
trap 'hdiutil detach -quiet "$disk" 2>/dev/null || true; rm -rf "$work"' EXIT
stage=$work/stage
image=$work/$name.dmg
mkdir -p "$stage/.background"
icon=dist/Bloodshot.app/Contents/Resources/Bloodshot.icns
ditto dist/Bloodshot.app "$stage/Bloodshot.app"
# The local build has the identifier of the development version.
identifier=$(plutil -extract CFBundleIdentifier raw resources/macos/Info.plist)
plutil -replace CFBundleIdentifier -string "$identifier" "$stage/Bloodshot.app/Contents/Info.plist"
ln -s /Applications "$stage/Applications"
cp "$icon" "$stage/.VolumeIcon.icns"
codesign --force --options runtime --timestamp --sign "$identities" "$stage/Bloodshot.app"
codesign --verify --strict "$stage/Bloodshot.app"
codesign --display --verbose "$stage/Bloodshot.app" 2>&1 | grep -qxF "Identifier=$identifier" ||
    fail "the app is not signed as $identifier"

# The background of the window, for normal and Retina displays.
sips -s format tiff -z 400 660 resources/macos/disk-image.svg --out "$work/1x.tiff" >/dev/null
sips -s format tiff -z 800 1320 resources/macos/disk-image.svg --out "$work/2x.tiff" >/dev/null
sips -s dpiWidth 144 -s dpiHeight 144 "$work/2x.tiff" >/dev/null
tiffutil -cathidpicheck "$work/1x.tiff" "$work/2x.tiff" -out "$stage/.background/background.tiff" >/dev/null 2>&1

# The disk shows its icon only with the "has a custom icon" flag. The flag and the window have to be set
# while it is mounted. The window opens for a moment, and macOS may ask for permission to control Finder.
hdiutil create -quiet -volname "$volume" -srcfolder "$stage" -fs HFS+ -format UDRW "$work/disk.dmg"
hdiutil attach -quiet -noautoopen "$work/disk.dmg"
xattr -wx com.apple.FinderInfo 0000000000000000040000000000000000000000000000000000000000000000 "$disk"
osascript scripts/disk-image-layout.applescript "$volume"
[ -s "$disk/.DS_Store" ] || fail "Finder did not save the window"
rm -rf "$disk/.fseventsd"
sync
hdiutil detach -quiet "$disk"
hdiutil convert -quiet "$work/disk.dmg" -format UDZO -o "$image"
codesign --timestamp --sign "$identities" "$image"
codesign --verify --strict "$image"

if [ -n "$notarize" ]; then
    # notarytool can succeed for an image that Apple rejected; stapling then fails and stops here.
    xcrun notarytool submit "$image" --keychain-profile bloodshot-notary --wait
    xcrun stapler staple "$image"
    spctl --assess --type open --context context:primary-signature "$image"
    state="notarized"
else
    state="not notarized: for tests only"
fi

# The icon of the image file is not part of its bytes, so a plain download loses it. The zip keeps it.
osascript -l JavaScript - "$icon" "$image" >/dev/null <<'EOF'
ObjC.import("AppKit")
function run([icon, file]) {
    const image = $.NSImage.alloc.initWithContentsOfFile(icon)
    if (!$.NSWorkspace.sharedWorkspace.setIconForFileOptions(image, file, 0)) throw new Error("could not set the icon")
}
EOF
ditto -c -k --sequesterRsrc "$image" "$package"
(cd dist && shasum -a 256 "$name.zip" > "$name.zip.sha256")
echo "built $package ($state)"
