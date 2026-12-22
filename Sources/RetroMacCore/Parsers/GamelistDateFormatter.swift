import Foundation

/// Thread-safe parser and formatter for ES-DE gamelist timestamps (`yyyyMMdd'T'HHmmss`).
public enum GamelistDateFormatter {
    private static func makeFormatter(timeZone: TimeZone = .current) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd'T'HHmmss"
        return formatter
    }

    public static func parse(_ raw: String, timeZone: TimeZone = .current) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "19700101T000000" else {
            return nil
        }
        return makeFormatter(timeZone: timeZone).date(from: trimmed)
    }

    public static func format(_ date: Date, timeZone: TimeZone = .current) -> String {
        makeFormatter(timeZone: timeZone).string(from: date)
    }
}
