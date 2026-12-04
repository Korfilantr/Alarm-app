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

privacy = {k: v for k, v in info.items() if k.endswith("UsageDescription")}
icon = f"https://raw.githubusercontent.com/{repo}/{os.environ.get('GITHUB_SHA', 'main')}/assets/icon.png"
size = os.path.getsize(ipa)
date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
download = f"{base}/releases/download/{tag}/Rise.ipa"
notes = (os.environ.get("RELEASE_NOTES") or f"Build {tag}").strip().splitlines()[0]

# Same shape as the Throwback source that installs fine in Damir's AltStore,
# including the legacy top-level version fields older AltStore versions read.
source = {
    "name": "Rise",
    "identifier": "com.korfilantr.rise.source",
    "subtitle": "Smart wake-up alarm for iPhone and Apple Watch.",
    "description": "Builds of Rise for AltStore. Add this source to get updates in AltStore.",
    "website": base,
    "sourceURL": f"{base}/releases/latest/download/source.json",
    "iconURL": icon,
    "tintColor": "#FF8A00",
    "nsfw": False,
    "featuredApps": [bundle_id],
    "apps": [{
        "name": "Rise",
        "bundleIdentifier": bundle_id,
        "developerName": "Korfilantr",
        "subtitle": "Wake at a restless moment, then actually get up.",
        "localizedDescription": (
            "Rise is a smart alarm for iPhone and Apple Watch.\n\n"
            "• Smart window: your watch wakes you at a restless moment before your wake time\n"
            "• Rings on iPhone and Apple Watch through silent mode and Focus (AlarmKit)\n"
            "• Morning routine: lights on via your Shortcut, squats counted by camera, phone or watch\n"
            "• Go back to bed and the alarm comes back; quiet check-ins afterwards escalate if missed\n"
            "• Routines for alternating weeks, history of every morning\n\n"
            "This AltStore build is the iPhone app. The Apple Watch app is in Rise-with-Watch.ipa on the GitHub release."
        ),
        "iconURL": icon,
        "tintColor": "#FF8A00",
        "category": "utilities",
        "versions": [{
            "version": version,
            "buildVersion": build,
            "date": date,
            "localizedDescription": notes,
            "downloadURL": download,
            "size": size,
            "minOSVersion": info.get("MinimumOSVersion", "26.0"),
        }],
        "appPermissions": {
            "entitlements": [],
            "privacy": privacy,
        },
        "version": version,
        "versionDate": date,
        "versionDescription": notes,
        "downloadURL": download,
        "size": size,
    }],
    "news": [],
}

with open(out, "w") as f:
    json.dump(source, f, indent=2)
print(f"Wrote {out}")
