import Foundation

struct Renewal: Identifiable, Codable, Equatable {
    let id: Int
    var name: String
    var description: String?
    var expiryDate: String?
    var reminderDays: Int?
    var categoryID: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, description
        case expiryDate = "expiry_date"
        case reminderDays = "reminder_days"
        case categoryID = "category_id"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.identifier(.id)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        expiryDate = try container.decodeIfPresent(String.self, forKey: .expiryDate)
        reminderDays = container.integer(.reminderDays).map { min(3650, max(0, $0)) }
        categoryID = container.integer(.categoryID)
    }

    static let reminderRange = 0...3650

    func isDue(on date: Date) -> Bool {
        guard let expiry = expiryDate.flatMap(AgendaDate.day) else { return false }
        let selected = SchoolCalendar.calendar.startOfDay(for: date)
        return selected <= expiry && selected >= SchoolCalendar.addingDays(-(reminderDays ?? 0), to: expiry)
    }
}

struct RenewalCategory: Identifiable, Codable, Equatable {
    let id: Int
    var name: String
    var color: String
    var note: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.identifier(.id)
        name = try c.decode(String.self, forKey: .name)
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#409eff"
        note = try c.decodeIfPresent(String.self, forKey: .note)
    }

    init(id: Int, name: String, color: String = "#409eff", note: String? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.note = note
    }

    static let uncategorized = RenewalCategory(id: 0, name: "暂无分类")

    // Keep historical orphans reachable without creating a fake category in the database.
    static func groups(_ records: [Renewal], categories: [RenewalCategory]) -> [(category: RenewalCategory, items: [Renewal])] {
        let known = Set(categories.map(\.id))
        var buckets = Dictionary(grouping: records) { r in
            r.categoryID.flatMap { known.contains($0) ? $0 : nil } ?? 0
        }
        var result: [(RenewalCategory, [Renewal])] = []
        for category in categories {
            if let rows = buckets.removeValue(forKey: category.id) { result.append((category, rows)) }
        }
        if let orphaned = buckets[0] {
            result.append((.uncategorized, orphaned))
        }
        return result
    }
}
