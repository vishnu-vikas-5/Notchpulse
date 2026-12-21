import XCTest
@testable import NotchpulseCore

final class SMCDecodingTests: XCTestCase {
    func testFourCCRoundTrip() {
        let code = SMCDecoding.fourCC("TC0P")
        XCTAssertEqual(code, 0x5443_3050)
        XCTAssertEqual(SMCDecoding.string(fromFourCC: code), "TC0P")
    }

    func testSP78() {
        // 0x2E80 = 46.5 C
        XCTAssertEqual(SMCDecoding.decode(type: "sp78", bytes: [0x2E, 0x80]), 46.5)
    }

    func testFloatLittleEndian() {
        let bits = Float(52.25).bitPattern
        let bytes = [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24)]
        XCTAssertEqual(SMCDecoding.decode(type: "flt ", bytes: bytes), 52.25)
    }

    func testFPE2FanSpeed() {
        // 1200 rpm * 4 = 4800 = 0x12C0
        XCTAssertEqual(SMCDecoding.decode(type: "fpe2", bytes: [0x12, 0xC0]), 1200)
    }

    func testUnknownTypeAndShortData() {
        XCTAssertNil(SMCDecoding.decode(type: "zzzz", bytes: [1, 2, 3, 4]))
        XCTAssertNil(SMCDecoding.decode(type: "flt ", bytes: [1, 2]))
    }

    func testPlausibility() {
        XCTAssertTrue(SMCDecoding.isPlausibleTemperature(45))
        XCTAssertFalse(SMCDecoding.isPlausibleTemperature(-127))
        XCTAssertFalse(SMCDecoding.isPlausibleTemperature(0))
        XCTAssertFalse(SMCDecoding.isPlausibleTemperature(.nan))
    }

    func testChipFamilyParsing() {
        XCTAssertEqual(ChipFamily(brandString: "Apple M1"), .m1)
        XCTAssertEqual(ChipFamily(brandString: "Apple M2 Pro"), .m2)
        XCTAssertEqual(ChipFamily(brandString: "Apple M3 Max"), .m3)
        XCTAssertEqual(ChipFamily(brandString: "Apple M4"), .m4)
        XCTAssertEqual(ChipFamily(brandString: "Intel(R) Core(TM) i9-9980HK CPU @ 2.40GHz"), .intel)
        XCTAssertEqual(ChipFamily(brandString: "Something else"), .unknown)
    }

    func testHIDSensorKinds() {
        XCTAssertEqual(HIDSensorKind(productName: "PMU tdie3"), .cpu)
        XCTAssertEqual(HIDSensorKind(productName: "NAND CH0 temp"), .ssd)
        XCTAssertEqual(HIDSensorKind(productName: "gas gauge battery"), .battery)
        XCTAssertEqual(HIDSensorKind(productName: "GPU MTR Temp Sensor1"), .gpu)
        XCTAssertEqual(HIDSensorKind(productName: "PMU tcal"), .other)
    }
}
