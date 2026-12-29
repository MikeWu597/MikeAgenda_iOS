import Foundation

struct Checklist: Identifiable, Decodable, Equatable {
    let id: Int
    var name: String
    let orderIndex: Int
    let items: [ChecklistItem]?

    enum CodingKeys: String, CodingKey {
        case id, name, items
        case orderIndex = "order_index"
    }
}

struct ChecklistItem: Codable, Equatable {
    let id: Int?
    var name: String
    var checked: Bool
    let orderIndex: Int

    enum CodingKeys: String, CodingKey {
        case id, name, checked
        case orderIndex = "order_index"
    }

    init(name: String) {
        id = nil
        self.name = name
        checked = false
        orderIndex = 0
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        orderIndex = try c.decode(Int.self, forKey: .orderIndex)
        if let flag = try? c.decode(Bool.self, forKey: .checked) {
            checked = flag
        } else {
            checked = try c.decodeIfPresent(Int.self, forKey: .checked) == 1
        }
    }
}

struct ChecklistsResponse: Decodable { let checklists: [Checklist] }
struct ChecklistResponse: Decodable { let checklist: Checklist }
