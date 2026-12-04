#!/usr/bin/env python3
"""Write an AltStore source JSON describing the IPA built in this run.

The version and build number are read from the IPA itself, so the source can
never disagree with what AltStore downloads.

Usage: make_source.py <ipa> <tag> <out>
"""
import json, os, sys, datetime, plistlib, re, zipfile

ipa, tag, out = sys.argv[1:4]


def read_plists(path):
    """Return (main app Info.plist, list of watch app Info.plists) from the IPA."""
    main, watch = None, []
    with zipfile.ZipFile(path) as z:
        for name in z.namelist():
            if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name):
                main = plistlib.loads(z.read(name))
            elif re.fullmatch(r"Payload/[^/]+\.app/Watch/[^/]+\.app/Info\.plist", name):
                watch.append(plistlib.loads(z.read(name)))
    if main is None:
        sys.exit("No main app Info.plist found in IPA")
    return main, watch


info, watch_infos = read_plists(ipa)
version = info["CFBundleShortVersionString"]
build = info["CFBundleVersion"]
bundle_id = info["CFBundleIdentifier"]
for w in watch_infos:
    if (w["CFBundleShortVersionString"], w["CFBundleVersion"]) != (version, build):
        sys.exit(f"Watch app version {w['CFBundleShortVersionString']} ({w['CFBundleVersion']}) "
                 f"does not match iPhone app {version} ({build})")
print(f"IPA: {bundle_id} {version} ({build}), watch apps: {len(watch_infos)}")
repo = os.environ.get("GITHUB_REPOSITORY", "Korfilantr/Alarm-app")
base = f"https://github.com/{repo}"

source = {
    "name": "Rise",
    "identifier": "com.korfilantr.rise.source",
    "sourceURL": f"{base}/releases/latest/download/source.json",
    "subtitle": "Smart wake-up alarm for iPhone and Apple Watch",
    "iconURL": f"https://raw.githubusercontent.com/{repo}/{os.environ.get('GITHUB_SHA', 'main')}/assets/icon.png",
    "tintColor": "#FF8A00",
    "apps": [{
        "name": "Rise",
        "bundleIdentifier": bundle_id,
        "developerName": "Korfilantr",
        "subtitle": "Smart wake window, squats, check-ins",
        "localizedDescription": "Smart wake-up alarm: wakes you at a restless moment in your window, rings on iPhone and Apple Watch, and makes sure you stay up.",
        "iconURL": f"https://raw.githubusercontent.com/{repo}/{os.environ.get('GITHUB_SHA', 'main')}/assets/icon.png",
        "tintColor": "#FF8A00",
        "category": "utilities",
        "versions": [{
            "version": version,
            "buildVersion": build,
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": f"Build {tag}",
            "downloadURL": f"{base}/releases/download/{tag}/Rise.ipa",
            "size": os.path.getsize(ipa),
            "minOSVersion": "26.0",
        }],
        "appPermissions": {
            "entitlements": [],
            "privacy": {
                "NSAlarmKitUsageDescription": "Rise schedules your wake-up alarms so they ring through silent mode and Focus.",
                "NSMotionUsageDescription": "Rise reads wrist motion during your wake window to find a restless moment to wake you.",
            },
        },
    }],
    "news": [],
}

with open(out, "w") as f:
    json.dump(source, f, indent=2)
print(f"Wrote {out}")
