#!/bin/sh
# Copyright (C) 2026 Henrique Cícero
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks and builds dist/Bloodshot.apk for local use only. It is signed with the debug key that Android
# tools share, so it can never update a public release.
# Needs JDK 17 and, in ANDROID_HOME, the platform, build tools and NDK named below.
set -eu
cd "$(dirname "$0")/.."

sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
platform=$sdk/platforms/android-36/android.jar
tools=$sdk/build-tools/36.0.0
export ANDROID_NDK_HOME="$sdk/ndk/28.2.13676358"
clang=$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android28-clang
key=$HOME/.android/debug.keystore
for needed in "$platform" "$tools/aapt2" "$clang" "$key"; do
    [ -e "$needed" ] || { echo "missing $needed" >&2; exit 1; }
done

read_field() { sed -n "s/^ *$1: \"\([^\"]*\)\".*/\1/p" package.blood; }
version=$(read_field version)
toolchain=$(read_field toolchain)
# 1.2.3 becomes 10203: Android compares versions by this number.
code=$(echo "$version" | awk -F. 'NF == 3 { print $1 * 10000 + $2 * 100 + $3 }')
[ -n "$code" ] || { echo "no version in package.blood" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The Android part is a package of its own, with the same core: a package links for every system or none.
package=$work/package
mkdir -p "$package/src/platform/android"
cp -R src/core "$package/src/core"
cp src/platform/android/*.blood "$package/src/platform/android/"
cat > "$package/package.blood" <<PACKAGE
Package {
    name: "bloodshot"
    version: "$version"
    src: "src"
    toolchain: "$toolchain"
    ffi: Ffi {
        symbols: [
            "bloodshot_android_deliver"
            "bloodshot_android_end"
            "bloodshot_android_quit_choices"
            "bloodshot_android_start"
        ]
    }
}
PACKAGE
libraries=$work/lib/arm64-v8a
mkdir -p "$libraries"
(
    cd "$package"
    blood check
    blood lint
    blood test
    blood build . --emit cdylib --target android-arm64 --emit-header "$work/bloodshot.h" -o "$libraries/libbloodshot.so"
)
"$clang" -shared -fPIC -std=c17 -Wall -Wextra -Werror -Wl,-z,max-page-size=16384 -I "$work" \
    src/platform/android/jni.c -L "$libraries" -lbloodshot -o "$libraries/libbloodshot_jni.so"

# The artwork of the icon without its tile, which Android cuts in the shape of the device.
mkdir -p "$work/res/drawable-xxxhdpi"
sed -e '/<rect x="10[03]"/d' -e '1s/viewBox="[^"]*"/viewBox="-106 -106 1236 1236"/' \
    resources/icon/app-icon.svg > "$work/foreground.svg"
sips -s format png -z 432 432 "$work/foreground.svg" \
    --out "$work/res/drawable-xxxhdpi/ic_launcher_foreground.png" >/dev/null

"$tools/aapt2" compile --dir resources/android/res -o "$work/resources.zip"
"$tools/aapt2" compile --dir "$work/res" -o "$work/icon.zip"
mkdir "$work/assets"
cp LICENSE THIRD-PARTY-NOTICES.md "$work/assets/"
"$tools/aapt2" link -I "$platform" --manifest resources/android/AndroidManifest.xml -A "$work/assets" \
    --min-sdk-version 28 --target-sdk-version 36 --version-code "$code" --version-name "$version" \
    --java "$work/generated" -o "$work/unaligned.apk" "$work/resources.zip" "$work/icon.zip"
find src/platform/android/java "$work/generated" -name '*.java' > "$work/sources"
javac -Xlint:all,-options -Werror -source 11 -target 11 -classpath "$platform" -d "$work/classes" "@$work/sources"
find "$work/classes" -name '*.class' > "$work/classes.list"
"$tools/d8" --release --min-api 28 --lib "$platform" --output "$work" "@$work/classes.list"

(cd "$work" && zip -q unaligned.apk classes.dex && zip -q -0 unaligned.apk lib/arm64-v8a/*.so)
"$tools/zipalign" -P 16 4 "$work/unaligned.apk" "$work/Bloodshot.apk"
# The password of the debug key is public, and the same everywhere.
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android "$work/Bloodshot.apk"
"$tools/apksigner" verify "$work/Bloodshot.apk"
mkdir -p dist
mv "$work/Bloodshot.apk" dist/Bloodshot.apk
echo "built dist/Bloodshot.apk $version with the debug key"
