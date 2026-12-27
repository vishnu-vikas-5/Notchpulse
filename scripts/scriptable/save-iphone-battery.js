// Notchpulse: save this iPhone's battery for the Mac app.
//
// Add this function to Battery.js (anywhere above the code that builds the
// widget) and call it once each time the script runs:
//
//   saveIPhoneBatteryForNotchpulse()
//
// It writes iphone-battery.json next to the script in Scriptable's iCloud
// folder, in the format Notchpulse reads:
//   {"level":82,"plugged":true,"at":1798380961}
// level is 0 to 100, plugged is true while charging or full on the charger,
// at is Unix time in seconds. Everything is inside try/catch, so a failed save
// (iCloud off, no space, anything else) only logs a line and the widget still
// draws. It does not touch mac-battery.json.
function saveIPhoneBatteryForNotchpulse() {
  try {
    const raw = Device.batteryLevel()            // 0 to 1, or -1 if iOS can't tell
    if (typeof raw !== "number" || raw < 0 || raw > 1) return
    const fm = FileManager.iCloud()
    const path = fm.joinPath(fm.documentsDirectory(), "iphone-battery.json")
    const data = {
      level: Math.round(raw * 100),
      plugged: Device.isCharging() || Device.isFullyCharged(),
      at: Math.floor(Date.now() / 1000),
    }
    fm.writeString(path, JSON.stringify(data))
  } catch (e) {
    console.log("Notchpulse: couldn't save iphone-battery.json: " + e)
  }
}
