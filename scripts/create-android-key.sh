#!/bin/sh
# Copyright (C) 2026 Henrique Cícero
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Creates the key that signs every public release of the Android app, once. Android accepts an update only
# with the same key, so both the file and its password need a copy outside this Mac. A lost key cannot be
# replaced: every user would have to uninstall the app first.
#
# The password is random and goes to the login keychain, without being shown. To copy it for the backup:
#   security find-generic-password -s bloodshot-android-key -w | pbcopy
set -eu

key=$HOME/.android/bloodshot-release.p12
service=bloodshot-android-key
[ ! -e "$key" ] || { echo "$key already exists" >&2; exit 1; }
if security find-generic-password -s "$service" >/dev/null 2>&1; then
    echo "the keychain already has a password for $service" >&2
    exit 1
fi

umask 077
mkdir -p "$(dirname "$key")"
password=$(/usr/bin/openssl rand -hex 24)
export password
keytool -genkeypair -keystore "$key" -storetype PKCS12 -storepass:env password -alias bloodshot \
    -keyalg RSA -keysize 4096 -sigalg SHA256withRSA -validity 18250 -dname "CN=Bloodshot" 2>/dev/null
# Through the standard input, because other programs can read the arguments.
echo "add-generic-password -s $service -a bloodshot -w $password" | security -i
[ "$(security find-generic-password -s "$service" -w)" = "$password" ] || {
    rm -f "$key"
    echo "could not save the password in the keychain" >&2
    exit 1
}
echo "created $key"
echo "copy the file and its password to a safe place outside this Mac"
