#!/bin/bash
# Exercise real ad-hoc signing and archive extraction with a tiny stand-in for
# the Swift + Chromium build. No release credentials, network or running app.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(uname -m)" = arm64 ] || { echo "Max package: skipped (Apple silicon only)"; exit 0; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/scripts/max-update" "$tmp/resources" "$tmp/build/CraDev.app" "$tmp/build/Cra.app"
cp scripts/package-max.sh "$tmp/scripts/"
cp resources/Info.plist resources/Cra.entitlements "$tmp/resources/"
ln -s "$PWD/scripts/max-update/brand.py" "$tmp/scripts/max-update/brand.py"
cp -R resources/l10n "$tmp/resources/"
cd "$tmp"
cat > scripts/build.sh <<'BUILD'
#!/bin/bash
set -euo pipefail
[ "$1" = release ] && [ "$CRA_ARCH" = arm64 ] && [ -z "${CRA_RELEASE:-}" ] || exit 1
[ -z "${CRA_GOOGLE_API_KEY:-}${CRA_INSTALL_DIR:-}${CRA_ENGINE_TEST:-}${CRA_SIGN_IDENTITY:-}" ] || exit 1
app="$CRA_APP_OUTPUT_DIR/Cra.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/zh-Hans.lproj"
cp -R resources/l10n "$app/Contents/Resources/"
printf 'original icon' > "$app/Contents/Resources/AppIcon.icns"
echo '"NSAppDataUsageDescription" = "允许 Cra 访问";' > "$app/Contents/Resources/zh-Hans.lproj/InfoPlist.strings"
sed -e "s/__VERSION__/$CRA_VERSION/" -e "s/__BUILD__/$CRA_BUILD/" resources/Info.plist > "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $CRA_BUNDLE_ID" -c 'Delete :SUFeedURL' "$app/Contents/Info.plist"
echo 'int main(void) { return 0; }' | cc -x c - -o "$app/Contents/MacOS/Cra"
codesign --force --sign - "$app"
BUILD
chmod +x scripts/build.sh
export MAX_VERSION=1.0.123 MAX_BUILD_NUMBER=123 MAX_PUBLIC_KEY=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=
export CRA_RELEASE=1 CRA_ENGINE_TEST=1 CRA_GOOGLE_API_KEY=example CRA_INSTALL_DIR=/unused CRA_SIGN_IDENTITY=unused

reject() {
    if env "$1" scripts/package-max.sh > "$tmp/result" 2>&1; then
        echo "Accepted invalid ${1%%=*}" >&2
        exit 1
    fi
    grep -F "$2" "$tmp/result" >/dev/null || { cat "$tmp/result"; exit 1; }
}
reject 'MAX_VERSION=1.2.3/foo' MAX_VERSION
reject 'MAX_BUILD_NUMBER=0' MAX_BUILD_NUMBER
reject 'MAX_PUBLIC_KEY=not-a-key' MAX_PUBLIC_KEY
reject "MAX_PUBLIC_KEY=$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' resources/Info.plist)" 'own Sparkle'

scripts/package-max.sh
test ! -e build/Cra.app/Contents && test ! -e build/CraDev.app/Contents || exit 1
codesign --verify --deep --strict build/max-dist/Oru.app
ditto -x -k build/max-dist/Oru.zip unpacked
app=unpacked/Oru.app
codesign --verify --deep --strict "$app"
test -x "$app/Contents/MacOS/Oru"
python3 -I - "$app/Contents/Info.plist" <<'PY'
import os, plistlib, sys
from pathlib import Path

resources = Path(sys.argv[1]).parent / "Resources"
assert (resources / "AppIcon.icns").read_bytes() == b"original icon"
assert (resources.parent / "MacOS/CraDev").samefile(resources.parent / "MacOS/Oru")
assert "允许 Oru 访问" in (resources / "zh-Hans.lproj/InfoPlist.strings").read_text(encoding="utf-8")
en = resources / "l10n/en.lproj"
zh = resources / "l10n/zh-Hans.lproj"
english = plistlib.loads((en / "Oru.strings").read_bytes())
chinese = plistlib.loads((zh / "Oru.strings").read_bytes())
assert english["Cra"] == "Oru" and english["About Cra"] == "About Oru"
assert chinese["About Cra"] == "关于 Oru" and chinese["Quit Cra"] == "退出 Oru"
assert chinese["Automatically update Cra"] == "自动更新 Oru"
french = plistlib.loads((resources / "l10n/fr.lproj/Oru.strings").read_bytes())
turkish = plistlib.loads((resources / "l10n/tr.lproj/Oru.strings").read_bytes())
assert "d’Oru" in french["About Cra"] and "Oru’yu" in turkish["Automatically update Cra"]
for key in ("Crash reports", "Cra Help", "Share Cra", "Support Cra…", "Send anonymous data to Cra"):
    assert key not in english and key not in chinese, key
plural = plistlib.loads((en / "Localizable.stringsdict").read_bytes())
assert "Oru froze" in str(plural["Cra froze %lld times for a second or more"])

with open(sys.argv[1], "rb") as file:
    p = plistlib.load(file)
assert p["CFBundleIconFile"] == "AppIcon"
assert p["NSAppDataUsageDescription"].startswith("Oru ")
assert p["CFBundleIdentifier"] == "dk.kildahl.cra.dev"
assert p["CFBundleExecutable"] == p["CFBundleName"] == p["CFBundleDisplayName"] == "Oru"
assert p["CFBundleVersion"] == os.environ["MAX_BUILD_NUMBER"]
assert p["CFBundleShortVersionString"] == os.environ["MAX_VERSION"]
assert p["SUFeedURL"] == "https://github.com/byte92/cra/releases/latest/download/appcast.xml"
assert p["SUPublicEDKey"] == os.environ["MAX_PUBLIC_KEY"]
assert p["SUScheduledCheckInterval"] == 3600
for key in ("CraMaxUpdates", "SUEnableAutomaticChecks", "SUAutomaticallyUpdate", "SUAllowsAutomaticUpdates",
            "SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed"):
    assert p[key] is True, key
for key in ("CFBundleURLTypes", "CFBundleDocumentTypes", "UTExportedTypeDeclarations", "CraGoogleAPIKey"):
    assert key not in p, key
PY
echo "Max package: validated inputs, isolated build, signed bundle, archived identity and update settings"
