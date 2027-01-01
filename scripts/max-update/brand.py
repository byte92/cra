"""Apply the Max release name to a staged app, leaving upstream resources and profiles alone."""
import os
import plistlib
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import l10n


NAME = re.compile(r"(?<![A-Za-z0-9_/])Cra(?![A-Za-z0-9_])")
# These refer to upstream services, attribution, or the actual on-disk sync folder.
UPSTREAM = (
    "Cra Help", "Support Cra", "Sponsor Cra", "Star Cra on GitHub", "Join the Cra Discord", "Share Cra",
    "Thanks for sharing Cra", "Cra is free and open source", "Cra is open source under",
    "Here’s a link to download Cra", "Copy or share a link that helps a friend move from Arc to Cra",
    "Help improve Cra", "Send anonymous data to Cra", "How Cra handles your data",
    "Learn more about your data on Cra", "A daily anonymous count.", "Cra’s own lists", "Cra’s lists still",
)


def app_text(key):
    return (NAME.search(key) and not key.startswith(UPSTREAM)
            and "crabrowser" not in key and "“Cra” folder" not in key)


def rename(value, code="en"):
    value = NAME.sub("Oru", value)
    # The name now starts with a vowel and ends in a rounded vowel.
    if code == "fr":
        value = re.sub(r"\b([Dd])e Oru", r"\1’Oru", value)
        value = re.sub(r"\b([Ll]orsqu|[Qq]u)e Oru", r"\1’Oru", value)
    elif code == "tr":
        value = value.replace("Oru’yı", "Oru’yu").replace("Oru’nın", "Oru’nun")
    return value


def localize(resources):
    # Keep the lookup keys intact. Only rewrite known UI templates, never page titles or user data.
    keys = [key for key, entry in l10n.keys().items()
            if "mac" in entry.platforms and entry.kind != "plural" and app_text(key)]
    languages = ["en"] + [code for code, platforms in l10n.shipped().items() if "mac" in platforms]
    for code in languages:
        folder = resources / "l10n" / (code + ".lproj")
        translations = {}
        for key, value, _ in l10n.language_entries(code):
            translations.setdefault(key, value)
        overrides = {}
        for key in keys:
            value = translations.get(key, key)
            overrides[key] = rename(value if l10n.fits(value, key) else key, code)
        (folder / "Oru.strings").write_bytes(plistlib.dumps(overrides, fmt=plistlib.FMT_BINARY))

        # Foundation reads the plural forms and permission prompts directly.
        plurals = folder / "Localizable.stringsdict"
        if plurals.exists():
            xml = plurals.read_text(encoding="utf-8")
            xml = re.sub(r"<string>.*?</string>", lambda m: rename(m.group(), code), xml, flags=re.S)
            plurals.write_text(xml, encoding="utf-8")
        prompts = resources / folder.name / "InfoPlist.strings"
        if prompts.exists():
            prompts.write_text(rename(prompts.read_text(encoding="utf-8"), code), encoding="utf-8")


contents = Path(sys.argv[1]) / "Contents"
plist = contents / "Info.plist"

with plist.open("rb") as f:
    info = plistlib.load(f)
if (info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"]) != (
        "dk.kildahl.cra.dev", os.environ["MAX_VERSION"], os.environ["MAX_BUILD_NUMBER"]):
    sys.exit("The build does not match the Max release.")
for key in ("CFBundleURLTypes", "CFBundleDocumentTypes", "UTExportedTypeDeclarations"):
    info.pop(key, None)
for key in info:
    if key.endswith("UsageDescription"):
        info[key] = rename(info[key])
info.update(
    CFBundleExecutable="Oru", CFBundleName="Oru", CFBundleDisplayName="Oru",
    CraMaxUpdates=True, SUFeedURL="https://github.com/byte92/cra/releases/latest/download/appcast.xml",
    SUPublicEDKey=os.environ["MAX_PUBLIC_KEY"], SUVerifyUpdateBeforeExtraction=True, SURequireSignedFeed=True,
    SUEnableAutomaticChecks=True, SUAutomaticallyUpdate=True, SUAllowsAutomaticUpdates=True,
    SUScheduledCheckInterval=3600,
)
with plist.open("wb") as f:
    plistlib.dump(info, f, sort_keys=False)
localize(contents / "Resources")
