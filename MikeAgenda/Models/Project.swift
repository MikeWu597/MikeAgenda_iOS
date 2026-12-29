import Foundation

struct Project: Identifiable, Codable, Equatable {
    let id: Int
    var name: String
    var color: String
    var description: String?
    var participationCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, color, description
        case participationCount = "participation_count"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.identifier(.id)
        name = try container.decode(String.self, forKey: .name)
        color = (try? container.decode(String.self, forKey: .color)) ?? "#409eff"
        description = try container.decodeIfPresent(String.self, forKey: .description)
        participationCount = container.integer(.participationCount)
    }
}

struct ProjectRecord: Identifiable, Codable, Equatable {
    let id: Int
    var projectID: Int
    var timestamp: String
    var localDay: String? { AgendaDate.parse(timestamp).map(SchoolCalendar.iso) }

    static func counts(_ records: [ProjectRecord]) -> [String: Int] {
        records.reduce(into: [:]) { result, record in
            if let day = record.localDay { result[day, default: 0] += 1 }
        }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case projectID = "project_id"
        case timestamp
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.identifier(.id)
        projectID = try container.identifier(.projectID)
        timestamp = try container.decode(String.self, forKey: .timestamp)
    }
}
