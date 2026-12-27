# Performance and battery

Battery efficiency is Notchpulse's top requirement. This file lists the design rules, the exceptions, and the exact steps to measure the app with Instruments.

**Measured results: not yet recorded.** The app was written and built in CI (GitHub-hosted macOS runner) without access to a real Mac, so there are no Instruments numbers yet. Run the steps below on your Mac and fill in the table at the end.

## Design rules

| State | What runs |
|---|---|
| Collapsed | Notification observers only: thermal state (`ProcessInfo.thermalStateDidChangeNotification`), power source (`IOPSNotificationCreateRunLoopSource`), Music/Spotify track changes (distributed notifications `com.apple.Music.playerInfo`, `com.spotify.client.PlaybackStateChanged`), calendar changes (`EKEventStoreChanged`), display/system sleep. No polling. |
| Collapsed animation | Only the optional equalizer (Core Animation, runs in the render server) while music plays, and countdowns drawn by `Text(timerInterval:)`, which the system redraws without an app timer. The equalizer is removed when music pauses, the display sleeps or Low Power Mode is on. |
| Expanded | Only the visible module samples, every 2 s, through the shared scheduler. It stops the moment the panel collapses or you switch tabs. |
| Background | Temperature history once every 30 to 60 s (default 45 s, configurable, can be turned off) with 30% timer leeway. |
| Reminders, alarms, timers | One one-shot timer, set to the next due item only, plus `UNUserNotificationCenter` requests as a backup. Nothing checks every second or minute. |
| Display off, system asleep, lid closed, user switched out | All periodic jobs pause. One-shot alarms still fire (when the Mac wakes, if it was asleep). |
| Low Power Mode | Sampling slows to every 60 s; decorative animation is off. |
| Battery tab | Mac: the same `IOPSNotificationCreateRunLoopSource` callback, no timer. iPhone: an FSEvents stream on the Scriptable iCloud folder (0.5 s latency) and a file read on a background queue, only while the Battery tab is on screen; the age text redraws once a minute (`TimelineView(.everyMinute)`) only while visible. The plug-in ring fill is one Core Animation animation (about 1 s, once per plug-in, skipped with Reduce Motion). |
| Module turned off | Never started: no timers, observers or polling. |

Also: no per-frame redraws, no always-running Combine timers, no shell commands and no process launches (`top`, `ps`, `pmset`, `osascript` are never run). Top processes come from `libproc`, battery details from IOKit, CPU/memory/network from `host_statistics`, `sysctl` and `getifaddrs`. AppleScript runs from compiled `NSAppleScript` objects, only on track-change events or while the Music tab is open, and only if the player is already running.

All timers go through `app/Sources/Notchpulse/Core/Scheduler.swift`: one `DispatchSourceTimer`, armed for the earliest deadline with that job's tolerance as leeway, which runs every job due within its own tolerance window so wakeups coalesce.

### Known exception: clipboard history

macOS has no "clipboard changed" notification, so clipboard history (off by default) compares `NSPasteboard.changeCount` every 1.5 s with 0.75 s leeway, paused while the display is off. That is the only way to do it natively. Leave it off if you want zero polling.

## How to measure

Build a release bundle first: `cd app && ARCHS=arm64 ./scripts/build-app.sh`, then open `dist/Notchpulse.app`. Measure the built app, not a Debug run from Xcode.

### 1. Built-in readout (quick check)

Settings > Battery impact shows Notchpulse's average CPU since launch (percent of one core), memory footprint and the number of shared-timer wakeups. Leave the app collapsed for 30 minutes, then open Settings and read "Average CPU since launch". Target: under 0.1%.

### 2. Activity Monitor

1. Open Activity Monitor > Energy tab. Leave Notchpulse collapsed for 10 minutes.
2. Check "Energy Impact" (expect about 0) and "Avg Energy Impact" for Notchpulse.
3. Add the "Idle Wake Ups" column (CPU tab > View > Columns). Collapsed with default settings, it should be close to one wakeup per 45 s (background history), or near 0 if background history is off.
4. Memory column: target under 80 MB.

### 3. Instruments: Energy Log / Power Profiler

1. Open Xcode > Open Developer Tool > Instruments, choose the **Energy Log** template (or **Power Profiler** on recent Xcode versions).
2. Target: Notchpulse (attach to the running process). Record for 10 minutes in each scenario:
   - A: collapsed, nothing playing.
   - B: collapsed, Apple Music playing (equalizer visible).
   - C: panel open on the Health tab.
   - D: Low Power Mode on, collapsed.
3. Note the average energy impact and CPU activity in each. Expect B to differ from A only by render-server work (the equalizer), and C to show a regular 2 s rhythm that stops as soon as you move the pointer away.

### 4. Instruments: Time Profiler

1. Choose the **Time Profiler** template and attach to Notchpulse.
2. Record 5 minutes collapsed. The call tree should be nearly empty; any recurring stack other than `Scheduler.fire()` -> background temperature sample means something is polling.
3. Record 1 minute with the panel open on each tab. Look for heavy frames in `ProcessSampler.sample` (Health tab), `ScriptablePlayer.fetchState` (Music tab) and SwiftUI layout.

### 5. Timer coalescing (optional)

Run `sudo powermetrics --samplers tasks --show-process-wakeups -i 60000` in Terminal for a few minutes while the app is collapsed, and check Notchpulse's "intr wakeups" per second.

## Results

| Scenario | Avg CPU | Idle wakeups/s | Memory | Notes |
|---|---|---|---|---|
| Collapsed, idle | to measure | to measure | to measure | |
| Collapsed, music playing | to measure | to measure | to measure | |
| Expanded, Health tab | to measure | to measure | to measure | |
| Low Power Mode, collapsed | to measure | to measure | to measure | |
