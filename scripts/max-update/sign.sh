#!/bin/bash
# Sign the archive and the feed in a separate job which never executes the app.
# For a local release use the dedicated Keychain account. CI reads the key on stdin.
set -euo pipefail
cd "${1:?directory containing Oru.zip}"
: "${MAX_BUILD_NUMBER:?}" "${MAX_SHA:?}" "${MAX_SIGN_TOOL:?}" "${MAX_PUBLIC_KEY:?}"
[[ "$MAX_BUILD_NUMBER" =~ ^[1-9][0-9]*$ && "$MAX_SHA" =~ ^[0-9a-f]{40}$ ]] || exit 1
version="1.0.$MAX_BUILD_NUMBER"
base="https://github.com/byte92/cra/releases/download/max-v$version"
key="${MAX_SPARKLE_PRIVATE_KEY:-}"
unset MAX_SPARKLE_PRIVATE_KEY
# Inspect only the archived plist, without launching or extracting the incoming app.
python3 -I - <<'PYTHON'
import os, plistlib, zipfile
with zipfile.ZipFile("Oru.zip") as z:
    entry = z.getinfo("Oru.app/Contents/Info.plist")
    if entry.file_size > 1024 * 1024:
        raise SystemExit("Unexpected plist size")
    info = plistlib.loads(z.read(entry))
number = os.environ["MAX_BUILD_NUMBER"]
expected = {
    "CFBundleIdentifier": "dk.kildahl.cra.dev", "CFBundleExecutable": "Oru",
    "CFBundleName": "Oru", "CFBundleDisplayName": "Oru",
    "CFBundleVersion": number, "CFBundleShortVersionString": "1.0." + number,
    "SUFeedURL": "https://github.com/byte92/cra/releases/latest/download/appcast.xml",
    "SUPublicEDKey": os.environ["MAX_PUBLIC_KEY"], "CraMaxUpdates": True,
    "SUVerifyUpdateBeforeExtraction": True, "SURequireSignedFeed": True,
    "SUEnableAutomaticChecks": True, "SUAutomaticallyUpdate": True,
    "LSMinimumSystemVersion": "14.0",
}
for k, v in expected.items():
    if info.get(k) != v:
        raise SystemExit("Unexpected value for " + k)
PYTHON
sign_update() {
    if [[ -n "$key" ]]; then
        printf '%s' "$key" | "$MAX_SIGN_TOOL" --ed-key-file - "$@"
    elif [[ -z "${GITHUB_ACTIONS:-}" ]]; then
        "$MAX_SIGN_TOOL" --account byte92-cra-max "$@"
    else
        echo 'Missing environment signing key.' >&2
        exit 1
    fi
}
signature="$(sign_update -p Oru.zip)"
sign_update --verify Oru.zip "$signature"
# Before publishing, verify against the public key embedded in the installed client too.
swift - "$MAX_PUBLIC_KEY" "$signature" <<'SWIFT'
import Foundation
import CryptoKit
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: CommandLine.arguments[1])!)
let archive = try Data(contentsOf: URL(fileURLWithPath: "Oru.zip"), options: .mappedIfSafe)
guard key.isValidSignature(Data(base64Encoded: CommandLine.arguments[2])!, for: archive) else { exit(1) }
SWIFT
# Republishing the same staged archive must regenerate the identical signed feed.
published="$(LC_ALL=C date -u -r "$(stat -f %m Oru.zip)" "+%a, %d %b %Y %H:%M:%S +0000")"
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Oru</title>
    <link>https://github.com/byte92/cra/releases</link>
    <item>
      <title>Oru $version</title>
      <pubDate>$published</pubDate>
      <sparkle:version>$MAX_BUILD_NUMBER</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<p>Oru $version · Apple Silicon</p><p>包含上游更新，保留 Max 自定义 OpenAI 兼容接口。</p><p><a href="https://github.com/byte92/cra/commits/$MAX_SHA">查看提交记录</a></p>]]></description>
      <enclosure url="$base/Oru.zip" type="application/octet-stream" length="$(stat -f %z Oru.zip)" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
sign_update appcast.xml
sign_update --verify appcast.xml
shasum -a 256 Oru.zip appcast.xml > SHA256SUMS.txt
