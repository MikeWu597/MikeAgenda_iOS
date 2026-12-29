import Foundation

struct PortFlowData {
    let datetime: String
    let departureTransitTime: Int?
    let arrivalTransitTime: Int
    let departureTransitSmooth: String
    let arrivalTransitSmooth: String

    init(_ row: [String: Any]) throws {
        func seconds(_ field: String) -> Int? {
            guard let raw = row[field], let value = Double(String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)),
                  value >= 0, let seconds = Int(exactly: value.rounded(.up)) else { return nil }
            return seconds
        }
        guard let arrival = seconds("arrival_transit_time") else { throw URLError(.cannotParseResponse) }
        datetime = row["datetime"] as? String ?? ""
        arrivalTransitTime = arrival
        departureTransitTime = seconds("departure_transit_time")
        arrivalTransitSmooth = row["arrival_transit_smooth"] as? String ?? ""
        departureTransitSmooth = row["departure_transit_smooth"] as? String ?? ""
    }

    private func minutes(_ seconds: Int) -> Int { seconds / 60 + (seconds % 60 == 0 ? 0 : 1) }
    var departureMinutes: Int? { departureTransitTime.map(minutes) }
    var arrivalMinutes: Int { minutes(arrivalTransitTime) }
}
