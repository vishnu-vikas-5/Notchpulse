import XCTest
@testable import NotchpulseCore

final class KeyShortcutTests: XCTestCase {
    func testDefaultOpenShortcut() {
        let s = KeyShortcut.defaultOpen
        XCTAssertEqual(s.displayString, "⌃⌥N")
        XCTAssertTrue(s.isValid)
        XCTAssertEqual(s.carbonModifiers, 2048 | 4096)
    }

    func testModifierOrderMatchesApple() {
        let s = KeyShortcut(keyCode: 49, command: true, option: true, control: true, shift: true)
        XCTAssertEqual(s.displayString, "⌃⌥⇧⌘Space")
        XCTAssertEqual(s.carbonModifiers, 256 | 512 | 2048 | 4096)
    }

    func testNeedsARealModifier() {
        XCTAssertFalse(KeyShortcut(keyCode: 0).isValid)
        XCTAssertFalse(KeyShortcut(keyCode: 0, shift: true).isValid)
        XCTAssertTrue(KeyShortcut(keyCode: 0, command: true).isValid)
        XCTAssertFalse(KeyShortcut(keyCode: 200, command: true).isValid)
    }

    func testDigits() {
        XCTAssertEqual(KeyShortcut.digit(forKeyCode: 18), 1)
        XCTAssertEqual(KeyShortcut.digit(forKeyCode: 23), 5)
        XCTAssertEqual(KeyShortcut.digit(forKeyCode: 25), 9)
        XCTAssertNil(KeyShortcut.digit(forKeyCode: 29)) // 0 is not a tab
        XCTAssertEqual(KeyShortcut.defaultOpen.with(keyCode: 19).displayString, "⌃⌥2")
    }

    func testCodableRoundTrip() throws {
        let s = KeyShortcut(keyCode: 3, command: true, shift: true)
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(KeyShortcut.self, from: data), s)
    }
}
