# Rise

Smart wake-up alarm for iPhone and Apple Watch, distributed as a sideloaded app through an AltStore source.

**AltStore source:** `https://github.com/Korfilantr/Alarm-app/releases/latest/download/source.json`

Every push builds an unsigned IPA on GitHub Actions (macOS runner, XcodeGen + xcodebuild), publishes it as a release, and regenerates the source JSON. AltStore signs it on device.

Current state: test build that checks AlarmKit on the iPhone and the smart-alarm session on the watch.
