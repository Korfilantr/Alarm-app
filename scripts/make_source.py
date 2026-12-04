#!/usr/bin/env python3
"""Write an AltStore source JSON describing the IPA built in this run.

Usage: make_source.py <ipa> <version> <tag> <out>
"""
import json, os, sys, datetime

ipa, version, tag, out = sys.argv[1:5]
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
        "bundleIdentifier": "com.korfilantr.rise",
        "developerName": "Korfilantr",
        "subtitle": "Smart wake window, squats, check-ins",
        "localizedDescription": "Smart wake-up alarm: wakes you at a restless moment in your window, rings on iPhone and Apple Watch, and makes sure you stay up.",
        "iconURL": f"https://raw.githubusercontent.com/{repo}/{os.environ.get('GITHUB_SHA', 'main')}/assets/icon.png",
        "tintColor": "#FF8A00",
        "category": "utilities",
        "versions": [{
            "version": version,
            "buildVersion": os.environ.get("GITHUB_RUN_NUMBER", "1"),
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
