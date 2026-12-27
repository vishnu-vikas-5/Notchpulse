# What to verify on a real Mac

Notchpulse was written in an environment without a Mac. Every commit compiles and passes its unit tests on a GitHub-hosted macOS 15 runner (Xcode 16.4), and the universal app bundle builds, but nothing has been run on real hardware yet. Please check these in order. Build with `cd app && ./scripts/build-app.sh` and open `dist/Notchpulse.app`.

## 1. Notch placement and panel
- [ ] On a notched MacBook, the black collapsed shape sits exactly over the camera housing (no gap or offset). If it's off, compare `NSScreen.safeAreaInsets.top` and `auxiliaryTopLeftArea`/`auxiliaryTopRightArea` with `NotchLayout`.
- [ ] On an external display or a Mac without a notch, a small pill appears at the top center.
- [ ] Hover opens the panel smoothly; moving the pointer away collapses it after about 0.3 s. Switch Settings > General to Click and confirm a click opens it.
- [ ] Two-finger horizontal swipe on the open panel switches tabs.
- [ ] ⌃⌥N opens the panel from any app with keyboard focus; 1–6 and ← → switch features; Esc closes it and typing goes back to the app you were in. A click outside also closes it.
- [ ] ⌃⌥1 to ⌃⌥6 open straight to that feature; pressing the same one again closes the panel. Settings > Shortcuts can record a new shortcut, turn it off with Delete and reset it.
- [ ] Settings > Notch: pin Temperature to one side and Battery to the other; both show while collapsed and the temperature updates within 30 s. Automatic still shows a timer or music.
- [ ] The panel shows on every Space. With "Hide in full-screen apps" on, it disappears over a full-screen app and comes back when you leave.
- [ ] Clicking the reminder field lets you type without Notchpulse taking focus from your current app.
- [ ] Settings > General > Show on: try each option with an external display connected and disconnected.
- [ ] Right-click the notch: Settings and Quit work. The menu bar icon works and can be hidden.

## 2. Sensors (unsupported interfaces, most likely to need fixes)
- [ ] Health tab shows CPU/GPU/SSD/battery temperatures that look plausible (compare with a tool such as Stats or iStat Menus). Missing readings are expected on some chips; wrong numbers are not.
- [ ] If a reading is wrong, adjust the keys for your chip in `app/Sources/NotchpulseCore/ChipSensorTable.swift` (SMC keys) or the name matching in `HIDSensorKind`.
- [ ] Fan speed shows on Macs with fans and is hidden on fanless MacBook Airs.
- [ ] Thermal state and Cool/Warm/Hot always show.
- [ ] Battery: percentage, cycle count, health %, watts, time remaining and charger watts look right (compare with System Information > Power).
- [ ] Top 3 processes: Quit asks for confirmation and then quits the app.
- [ ] Charge protection notification fires at the chosen level while charging (needs notifications allowed).

## 3. Music permissions and control
- [ ] With Apple Music playing, the Music tab first shows an explanation; Continue triggers the macOS Automation prompt once.
- [ ] After allowing: title, artist, artwork, progress, seek, volume, play/pause, next and previous work.
- [ ] Same for Spotify (no artwork by design).
- [ ] With only a browser video playing: the Media card asks for Accessibility first, then play/pause, next and previous work.
- [ ] The equalizer beside the notch animates while music plays and stops when paused. Pause and play again without touching the notch: the bars come back and move.
- [ ] Notchpulse never launches Music or Spotify by itself.
- [ ] Settings > Music > MediaRemote: turning it on either shows other apps' Now Playing info or quietly does nothing.

## 4. Reminders, alarms, timers and alarm sound
- [ ] Quick add: "call mom in 2 min" creates a reminder; when due, the notch expands with Done/Snooze and a sound plays, and a macOS notification also appears.
- [ ] Alarm set 2 minutes ahead: the notch expands with Dismiss/Snooze, the chosen sound loops until dismissed (or stops after 10 minutes), and a notification appears as a backup.
- [ ] Alarm while a full-screen app is in front: the notch still appears.
- [ ] Repeating weekday alarm reschedules to the next weekday after firing.
- [ ] Put the Mac to sleep past an alarm time, then wake it: the alarm goes off right after wake.
- [ ] Timer and Pomodoro countdowns show beside the notch with a ring that drains smoothly and pulses in the last 10 s; in the panel each timer has its own ring and Pomodoro has a large ring. Pomodoro moves through focus and breaks.
- [ ] Quit and relaunch: reminders, alarms and timers are restored from `~/Library/Application Support/Notchpulse/`.
- [ ] Optional: turn on Apple Reminders sync; a "Notchpulse" list appears in Reminders and edits sync both ways.

## 5. Calendar and extras
- [ ] Calendar tab explains, then asks for calendar access. The next event shows with a countdown; Join opens Zoom/Meet/Teams links.
- [ ] Adding an event in Calendar updates the tab without reopening it.
- [ ] Clipboard history (turn on in Settings > Modules): copies appear, password-manager copies are skipped, history clears on quit.
- [ ] Dragging a file onto the collapsed notch opens the shelf; dropping holds it. Dragging it out into WhatsApp, Mail, Messages and Finder attaches or copies it (the original stays). The panel stays open during the drag. "Drag all" drags every file at once. Right-click: Open, Share, Copy (then ⌘V in a chat), Show in Finder, Remove.
- [ ] Quick notes persist across relaunch. System view shows CPU, memory, disk and network.

## 6. Battery tab (Mac and iPhone)
- [ ] Battery tab shows a "This Mac" ring with the same percentage as the menu bar, a bolt while plugged in, and "Charging, … to full", "Charged" or "… left".
- [ ] With the notch closed, plug the charger in: the notch opens on the Battery tab, the Mac ring fills from empty to the current level, and it closes again after about 2 s. Unplugging does nothing. With System Settings > Accessibility > Display > Reduce motion on, the notch still opens but the ring shows its level without sweeping.
- [ ] Below 21% on battery the Mac ring turns red; plugging in turns it green again.
- [ ] On a Mac mini, iMac or Mac Studio there is no Mac ring, only the iPhone card.
- [ ] Before the iPhone has written iphone-battery.json, the iPhone card says "Waiting for iPhone". The first time Notchpulse reads iCloud Drive, macOS may ask for permission; allow it.
- [ ] Run the Battery widget on the iPhone (or the script in Scriptable). Within a few seconds of iCloud syncing, with the Battery tab open, the iPhone ring updates without reopening the tab and shows "Just now" or "N min ago".
- [ ] A reading older than an hour is dimmed. Settings > Modules > Battery off removes the tab and stops all of it.

## 7. Battery impact
- [ ] Follow PERFORMANCE.md and record the results there.
- [ ] Launch at login works from Settings > General.
