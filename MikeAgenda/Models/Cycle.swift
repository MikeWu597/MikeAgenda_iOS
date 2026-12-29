import Foundation

struct Cycle: Identifiable, Decodable, Equatable {
    let id: Int
    let name: String?
    let title: String?
    let note: String?
    let cycle: String?
    let nextTime: String?
    let rule: CycleRule?

    enum CodingKeys: String, CodingKey {
        case id, name, title, note, cycle, next
        case legacyNext = "next_time"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.identifier(.id)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        cycle = try c.decodeIfPresent(String.self, forKey: .cycle)
        nextTime = try c.decodeIfPresent(String.self, forKey: .next) ?? c.decodeIfPresent(String.self, forKey: .legacyNext)
        rule = cycle.flatMap(CycleRule.init(raw:))
    }
}

nonisolated struct CycleRule: Equatable {
    let type: String
    let days: [Int]
    let config: String

    init?(raw: String) {
        guard let outer = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let type = outer["cycle"] as? String else { return nil }
        let object: [String: Any]
        if let serialized = outer["config"] as? String,
           let decoded = try? JSONSerialization.jsonObject(with: Data(serialized.utf8)) as? [String: Any] {
            object = decoded
        } else {
            object = outer["config"] as? [String: Any] ?? [:]
        }
        let day = (object["day"] as? String) ?? (object["day"] as? Int).map(String.init) ?? ""
        self.init(type: type, day: day, original: object)
    }

    init?(type: String, day: String, original: [String: Any]? = nil) {
        self.type = type
        switch type {
        case "daily": days = []
        case "weekly":
            let parts = day.components(separatedBy: ",")
            let values = parts.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard values.count == parts.count, values.allSatisfy({ (0...6).contains($0) }) else { return nil }
            days = values
        case "monthly", "monthly_last":
            guard let value = Int(day), (1...31).contains(value) else { return nil }
            days = [value]
        default: return nil
        }
        let object: [String: Any] = original ?? (type == "daily" ? [:] : ["day": day])
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return nil }
        config = String(decoding: data, as: UTF8.self)
    }

    var description: String {
        switch type {
        case "weekly":
            let names = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
            return "每周 " + days.map { names[$0] }.joined(separator: "、")
        case "monthly": return "每月第 \(days[0]) 天"
        case "monthly_last": return "每月倒数第 \(days[0]) 天"
        default: return "每天"
        }
    }

    func next(after date: Date) -> Date? {
        let cal = SchoolCalendar.calendar
        var d = cal.startOfDay(for: date)
        for _ in 0..<93 {
            d = SchoolCalendar.addingDays(1, to: d)
            switch type {
            case "daily": return d
            case "weekly" where days.contains(cal.component(.weekday, from: d) - 1): return d
            case "monthly" where cal.component(.day, from: d) == days[0]: return d
            case "monthly_last":
                if let count = cal.range(of: .day, in: .month, for: d)?.count,
                   count - cal.component(.day, from: d) + 1 == days[0] { return d }
            default: continue
            }
        }
        return nil
    }
}
