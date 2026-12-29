import Foundation

// API dates are civil Gregorian dates. Localized formats belong to the display layer.
nonisolated enum AgendaDate {
    static func formatter(_ pattern: String, timeZone: TimeZone = .current) -> DateFormatter {
        let result = DateFormatter()
        result.locale = Locale(identifier: "en_US_POSIX")
        result.calendar = Calendar(identifier: .gregorian)
        result.timeZone = timeZone
        result.dateFormat = pattern
        result.isLenient = false
        return result
    }

    static func day(_ raw: String) -> Date? {
        SchoolCalendar.date(String(raw.prefix(10)))
    }

    static func timestamp(_ value: Date) -> String {
        formatter("yyyy-MM-dd HH:mm:ss").string(from: value)
    }

    // Retain the original wire representation on title-only edits, even for a
    // legacy date the picker cannot parse. Explicitly clearing a valid date removes it.
    static func edited(_ raw: String?, selection: Date?, includeTime: Bool) -> String? {
        let original = raw.flatMap { includeTime ? parse($0) : day($0) }
        if original == selection { return raw }
        return selection.map { includeTime ? timestamp($0) : SchoolCalendar.iso($0) }
    }

    static func parse(_ raw: String, timeZone: TimeZone = .current) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count == 10 { return SchoolCalendar.date(value) }
        let normalized = value.replacingOccurrences(of: " ", with: "T")
        let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: normalized.contains("."))
        if let instant = try? iso.parse(normalized) { return instant }
        let local = value.replacingOccurrences(of: "T", with: " ")
        let format = local.count == 16 ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd HH:mm:ss"
        return formatter(format, timeZone: timeZone).date(from: local)
    }
}
