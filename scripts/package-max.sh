#!/bin/bash
# Build the Apple silicon Max channel without touching build/Cra.app or a running Oru.
# Supply MAX_VERSION, MAX_BUILD_NUMBER and MAX_PUBLIC_KEY. Signing the update zip is
# a separate operation. The app build receives only Sparkle's public key.
set -euo pipefail
cd "$(dirname "$0")/.."

[ "$(uname -m)" = arm64 ] || { echo "Max packages require an Apple silicon Mac." >&2; exit 1; }
python3 -I - <<'PY'
import base64, binascii, os, plistlib, re, sys

if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", os.getenv("MAX_VERSION", "")):
    sys.exit("MAX_VERSION must have three numeric components.")
if not re.fullmatch(r"[1-9][0-9]*", os.getenv("MAX_BUILD_NUMBER", "")):
    sys.exit("MAX_BUILD_NUMBER must be a positive integer.")
key = os.getenv("MAX_PUBLIC_KEY", "")
try:
    decoded = base64.b64decode(key, validate=True)
except (ValueError, binascii.Error):
    decoded = b""
if len(decoded) != 32 or base64.b64encode(decoded).decode() != key:
    sys.exit("MAX_PUBLIC_KEY must be a base64-encoded 32-byte Sparkle public key.")
with open("resources/Info.plist", "rb") as f:
    if key == plistlib.load(f)["SUPublicEDKey"]:
        sys.exit("Max needs its own Sparkle signing key.")
PY

mkdir -p build
stage="$(mktemp -d "$PWD/build/.max-package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
# Use the release compiler, but let build.sh omit the official feed and use its
# Xcode 26 icon fallback when the runner lacks Xcode 27.
unset CRA_RELEASE CRA_ENGINE_TEST CRA_INSTALL_DIR CRA_SIGN_IDENTITY CRA_PROVISIONING_PROFILE CRA_GOOGLE_API_KEY
CRA_ARCH=arm64 CRA_APP_OUTPUT_DIR="$stage" CRA_BUNDLE_ID=dk.kildahl.cra.dev \
    CRA_VERSION="$MAX_VERSION" CRA_BUILD="$MAX_BUILD_NUMBER" scripts/build.sh release

app="$stage/Oru.app"
mv "$stage/Cra.app" "$app"
mv "$app/Contents/MacOS/Cra" "$app/Contents/MacOS/Oru"
# Older external tool registrations may still call this executable after an in-place update.
ln -s Oru "$app/Contents/MacOS/CraDev"
python3 -IB scripts/max-update/brand.py "$app"
codesign --force --sign - --entitlements resources/Cra.entitlements "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/Oru.zip"

# Only replace packaging outputs after every step has succeeded. A user may
# have launched the last output directly instead of copying it to Applications.
out="$PWD/build/max-dist"
mkdir -p "$out"
if [ -d "$out/Oru.app" ]; then
    if ps -axo comm= | grep -Fx "$out/Oru.app/Contents/MacOS/Oru" >/dev/null; then
        echo "The previous package in $out is running. Quit that copy before packaging." >&2
        exit 1
    fi
    mv "$out/Oru.app" "$stage/previous.app"
fi
mv "$app" "$out/"
mv -f "$stage/Oru.zip" "$out/"
echo "Packaged Oru $MAX_VERSION ($MAX_BUILD_NUMBER) in $out"
