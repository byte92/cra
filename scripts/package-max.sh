#!/bin/bash
# Build the Apple silicon Max channel without touching build/Cra.app or a running CraDev.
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

app="$stage/CraDev.app"
mv "$stage/Cra.app" "$app"
mv "$app/Contents/MacOS/Cra" "$app/Contents/MacOS/CraDev"
# Match dev.sh's identity, profile and URL registration. Plist values are defaults,
# so the user's existing update preferences take precedence.
python3 -I - "$app/Contents/Info.plist" <<'PY'
import os, plistlib, sys

with open(sys.argv[1], "rb") as f:
    info = plistlib.load(f)
if (info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"]) != (
        "dk.kildahl.cra.dev", os.environ["MAX_VERSION"], os.environ["MAX_BUILD_NUMBER"]):
    sys.exit("The build does not match the Max release.")
for key in ("CFBundleURLTypes", "CFBundleDocumentTypes", "UTExportedTypeDeclarations"):
    info.pop(key, None)
info.update(
    CFBundleExecutable="CraDev", CFBundleName="CraDev", CFBundleDisplayName="CraDev",
    CraMaxUpdates=True, SUFeedURL="https://github.com/byte92/cra/releases/latest/download/appcast.xml",
    SUPublicEDKey=os.environ["MAX_PUBLIC_KEY"], SUVerifyUpdateBeforeExtraction=True, SURequireSignedFeed=True,
    SUEnableAutomaticChecks=True, SUAutomaticallyUpdate=True, SUAllowsAutomaticUpdates=True,
    SUScheduledCheckInterval=3600,
)
with open(sys.argv[1], "wb") as f:
    plistlib.dump(info, f, sort_keys=False)
PY
codesign --force --sign - --entitlements resources/Cra.entitlements "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/CraDev.zip"

# Only replace packaging outputs after every step has succeeded. A user may
# have launched the last output directly instead of copying it to Applications.
out="$PWD/build/max-dist"
mkdir -p "$out"
if [ -d "$out/CraDev.app" ]; then
    if ps -axo comm= | grep -Fx "$out/CraDev.app/Contents/MacOS/CraDev" >/dev/null; then
        echo "The previous package in $out is running. Quit that copy before packaging." >&2
        exit 1
    fi
    mv "$out/CraDev.app" "$stage/previous.app"
fi
mv "$app" "$out/"
mv -f "$stage/CraDev.zip" "$out/"
echo "Packaged CraDev $MAX_VERSION ($MAX_BUILD_NUMBER) in $out"
