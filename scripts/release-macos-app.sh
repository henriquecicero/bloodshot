#!/bin/sh
# Copyright (C) 2026 Henrique Cícero
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds the disk image for a macOS release in dist/, with its checksum. Nothing is published.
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
image=dist/Bloodshot-$version-macos-arm64.dmg
rm -f "$image" "$image.sha256"

# A copy, so that dist/Bloodshot.app keeps the local signature and its permissions.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto dist/Bloodshot.app "$stage/Bloodshot.app"
ln -s /Applications "$stage/Applications"
codesign --force --options runtime --timestamp --sign "$identities" "$stage/Bloodshot.app"
codesign --verify --strict "$stage/Bloodshot.app"

hdiutil create -quiet -volname "Bloodshot $version" -srcfolder "$stage" -fs HFS+ -format UDZO "$image"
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

# After stapling, which changes the file.
(cd dist && shasum -a 256 "$(basename "$image")" > "$(basename "$image").sha256")
echo "built $image ($state)"
