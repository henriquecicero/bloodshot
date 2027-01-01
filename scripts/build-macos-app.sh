#!/bin/sh
# Copyright (C) 2026 Henrique Cícero
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds dist/Bloodshot.app for local use only. It is signed with the certificate made by
# create-signing-certificate.sh, or ad hoc without one: then macOS asks for permissions again after
# every build.
# For a public release, see release-macos-app.sh.
set -eu
cd "$(dirname "$0")/.."

version=$(sed -n 's/^ *version: "\([^"]*\)".*/\1/p' package.blood)
[ -n "$version" ] || { echo "no version in package.blood" >&2; exit 1; }

# Built elsewhere and moved when complete: Finder keeps a blank icon for an app it sees half built.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app=$work/Bloodshot.app
contents=$app/Contents
mkdir -p "$contents/MacOS" "$contents/Resources"

blood build bloodshot.main -o "$contents/MacOS/Bloodshot"
cp resources/macos/Info.plist "$contents/Info.plist"
# An identifier of its own keeps its permissions and settings apart from those of an installed release.
plutil -replace CFBundleIdentifier -string com.puzzlezle.bloodshot.dev "$contents/Info.plist"
plutil -insert CFBundleShortVersionString -string "$version" "$contents/Info.plist"
plutil -insert CFBundleVersion -string "$version" "$contents/Info.plist"
cp LICENSE THIRD-PARTY-NOTICES.md "$contents/Resources/"
cp resources/help/help.html resources/icon/app-icon.svg "$contents/Resources/"

# Without the sizes below 64 pixels: macOS puts a gray frame around those, but not when it makes them
# itself from a larger one.
iconset=$work/Bloodshot.iconset
mkdir "$iconset"
render() { sips -s format png -z "$1" "$1" resources/icon/app-icon.svg --out "$iconset/icon_$2.png" >/dev/null; }
render 64 32x32@2x
for size in 128 256 512; do
    render "$size" "${size}x$size"
    render $((size * 2)) "${size}x$size@2x"
done
iconutil --convert icns "$iconset" --output "$contents/Resources/Bloodshot.icns"

certificate=$(security find-certificate -c "Bloodshot Local Development" -Z 2>/dev/null | sed -n 's/^SHA-1 hash: //p')
codesign --force --sign "${certificate:--}" "$app"
codesign --verify --strict "$app"
mkdir -p dist
rm -rf dist/Bloodshot.app
mv "$app" dist/Bloodshot.app
if [ -n "$certificate" ]; then signature="the local certificate"; else signature="an ad-hoc signature"; fi
echo "built dist/Bloodshot.app $version with $signature"
