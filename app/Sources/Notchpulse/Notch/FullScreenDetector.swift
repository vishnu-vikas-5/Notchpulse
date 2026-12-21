import AppKit
import CoreGraphics

/// Decides whether the frontmost app is in full screen on a given screen.
/// Called only on Space or app-activation changes, never on a timer.
/// Reads window bounds only, which needs no Screen Recording permission.
enum FullScreenDetector {
    static func isFullScreenAppActive(on screen: NSScreen) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != Bundle.main.bundleIdentifier,
              front.bundleIdentifier != "com.apple.finder" else { return false }
        let pid = front.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }

        // CG window bounds use a top-left origin relative to the primary display.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let f = screen.frame
        let screenCG = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)

        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if abs(bounds.width - screenCG.width) < 1, abs(bounds.height - screenCG.height) < 1,
               abs(bounds.minX - screenCG.minX) < 1, abs(bounds.minY - screenCG.minY) < 1 {
                return true
            }
        }
        return false
    }
}
