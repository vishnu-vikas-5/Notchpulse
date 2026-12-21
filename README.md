# Notchpulse

**Your Mac's control center, right in the notch.**

Notchpulse is a native macOS app (Swift, SwiftUI and AppKit, no Electron, no web views) that lives in the notch, or in a small pill at the top center on Macs without one. It shows your Mac's temperature and health, controls music, and handles reminders, alarms and timers. Battery efficiency is the top requirement: see [PERFORMANCE.md](PERFORMANCE.md).

- `app/`: the macOS app (Swift Package, macOS 14+, Apple Silicon first, Intel best effort)
- `web/`: the landing page (static HTML, deployed on Vercel)

## Build and run

Requirements: macOS 14 or later and Xcode 15 or later (or the Command Line Tools with Swift 5.9+).

```sh
cd app
./scripts/build-app.sh          # universal build, ad-hoc signed, into app/dist/Notchpulse.app
open dist/Notchpulse.app
```

`ARCHS=arm64 ./scripts/build-app.sh` builds for Apple Silicon only, which is faster. To work in Xcode, open `app/Package.swift`. Running from Xcode or with `swift run` is fine for UI work, but notifications, launch at login, calendar access and Automation prompts need the real app bundle, so test those with `build-app.sh`.

Every push to `main` builds and unit-tests the app on a GitHub-hosted macOS runner (`.github/workflows/build.yml`). Pushing a tag such as `v0.1.0` also publishes `Notchpulse.zip` to GitHub Releases, which is where the landing page's Download button points.

The app is ad-hoc signed, not notarized. The first time you open a downloaded copy, right-click it and choose Open (or allow it in System Settings > Privacy & Security).

## Architecture

- **Modules.** Every feature is a module behind a small protocol (`start`, `stop`, `makeView`, plus `didBecomeVisible`/`didBecomeHidden`). Modules are switched on and off in Settings. A module that is off is never started, so it has no timers, observers or polling. See `app/Sources/Notchpulse/Core/Module.swift`.
- **One shared scheduler.** All periodic and one-shot work goes through `Scheduler`, which arms a single `DispatchSourceTimer` for the earliest deadline with generous leeway, so wakeups coalesce. Periodic jobs pause while the display is off.
- **Event-driven.** Thermal state, power source, track changes and calendar changes come from system notifications, not polling.
- **Notch panel.** A borderless, non-activating `NSPanel` above the menu bar, aligned with `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`. It joins all Spaces, can hide over full-screen apps, and is always shown when an alarm or timer goes off.

## Privacy

No accounts, no analytics, no network access. Nothing leaves your Mac. Data is stored locally in `~/Library/Application Support/Notchpulse/`.

## License

MIT
