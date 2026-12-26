import Foundation

enum ServiceCity: Hashable {
    case shenzhen
    case hongKong
    case other(String)

    init?(name: String?, regionCode: String?) {
        if regionCode == "HK" {
            self = .hongKong
            return
        }
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        switch name {
        case "深圳", "深圳市", "Shenzhen":
            self = .shenzhen
        case "香港", "香港特别行政区", "香港特別行政區", "Hong Kong":
            self = .hongKong
        default:
            self = .other(name)
        }
    }

    var title: String {
        switch self {
        case .shenzhen: return "深圳"
        case .hongKong: return "香港"
        case .other(let name): return name
        }
    }
}
