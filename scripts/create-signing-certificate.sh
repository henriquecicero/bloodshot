#!/bin/sh
# Copyright (C) 2026 Henrique Cícero
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Creates a self-signed certificate in the login keychain, so that macOS recognizes every local
# build as the same app and keeps its permissions. It is for development on this Mac only: other
# Macs don't trust it, and it is not added to the trusted certificates here either.
set -eu

name="Bloodshot Local Development"
if security find-certificate -c "$name" >/dev/null 2>&1; then
    echo "the certificate \"$name\" already exists"
    exit 0
fi

umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

cat > "$work/config" <<CONFIG
[req]
distinguished_name = subject
x509_extensions = extensions
prompt = no
[subject]
CN = $name
[extensions]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONFIG

password=$(/usr/bin/openssl rand -hex 24)
export password
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -config "$work/config" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -name "$name" -inkey "$work/key.pem" -in "$work/cert.pem" \
    -out "$work/identity.p12" -passout env:password

# -x keeps the key from being exported, and -T lets only codesign ask to use it.
security import "$work/identity.p12" -k "$(security login-keychain | tr -d ' "')" \
    -P "$password" -x -T /usr/bin/codesign
echo "created \"$name\""
