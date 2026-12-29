import Foundation

struct APIResponse<T: Decodable>: Decodable {
    let success: Bool
    let message: String?
    let data: T?

    enum CodingKeys: String, CodingKey {
        case success, message, data
    }
}

struct LoginResponse: Decodable {
    let success: Bool
    let message: String?
    let session: String?
}

struct ItemsResponse: Decodable {
    let success: Bool
    let items: [Item]
}

struct DoneItemsResponse: Decodable {
    let success: Bool
    let items: [Item]
}

struct CategoriesResponse: Decodable {
    let success: Bool
    let categories: [Category]
}

struct ProjectsResponse: Decodable {
    let success: Bool
    let projects: [Project]
}

struct ProjectRecordsResponse: Decodable {
    let success: Bool
    let records: [ProjectRecord]
}

struct CyclesResponse: Decodable {
    let success: Bool
    let cycles: [Cycle]
}

struct RenewalsResponse: Decodable {
    let success: Bool
    let data: [Renewal]
}

struct RenewalCategoriesResponse: Decodable {
    let success: Bool
    let data: [RenewalCategory]
}

struct TeachingStatusResponse: Decodable {
    let success: Bool
    let teaching: String?
}

struct ImageLimitResponse: Decodable {
    let success: Bool
    let limit: Int
}

struct SystemStatusResponse: Decodable {
    let success: Bool
    let message: String?
    let status: SystemStatusData
}

struct SystemStatusData: Decodable {
    let memoryUsage: String?
    let systemTime: String?
    let uptime: Int?

    private enum CodingKeys: String, CodingKey { case memoryUsage, systemTime, uptime }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        memoryUsage = (try? c.decode(String.self, forKey: .memoryUsage))
            ?? (try? c.decode(Double.self, forKey: .memoryUsage)).map { String(format: "%.1f", $0) }
        systemTime = (try? c.decode(String.self, forKey: .systemTime))
            ?? (try? c.decode(Double.self, forKey: .systemTime)).map { String(format: "%.0f", $0) }
        uptime = c.integer(.uptime)
    }
}

extension KeyedDecodingContainer {
    nonisolated func integer(_ key: Key) -> Int? {
        (try? decode(Int.self, forKey: key)) ?? (try? decode(String.self, forKey: key)).flatMap(Int.init)
    }

    nonisolated func identifier(_ key: Key) throws -> Int {
        guard let value = integer(key), value > 0 else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "Invalid ID")
        }
        return value
    }
}

struct SimpleResponse: Decodable {
    let success: Bool
    let message: String?
}

struct FarmArchive: Decodable {
    struct Image: Identifiable, Decodable {
        let name: String
        let size: Int
        let mtime: String
        var id: String { name }
    }

    let ok: Bool
    let images: [Image]
    let total: Int
}
