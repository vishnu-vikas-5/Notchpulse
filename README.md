# Notchpulse

**Your Mac's control center, right in the notch.**

Notchpulse is a native macOS app (Swift, SwiftUI and AppKit, no Electron, no web views) that lives in the notch, or in a small pill at the top center on Macs without one. It shows your Mac's temperature and health, controls music, and handles reminders, alarms and timers. Battery efficiency is the top requirement: see [PERFORMANCE.md](PERFORMANCE.md).

- `app/`: the macOS app (Swift Package, macOS 14+, Apple Silicon first, Intel best effort)
- `web/`: the landing page (static HTML), live at https://notchpulse.vercel.app
- [VERIFY.md](VERIFY.md): what to check on a real Mac (sensors, notch placement, permissions, alarm sound)
- [PERFORMANCE.md](PERFORMANCE.md): battery design and how to measure it with Instruments

## Features

- **Health:** CPU, GPU, SSD and battery temperatures where available, history graph (5 to 60 min), thermal state (Cool/Warm/Hot), fan speed, top 3 CPU-heavy processes with confirmed Quit, battery health, cycles, watts, time remaining and charger wattage, charge-protection notification, plugged-in-at-100% reminder and heat alert.
- **Music:** Apple Music and Spotify through compiled AppleScript (title, artist, artwork for Music, progress, seek, volume, transport). Any other app through system media keys. Optional, off-by-default MediaRemote Now Playing reader. Equalizer beside the notch.
- **Reminders, alarms and timers:** natural-language quick add, snooze, edit and complete; one-time and weekday alarms with sound and snooze; timers, stopwatch and Pomodoro. Optional two-way sync with Apple Reminders.
- **Calendar peek:** next event, countdown and a Join button for Zoom, Meet and Teams links.
- **Extras (each optional):** clipboard history, file shelf, quick notes, system mini-view. Drag a file from the shelf into any app (WhatsApp, Mail, Finder) to share it, or right-click for Share and Copy.
- **Battery:** your Mac's and your iPhone's battery as two rings, with a bolt while plugged in, red at 20% or below on battery. Plug the Mac in and the notch opens for about two seconds while its ring fills. The iPhone's level comes from a small file that a Scriptable widget saves to iCloud Drive (see `scripts/scriptable/`), shown with its age ("10 min ago") and dimmed after an hour. Turn it off in Settings > Modules.
- **Your notch, your way:** choose what sits left and right of the notch (temperature, battery, music, timer, automatic or nothing) in Settings > Notch.
- **Keyboard shortcuts:** ⌃⌥N opens or closes the notch from any app, ⌃⌥1 to ⌃⌥6 jump straight to a feature, and inside the panel 1–6, ← →, Esc and ⌘, work. Change them in Settings > Shortcuts.

## Build and run

Requirements: macOS 14 or later and Xcode 15 or later (or the Command Line Tools with Swift 5.9+).

```sh
cd app
./scripts/build-app.sh          # universal build, ad-hoc signed, into app/dist/Notchpulse.app
open dist/Notchpulse.app
```

`ARCHS=arm64 ./scripts/build-app.sh` builds for Apple Silicon only, which is faster. To work in Xcode, open `app/Package.swift`. Running from Xcode or with `swift run` is fine for UI work, but notifications, launch at login, calendar access and Automation prompts need the real app bundle, so test those with `build-app.sh`.

Every push to `main` builds and unit-tests the app on a GitHub-hosted macOS runner (`.github/workflows/build.yml`). Pushing a tag such as `v0.1.0` also publishes `Notchpulse.zip` to GitHub Releases, which is where the landing page's Download button points.

## Download

Get `Notchpulse.zip` from [GitHub Releases](https://github.com/vishnu-vikas-5/notchpulse/releases/latest), unzip it and drag Notchpulse to Applications.

The app is ad-hoc signed but not notarized by Apple, so the first launch shows "Notchpulse Not Opened: Apple could not verify…". To allow it once:

1. Click **Done**.
2. Open System Settings > Privacy & Security, scroll down, and click **Open Anyway** next to the Notchpulse message. Confirm with your password.

Or in Terminal, after moving the app to Applications:

```sh
xattr -dr com.apple.quarantine /Applications/Notchpulse.app
```

Removing the warning entirely needs a Developer ID certificate and notarization (paid Apple Developer Program). `build-app.sh` already supports this: `SIGN_ID="Developer ID Application: …" ./scripts/build-app.sh`, then notarize with `xcrun notarytool`.

## Architecture

- **Modules.** Every feature is a module behind a small protocol (`start`, `stop`, `makeView`, plus `didBecomeVisible`/`didBecomeHidden`). Modules are switched on and off in Settings. A module that is off is never started, so it has no timers, observers or polling. See `app/Sources/Notchpulse/Core/Module.swift`.
- **One shared scheduler.** All periodic and one-shot work goes through `Scheduler`, which arms a single `DispatchSourceTimer` for the earliest deadline with generous leeway, so wakeups coalesce. Periodic jobs pause while the display is off.
- **Event-driven.** Thermal state, power source, track changes and calendar changes come from system notifications, not polling.
- **Notch panel.** A borderless, non-activating `NSPanel` above the menu bar, aligned with `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`. It joins all Spaces, can hide over full-screen apps, and is always shown when an alarm or timer goes off.

## Unsupported interfaces

Detailed temperatures and fan speeds use **undocumented macOS interfaces**: the AppleSMC kernel service and the private `IOHIDEventSystemClient` API (looked up at runtime with `dlsym`). Apple does not support them, sensor keys differ by chip and model, and they may break in any new macOS version. Notchpulse keeps a table of SMC keys per chip family (`app/Sources/NotchpulseCore/ChipSensorTable.swift`), hides any reading that fails or is implausible instead of showing a wrong number, and always falls back to the public `ProcessInfo.thermalState`. The optional MediaRemote reader is also private and restricted on recent macOS versions; it is off by default and fails quietly.

Alarms cannot wake a sleeping Mac. If it is asleep, the alarm goes off when it wakes.

## Privacy

No accounts, no analytics, no network access. Nothing leaves your Mac. Data is stored locally in `~/Library/Application Support/Notchpulse/`.

## License

Copyright © 2026 Vishnu Vikas. All rights reserved. The source is public to read, but it is not open source: you may not copy, modify or redistribute it without permission. You may download the app from GitHub Releases and use it on your own Macs. See [LICENSE](LICENSE).

## Feedback

Found a bug, have an idea or a question? [Open an issue](https://github.com/vishnu-vikas-5/notchpulse/issues/new/choose).
