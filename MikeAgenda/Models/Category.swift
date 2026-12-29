import Foundation

struct Category: Identifiable, Codable, Equatable {
    let id: Int
    var name: String
    var color: String
    var note: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.identifier(.id)
        name = try container.decode(String.self, forKey: .name)
        color = try container.decodeIfPresent(String.self, forKey: .color) ?? "#409eff"
        note = try container.decodeIfPresent(String.self, forKey: .note)
    }

    enum CodingKeys: String, CodingKey { case id, name, color, note }
}
