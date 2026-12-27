import XCTest
@testable import NotchpulseCore

final class MacBatteryTests: XCTestCase {
    private func battery(current: Int = 82, max: Int = 100, onAC: Bool, charging: Bool,
                         charged: Bool = false, toEmpty: Int = -1, toFull: Int = -1) -> [String: Any] {
        [
            PowerSourceKey.type: PowerSourceKey.internalBatteryType,
            PowerSourceKey.isPresent: true,
            PowerSourceKey.currentCapacity: current,
            PowerSourceKey.maxCapacity: max,
            PowerSourceKey.powerSourceState: onAC ? PowerSourceKey.acPowerValue : "Battery Power",
            PowerSourceKey.isCharging: charging,
            PowerSourceKey.isCharged: charged,
            PowerSourceKey.timeToEmpty: toEmpty,
            PowerSourceKey.timeToFullCharge: toFull,
        ]
    }

    func testPluggedInAndCharging() {
        let s = MacBatteryParser.parse([battery(current: 64, onAC: true, charging: true, toFull: 75)])
        XCTAssertEqual(s, MacBatteryState(level: 64, isPluggedIn: true, isCharging: true, minutesRemaining: 75))
    }

    func testUnpluggedOnBattery() {
        let s = MacBatteryParser.parse([battery(current: 41, onAC: false, charging: false, toEmpty: 190)])
        XCTAssertEqual(s?.level, 41)
        XCTAssertEqual(s?.isPluggedIn, false)
        XCTAssertEqual(s?.isCharging, false)
        XCTAssertEqual(s?.minutesRemaining, 190)
    }

    func testStillEstimatingHasNoTime() {
        let s = MacBatteryParser.parse([battery(onAC: false, charging: false, toEmpty: -1)])
        XCTAssertNil(s?.minutesRemaining)
    }

    func testPluggedInButNotChargingHasNoTime() {
        let s = MacBatteryParser.parse([battery(current: 80, onAC: true, charging: false, toEmpty: 300)])
        XCTAssertEqual(s?.isPluggedIn, true)
        XCTAssertNil(s?.minutesRemaining)
    }

    func testLevelIsAPercentageOfMaxCapacity() {
        // Intel Macs report capacity in mAh.
        XCTAssertEqual(MacBatteryParser.parse([battery(current: 2_500, max: 5_000, onAC: false, charging: false)])?.level, 50)
    }

    func testNoBatteryMeansNil() {
        XCTAssertNil(MacBatteryParser.parse([]))
        // A desktop Mac on a UPS: the only power source is not an internal battery.
        let ups: [String: Any] = [PowerSourceKey.type: "UPS", PowerSourceKey.currentCapacity: 90, PowerSourceKey.maxCapacity: 100]
        XCTAssertNil(MacBatteryParser.parse([ups]))
        var removed = battery(onAC: true, charging: false)
        removed[PowerSourceKey.isPresent] = false
        XCTAssertNil(MacBatteryParser.parse([removed]))
    }

    func testPlugInEventOnlyOnTransition() {
        var tracker = MacBatteryTracker()
        let off = MacBatteryState(level: 50, isPluggedIn: false, isCharging: false)
        let on = MacBatteryState(level: 50, isPluggedIn: true, isCharging: true)
        XCTAssertNil(tracker.update(on), "the first reading never opens the notch")
        XCTAssertNil(tracker.update(on))
        XCTAssertNil(tracker.update(off), "unplugging is not an event")
        XCTAssertEqual(tracker.update(on), .pluggedIn)
        XCTAssertNil(tracker.update(MacBatteryState(level: 51, isPluggedIn: true, isCharging: true)),
                     "a level change while plugged in is not an event")
    }

    func testFirstReadingUnpluggedThenPlugIn() {
        var tracker = MacBatteryTracker()
        XCTAssertNil(tracker.update(MacBatteryState(level: 30, isPluggedIn: false, isCharging: false)))
        XCTAssertEqual(tracker.update(MacBatteryState(level: 30, isPluggedIn: true, isCharging: true)), .pluggedIn)
    }

    func testNoBatteryNeverProducesAnEvent() {
        var tracker = MacBatteryTracker()
        XCTAssertNil(tracker.update(nil))
        XCTAssertNil(tracker.update(nil))
    }

    func testTint() {
        XCTAssertEqual(BatteryTint.tint(level: 21, pluggedIn: false), .normal)
        XCTAssertEqual(BatteryTint.tint(level: 20, pluggedIn: false), .low)
        XCTAssertEqual(BatteryTint.tint(level: 5, pluggedIn: true), .normal, "plugged in stays green")
    }
}

final class IPhoneBatteryTests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }
    private let at = Date(timeIntervalSince1970: 1_798_380_961)

    func testParsesTheDocumentedFormat() {
        let r = try? IPhoneBatteryParser.parse(data(#"{"level":82,"plugged":true,"at":1798380961}"#)).get()
        XCTAssertEqual(r, IPhoneBatteryReading(level: 82, plugged: true, at: at))
    }

    func testToleratesMillisecondsAndFractionalLevel() {
        let r = try? IPhoneBatteryParser.parse(data(#"{"level":81.6,"plugged":false,"at":1798380961000}"#)).get()
        XCTAssertEqual(r, IPhoneBatteryReading(level: 82, plugged: false, at: at))
    }

    func testBrokenFiles() {
        XCTAssertEqual(IPhoneBatteryParser.parse(Data()), .failure(.empty))
        XCTAssertEqual(IPhoneBatteryParser.parse(data(#"{"level":82,"plug"#)), .failure(.malformed), "half written")
        XCTAssertEqual(IPhoneBatteryParser.parse(data("not json")), .failure(.malformed))
        XCTAssertEqual(IPhoneBatteryParser.parse(data(#"{"plugged":true,"at":1798380961}"#)), .failure(.malformed))
        XCTAssertEqual(IPhoneBatteryParser.parse(data(#"{"level":"82","at":1798380961}"#)), .failure(.malformed))
        XCTAssertEqual(IPhoneBatteryParser.parse(data(#"{"level":true,"at":1798380961}"#)), .failure(.malformed))
        XCTAssertEqual(IPhoneBatteryParser.parse(data(#"[82, true]"#)), .failure(.malformed))
        XCTAssertEqual(IPhoneBatteryParser.parse(data(#"{"level":140,"at":1798380961}"#)), .failure(.outOfRange))
        XCTAssertEqual(IPhoneBatteryParser.parse(data(#"{"level":50,"at":12}"#)), .failure(.outOfRange))
    }

    func testFreshFile() {
        var resolver = IPhoneBatteryResolver()
        let display = resolver.update(.contents(data(#"{"level":82,"plugged":true,"at":1798380961}"#)))
        XCTAssertEqual(display, .reading(IPhoneBatteryReading(level: 82, plugged: true, at: at)))
        let now = at.addingTimeInterval(10 * 60)
        XCTAssertEqual(BatteryAge.text(at, now: now), "10 min ago")
        XCTAssertFalse(BatteryAge.isStale(at, now: now))
    }

    func testOldFileIsDimmed() {
        XCTAssertFalse(BatteryAge.isStale(at, now: at.addingTimeInterval(3600)))
        XCTAssertTrue(BatteryAge.isStale(at, now: at.addingTimeInterval(3601)))
        XCTAssertEqual(BatteryAge.text(at, now: at.addingTimeInterval(3 * 3600 + 120)), "3 h ago")
        XCTAssertEqual(BatteryAge.text(at, now: at.addingTimeInterval(26 * 3600)), "1 day ago")
        XCTAssertEqual(BatteryAge.text(at, now: at.addingTimeInterval(80 * 3600)), "3 days ago")
    }

    func testAgeEdges() {
        XCTAssertEqual(BatteryAge.text(at, now: at.addingTimeInterval(59)), "Just now")
        XCTAssertEqual(BatteryAge.text(at, now: at.addingTimeInterval(-300)), "Just now", "iPhone clock ahead")
        XCTAssertEqual(BatteryAge.text(at, now: at.addingTimeInterval(60)), "1 min ago")
    }

    func testMissingFileWaits() {
        var resolver = IPhoneBatteryResolver()
        XCTAssertEqual(resolver.update(.missing), .waiting)
        _ = resolver.update(.contents(data(#"{"level":82,"plugged":true,"at":1798380961}"#)))
        XCTAssertEqual(resolver.update(.missing), .waiting, "a deleted file is not shown as a reading")
        XCTAssertNil(resolver.lastGood)
    }

    func testBrokenFileKeepsTheLastGoodReading() {
        var resolver = IPhoneBatteryResolver()
        XCTAssertEqual(resolver.update(.contents(data(#"{"level":8"#))), .waiting, "broken with nothing before")
        let good = IPhoneBatteryReading(level: 82, plugged: true, at: at)
        XCTAssertEqual(resolver.update(.contents(data(#"{"level":82,"plugged":true,"at":1798380961}"#))), .reading(good))
        XCTAssertEqual(resolver.update(.contents(Data())), .reading(good), "empty while being replaced")
        XCTAssertEqual(resolver.update(.contents(data(#"{"level":9"#))), .reading(good), "half written")
        let newer = #"{"level":79,"plugged":false,"at":1798381561}"#
        XCTAssertEqual(resolver.update(.contents(data(newer))),
                       .reading(IPhoneBatteryReading(level: 79, plugged: false, at: at.addingTimeInterval(600))))
    }

    func testNotYetDownloadedFromICloud() {
        var resolver = IPhoneBatteryResolver()
        XCTAssertEqual(resolver.update(.notDownloaded), .downloading(last: nil))
        let good = IPhoneBatteryReading(level: 82, plugged: true, at: at)
        _ = resolver.update(.contents(data(#"{"level":82,"plugged":true,"at":1798380961}"#)))
        XCTAssertEqual(resolver.update(.notDownloaded), .downloading(last: good))
    }

    func testDurationText() {
        XCTAssertEqual(BatteryAge.duration(minutes: 45), "45 min")
        XCTAssertEqual(BatteryAge.duration(minutes: 120), "2 h")
        XCTAssertEqual(BatteryAge.duration(minutes: 190), "3 h 10 min")
    }
}
