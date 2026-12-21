import XCTest
@testable import NotchpulseCore

final class NotchLayoutTests: XCTestCase {
    func testNotchedMacBookPro14() {
        // 14" MacBook Pro default scaling: 1512 x 982, notch about 185 pt wide, 32 pt tall.
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let layout = NotchLayout(screenFrame: frame, safeAreaTop: 32, leftAreaWidth: 663.5, rightAreaWidth: 663.5)
        XCTAssertTrue(layout.hasNotch)
        XCTAssertEqual(layout.notchSize.width, 185, accuracy: 0.01)
        XCTAssertEqual(layout.notchRect.midX, 756, accuracy: 0.01)
        XCTAssertEqual(layout.notchRect.maxY, 982, accuracy: 0.01)
    }

    func testNoNotchFallsBackToPill() {
        let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let layout = NotchLayout(screenFrame: frame, safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil)
        XCTAssertFalse(layout.hasNotch)
        XCTAssertEqual(layout.notchSize.width, NotchLayout.pillSize.width)
        XCTAssertEqual(layout.notchRect.midX, 960, accuracy: 0.01)
    }

    func testSecondaryDisplayOffset() {
        let frame = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        let layout = NotchLayout(screenFrame: frame, safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil)
        XCTAssertEqual(layout.expandedFrame.midX, frame.midX, accuracy: 0.01)
        XCTAssertEqual(layout.expandedFrame.maxY, frame.maxY, accuracy: 0.01)
    }

    func testCollapsedFrameAddsWings() {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let layout = NotchLayout(screenFrame: frame, safeAreaTop: 32, leftAreaWidth: 663.5, rightAreaWidth: 663.5)
        XCTAssertEqual(layout.collapsedFrame(showsIndicators: true).width,
                       layout.notchSize.width + 2 * NotchLayout.indicatorWidth, accuracy: 0.01)
        XCTAssertEqual(layout.collapsedFrame(showsIndicators: false), layout.notchRect)
    }
}

final class RingBufferTests: XCTestCase {
    func testOverwritesOldest() {
        var buffer = RingBuffer<Int>(capacity: 3)
        (1...5).forEach { buffer.append($0) }
        XCTAssertEqual(buffer.elements, [3, 4, 5])
        XCTAssertEqual(buffer.last, 5)
    }

    func testRemoveOldestWhile() {
        var buffer = RingBuffer<Int>(capacity: 5)
        (1...5).forEach { buffer.append($0) }
        buffer.removeOldest { $0 < 3 }
        XCTAssertEqual(buffer.elements, [3, 4, 5])
        buffer.append(6)
        XCTAssertEqual(buffer.elements, [3, 4, 5, 6])
    }
}
