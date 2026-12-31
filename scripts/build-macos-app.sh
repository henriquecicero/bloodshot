#!/bin/sh
# Copyright (C) 2026 Henrique Cícero
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds dist/Bloodshot.app for local use only. It is signed with the certificate made by
# create-signing-certificate.sh, or ad hoc without one: then macOS asks for permissions again after
# every build.
# A public release needs a Developer ID signature and notarization.
set -eu
cd "$(dirname "$0")/.."

version=$(sed -n 's/^ *version: "\([^"]*\)".*/\1/p' package.blood)
[ -n "$version" ] || { echo "no version in package.blood" >&2; exit 1; }

app=dist/Bloodshot.app
contents=$app/Contents
rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Resources"

blood build bloodshot.main -o "$contents/MacOS/Bloodshot"
cp resources/macos/Info.plist "$contents/Info.plist"
plutil -insert CFBundleShortVersionString -string "$version" "$contents/Info.plist"
plutil -insert CFBundleVersion -string "$version" "$contents/Info.plist"
cp LICENSE "$contents/Resources/LICENSE"

certificate=$(security find-certificate -c "Bloodshot Local Development" -Z 2>/dev/null | sed -n 's/^SHA-1 hash: //p')
codesign --force --sign "${certificate:--}" "$app"
codesign --verify --strict "$app"
if [ -n "$certificate" ]; then signature="the local certificate"; else signature="an ad-hoc signature"; fi
echo "built $app $version with $signature"
