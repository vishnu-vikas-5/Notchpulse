import XCTest
@testable import NotchpulseCore

final class MeetingLinkExtractorTests: XCTestCase {
    func testZoomInNotes() {
        let notes = "Join Zoom Meeting\nhttps://us02web.zoom.us/j/81234567890?pwd=abcDEF123\n\nMeeting ID: 812 3456 7890"
        let found = MeetingLinkExtractor.find(in: [nil, "Room 4", notes])
        XCTAssertEqual(found?.service, .zoom)
        XCTAssertEqual(found?.url.absoluteString, "https://us02web.zoom.us/j/81234567890?pwd=abcDEF123")
    }

    func testMeetInLocation() {
        let found = MeetingLinkExtractor.find(in: [nil, "https://meet.google.com/abc-defg-hij", nil])
        XCTAssertEqual(found?.service, .meet)
        XCTAssertEqual(found?.url.absoluteString, "https://meet.google.com/abc-defg-hij")
    }

    func testTeamsLink() {
        let notes = "Click here to join the meeting<https://teams.microsoft.com/l/meetup-join/19%3ameeting_ZDk0%40thread.v2/0?context=%7b%22Tid%22%7d>"
        let found = MeetingLinkExtractor.find(in: [notes])
        XCTAssertEqual(found?.service, .teams)
        XCTAssertTrue(found?.url.absoluteString.hasPrefix("https://teams.microsoft.com/l/meetup-join/") ?? false)
    }

    func testURLFieldWinsOverNotes() {
        let found = MeetingLinkExtractor.find(in: ["https://zoom.us/j/111", "https://meet.google.com/abc-defg-hij"])
        XCTAssertEqual(found?.service, .zoom)
    }

    func testNoLink() {
        XCTAssertNil(MeetingLinkExtractor.find(in: ["Lunch at the cafe", "https://example.com/agenda"]))
    }
}
