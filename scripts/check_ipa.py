#!/usr/bin/env python3
"""Sanity-check the built IPAs against what AltStore accepts.

Mirrors the layout of a known-good AltStore app: Payload/<App>.app with an
icon in Info.plist, consistent versions, and (for the AltStore IPA) no nested
Watch/ app, which AltStore's signer cannot provision.

Usage: check_ipa.py <altstore.ipa> [<with-watch.ipa>]
"""
import plistlib, re, sys, zipfile

errors = []


def plists(path):
    main, watch = None, []
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        for n in names:
            if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n):
                main = plistlib.loads(z.read(n))
            elif re.fullmatch(r"Payload/[^/]+\.app/Watch/[^/]+\.app/Info\.plist", n):
                watch.append(plistlib.loads(z.read(n)))
    return names, main, watch


def check(path, expect_watch):
    names, main, watch = plists(path)
    tag = path
    if main is None:
        errors.append(f"{tag}: no Payload/*.app/Info.plist")
        return
    for key in ("CFBundleIdentifier", "CFBundleExecutable", "CFBundleShortVersionString", "CFBundleVersion"):
        if not main.get(key):
            errors.append(f"{tag}: Info.plist missing {key}")
    exe = main.get("CFBundleExecutable")
    if exe and not any(n.endswith(f".app/{exe}") for n in names):
        errors.append(f"{tag}: executable {exe} not in bundle")
    if not main.get("CFBundleIcons"):
        errors.append(f"{tag}: no CFBundleIcons (app icon missing)")
    if not any(n.endswith(".app/Assets.car") for n in names):
        errors.append(f"{tag}: no Assets.car")
    has_watch_dir = any("/Watch/" in n for n in names)
    if expect_watch and not watch:
        errors.append(f"{tag}: expected an embedded watch app")
    if not expect_watch and has_watch_dir:
        errors.append(f"{tag}: contains Watch/, which crashes AltStore's signer")
    for w in watch:
        if (w.get("CFBundleShortVersionString"), w.get("CFBundleVersion")) != (main["CFBundleShortVersionString"], main["CFBundleVersion"]):
            errors.append(f"{tag}: watch app version differs from iPhone app")
        if w.get("WKCompanionAppBundleIdentifier") != main["CFBundleIdentifier"]:
            errors.append(f"{tag}: watch app companion ID doesn't match")
    print(f"{tag}: {main['CFBundleIdentifier']} {main['CFBundleShortVersionString']} ({main['CFBundleVersion']}), "
          f"watch apps: {len(watch)}, files: {len(names)}")


check(sys.argv[1], expect_watch=False)
if len(sys.argv) > 2:
    check(sys.argv[2], expect_watch=True)

if errors:
    print("\n".join("ERROR: " + e for e in errors))
    sys.exit(1)
print("IPA checks passed")
