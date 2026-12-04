# Rise

Smart wake-up alarm for iPhone and Apple Watch, distributed through an AltStore source.

**AltStore source:** `https://github.com/Korfilantr/Alarm-app/releases/latest/download/source.json`

## What it does

- **Smart window** (up to 30 min, a watchOS limit): the watch app runs a smart-alarm session, scores wrist movement in 30-second epochs and rings at the first restless moment, never later than the wake time.
- **Rings everywhere**: iPhone alarms use AlarmKit, so they break through silent mode and Focus and mirror to the watch.
- **Morning routine**: lights on through a Shortcut (by name), squats counted by the camera (Vision body pose, on-device), the phone held at the chest, or the watch.
- **Stay up**: stopping the alarm doesn't end the morning. A guard alarm comes back until the routine is done, plus a backup alarm after the wake time. After the routine, check-in notifications (mirrored to the watch) escalate to a full alarm if not acknowledged within the grace time.
- **Routines** with their own times, days and settings; schedule as one routine or alternating weekly (week A / week B); skip the next alarm; history of every morning.

## Builds

Every push builds on GitHub Actions (macOS runner, XcodeGen + xcodebuild, unsigned) and publishes a release with:

- `Rise.ipa`: the iPhone app. This is what the AltStore source points at. It has **no embedded watch app**, because AltStore's signer only provisions `PlugIns/` and crashes on a nested `Watch/` app.
- `Rise-with-Watch.ipa`: the same app plus the Apple Watch app, for signers that support watch apps.
- `source.json`: generated from the IPA itself, so versions always match.
