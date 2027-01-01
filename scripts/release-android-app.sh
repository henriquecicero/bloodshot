#!/bin/sh
# Copyright (C) 2026 Henrique Cícero
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds the package for an Android release in dist/, signed with the release key, with its checksum.
# Nothing is published. Before the first release, run scripts/create-android-key.sh.
set -eu
cd "$(dirname "$0")/.."

fail() { echo "$1" >&2; exit 1; }

key=$HOME/.android/bloodshot-release.p12
tools=${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/36.0.0
# A release has to match a commit, so that its source can be published next to it.
[ -z "$(git status --porcelain)" ] || fail "commit or stash the changes first"
[ -e "$key" ] || fail "missing $key: run scripts/create-android-key.sh, or restore the copy"
password=$(security find-generic-password -s bloodshot-android-key -w) || fail "no password for the key in the keychain"
export password

scripts/build-android-app.sh
version=$(sed -n 's/^ *version: "\([^"]*\)".*/\1/p' package.blood)
name=Bloodshot-$version-android-arm64.apk
package=dist/$name
rm -f "$package" "$package.sha256"
# The signature of the release key takes the place of the debug one.
"$tools/apksigner" sign --ks "$key" --ks-pass env:password --out "$package" dist/Bloodshot.apk
rm -f "$package.idsig"
"$tools/zipalign" -c -P 16 4 "$package"
certificates=$("$tools/apksigner" verify --print-certs "$package")
case "$certificates" in
    *"CN=Android Debug"*) fail "the package still has the debug signature" ;;
esac
echo "$certificates" | sed -n 's/^Signer #1 certificate SHA-256 digest/certificate/p'
(cd dist && shasum -a 256 "$name" > "$name.sha256")
echo "built $package"
