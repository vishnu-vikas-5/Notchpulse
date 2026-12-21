import Foundation

/// Finds a Zoom, Google Meet or Microsoft Teams join link in an event's URL,
/// location or notes.
public enum MeetingLinkExtractor {
    public enum Service: String, Sendable {
        case zoom = "Zoom", meet = "Google Meet", teams = "Teams"
    }

    private static let patterns: [(Service, String)] = [
        (.zoom, #"https://(?:[a-z0-9-]+\.)?zoom\.us/(?:j|my|w|s)/[^\s<>"')]+"#),
        (.zoom, #"zoommtg://[^\s<>"')]+"#),
        (.meet, #"https://meet\.google\.com/[a-z]{3,4}-[a-z]{4}-[a-z]{3,4}(?:\?[^\s<>"')]*)?"#),
        (.teams, #"https://teams\.microsoft\.com/l/meetup-join/[^\s<>"')]+"#),
        (.teams, #"https://teams\.live\.com/meet/[^\s<>"')]+"#),
    ]

    /// Returns the first meeting link found, checking the fields in order.
    public static func find(in fields: [String?]) -> (service: Service, url: URL)? {
        for field in fields.compactMap({ $0 }) where !field.isEmpty {
            for (service, pattern) in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                      let match = regex.firstMatch(in: field, range: NSRange(field.startIndex..., in: field)),
                      let range = Range(match.range, in: field) else { continue }
                let raw = String(field[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;>"))
                if let url = URL(string: raw) { return (service, url) }
            }
        }
        return nil
    }
}
