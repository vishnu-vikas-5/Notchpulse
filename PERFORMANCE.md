# Performance and battery

Battery efficiency is Notchpulse's top requirement. This file explains the design rules and how to verify them with Instruments. It is filled in as each stage lands.

## Design rules

| State | What runs |
|---|---|
| Collapsed | Notification observers only (thermal state, power source, Music/Spotify track changes, calendar changes). No polling. The only animation is the optional Core Animation equalizer while music plays, and countdowns are drawn by `Text(timerInterval:)`, which the system redraws without an app timer. |
| Expanded | The visible module samples every 2 s through the shared scheduler. Sampling stops the moment the panel collapses. |
| Background | Temperature history at most once every 30 to 60 s (default 45 s) with 25% timer leeway. |
| Display off, system asleep, lid closed, user switched out | All periodic jobs pause. One-shot alarms still fire (on wake if the Mac was asleep). |
| Low Power Mode | Sampling drops to every 60 s and decorative animation is off. |

Also: no per-frame redraws, no always-running Combine timers, no shell commands (`top`, `ps`, `pmset`, `osascript`) and no repeated process launches. AppleScript runs from compiled `NSAppleScript` objects only on change events or while the panel is open.

## Verify with Instruments
Steps are added in the final stage.
