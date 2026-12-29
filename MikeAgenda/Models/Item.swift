import Foundation

struct Item: Identifiable, Decodable, Equatable {
    let id: Int
    var title: String
    var description: String?
    var deadline: String?
    var plannedTime: String?
    var category: [String]?
    var categoryIDs: [String] { category ?? [] }
    var done: Bool?
    var createdAt: String?
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, description, deadline, category, done
        case plannedTime = "planned_time"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case completedAt = "completed_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.identifier(.id)
        title = try container.decode(String.self, forKey: .title)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        deadline = try container.decodeIfPresent(String.self, forKey: .deadline)
        plannedTime = try container.decodeIfPresent(String.self, forKey: .plannedTime)
        category = Item.decodeCategory(from: container)
        done = Item.decodeBool(from: container, forKey: .done)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        if let completed = try container.decodeIfPresent(String.self, forKey: .completedAt) {
            updatedAt = AgendaDate.parse(completed).map(AgendaDate.timestamp) ?? completed
        } else {
            updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        }
    }

    static func forDashboard(_ items: [Item], on date: Date) -> [Item] {
        let selected = SchoolCalendar.iso(date)
        let visible = items.filter { item in
            if let plan = item.plannedTime.flatMap(AgendaDate.day) { return SchoolCalendar.iso(plan) == selected }
            if let due = item.deadline.flatMap(AgendaDate.day) { return selected <= SchoolCalendar.iso(due) }
            return true
        }
        func key(_ item: Item) -> (Int, String, String) {
            let due = item.deadline?.prefix(10) ?? ""
            let plan = item.plannedTime ?? ""
            let hm = plan.count >= 16 ? String(plan.dropFirst(11).prefix(5)) : "23:59"
            if !due.isEmpty { return (0, String(due), hm) }
            if !plan.isEmpty { return (1, String(plan.prefix(10)), hm) }
            return (2, "", hm)
        }
        return visible.sorted {
            let a = key($0), b = key($1)
            if a != b { return a < b }
            if $0.title != $1.title { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            return $0.id < $1.id
        }
    }

    private static func decodeBool(from container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) -> Bool? {
        if let boolVal = try? container.decode(Bool.self, forKey: key) { return boolVal }
        if let intVal = try? container.decode(Int.self, forKey: key) { return intVal != 0 }
        if let strVal = try? container.decode(String.self, forKey: key) {
            if let intVal = Int(strVal) { return intVal != 0 }
            return strVal.lowercased() == "true"
        }
        return nil
    }

    private static func decodeCategory(from container: KeyedDecodingContainer<CodingKeys>) -> [String]? {
        if let ints = try? container.decodeIfPresent([Int].self, forKey: .category) {
            return ints.map(String.init)
        }
        if let strings = try? container.decodeIfPresent([String].self, forKey: .category) {
            return strings
        }
        if let jsonString = try? container.decodeIfPresent(String.self, forKey: .category),
           let data = jsonString.data(using: .utf8) {
            if let ints = try? JSONDecoder().decode([Int].self, from: data) {
                return ints.map(String.init)
            }
            if let strings = try? JSONDecoder().decode([String].self, from: data) {
                return strings
            }
        }
        return nil
    }
}
