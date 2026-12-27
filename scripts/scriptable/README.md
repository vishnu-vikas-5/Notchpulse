# Scriptable side (iPhone)

Notchpulse reads the iPhone's battery from `iphone-battery.json` in Scriptable's
iCloud Drive folder (`~/Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents/`
on the Mac). The iPhone writes it each time the Battery widget or script runs.

1. Back up `Battery.js` first (in Scriptable: long-press the script > Duplicate,
   or copy the file in Finder from the folder above).
2. Paste the function from `save-iphone-battery.js` into `Battery.js`, above the
   code that builds the widget, and add one line that calls it:
   `saveIPhoneBatteryForNotchpulse()`
3. Run the script once. `iphone-battery.json` appears next to it.

The save is wrapped in try/catch, so if it fails the widget still draws.
Nothing here reads or writes `mac-battery.json`.
