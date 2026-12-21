import XCTest
@testable import NotchpulseCore

final class NotchSlotTests: XCTestCase {
    func testBothAutomaticFillInPriorityOrder() {
        let r = NotchSlotResolver.resolve(left: .automatic, right: .automatic,
                                          pinnedAvailable: [], automatic: [.timer, .music])
        XCTAssertEqual(r.left, .music)
        XCTAssertEqual(r.right, .timer)
    }

    func testSingleAutomaticItemGoesLeft() {
        let r = NotchSlotResolver.resolve(left: .automatic, right: .automatic,
                                          pinnedAvailable: [], automatic: [.timer])
        XCTAssertEqual(r.left, .timer)
        XCTAssertNil(r.right)
    }

    func testPinnedTemperatureAlwaysShowsAndIsNotRepeated() {
        let r = NotchSlotResolver.resolve(left: .automatic, right: .temperature,
                                          pinnedAvailable: [.temperature],
                                          automatic: [.temperature, .music])
        XCTAssertEqual(r.left, .music)
        XCTAssertEqual(r.right, .temperature)
    }

    func testPinnedButUnavailableShowsNothing() {
        let r = NotchSlotResolver.resolve(left: .timer, right: .nothing,
                                          pinnedAvailable: [], automatic: [.music])
        XCTAssertNil(r.left)
        XCTAssertNil(r.right)
    }

    func testPinnedKindIsNotUsedAutomaticallyEvenWhenUnavailable() {
        let r = NotchSlotResolver.resolve(left: .music, right: .automatic,
                                          pinnedAvailable: [], automatic: [.music, .timer])
        XCTAssertNil(r.left)
        XCTAssertEqual(r.right, .timer)
    }

    func testBothPinned() {
        let r = NotchSlotResolver.resolve(left: .battery, right: .temperature,
                                          pinnedAvailable: [.battery, .temperature], automatic: [.timer])
        XCTAssertEqual(r.left, .battery)
        XCTAssertEqual(r.right, .temperature)
    }
}
