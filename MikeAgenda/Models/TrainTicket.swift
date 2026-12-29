import Foundation

struct TrainTicket: Identifiable, Codable, Equatable {
    var id: String { "\(trainNo)_\(fromTime)_\(toTime)" }

    let trainNo: String
    let fromStation: String
    let toStation: String
    let fromTime: String
    let toTime: String
    let runTime: String
    let canBook: Bool

    let swzNum: String    // 商务座
    let ydzNum: String    // 一等座
    let edzNum: String    // 二等座
    let gjrwNum: String   // 高级软卧
    let rwNum: String     // 软卧
    let ywNum: String     // 硬卧
    let rzNum: String     // 软座
    let yzNum: String     // 硬座
    let wzNum: String     // 无座

    let swzPrice: String
    let ydzPrice: String
    let edzPrice: String
    let gjrwPrice: String
    let rwPrice: String
    let ywPrice: String
    let rzPrice: String
    let yzPrice: String
}

// Both stations use UTC+8 regardless of the phone's time zone or preferred calendar.
nonisolated enum TrainClock {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar
    }

    static func day(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func departure(_ ticket: TrainTicket, on date: Date) -> Date? {
        guard let minutes = Course.minutes(ticket.fromTime) else { return nil }
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date)
    }
}
