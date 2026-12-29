import Foundation

// Intercept every request in a private URLSession. No calls to a live ticket service.
private nonisolated final class TicketReplies: URLProtocol {
    nonisolated(unsafe) static var queries = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let body: Data
        switch url.lastPathComponent {
        case "queryX":
            Self.queries += 1
            if Self.queries == 1 {
                body = Data(#"{"data":{"result":["bad response"],"map":{}}}"#.utf8)
            } else {
                var fields = Array(repeating: "", count: 40)
                fields[2] = "DEMO"
                fields[3] = "G100"
                fields[6] = "IOQ"
                fields[7] = "XJA"
                fields[8] = "22:30"
                fields[9] = "22:50"
                fields[10] = "00:20"
                fields[11] = "Y"
                let record = fields.joined(separator: "|")
                body = try! JSONSerialization.data(withJSONObject: ["data": ["result": [record], "map": ["-1":"ze_num","-2":"ze_price"]]])
            }
        case "init", "train_list.js":
            body = Data("{}".utf8)
        default:
            preconditionFailure("Unexpected request \(url.path)")
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main @MainActor struct TrainTicketChecks {
    static func main() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TicketReplies.self]
        let session = URLSession(configuration: config)
        let suite = "agenda.tests.\(UUID().uuidString)"
        let cache = UserDefaults(suiteName: suite)!
        defer { cache.removePersistentDomain(forName: suite); session.invalidateAndCancel() }
        let service = TrainTicketService(session: session, cache: cache)
        let date = Date().addingTimeInterval(172800)
        let key = "train_cache_IOQ_XJA_\(TrainClock.day(date))"
        cache.set(Data("invalid".utf8), forKey: key)
        await service.fetchTickets(for: date)
        precondition(service.errorMessage != nil && TicketReplies.queries == 1 && cache.object(forKey: key) == nil)
        await service.fetchTickets(for: date)
        precondition(service.tickets.count == 1 && service.errorMessage == nil && TicketReplies.queries == 2)
        let train = service.tickets[0]
        precondition(train.canBook && train.trainNo == "G100" && train.edzNum.isEmpty)
        let departure = TrainClock.departure(train, on: date)!
        precondition(TrainClock.calendar.component(.hour, from: departure) == 22)
        await service.fetchTickets(for: date)
        precondition(TicketReplies.queries == 2)
        cache.set(["response": Data("bad".utf8), "saved": Date()], forKey: key)
        await service.fetchTickets(for: date)
        precondition(TicketReplies.queries == 3 && service.tickets.count == 1)
        var entry = cache.dictionary(forKey: key)!
        entry["saved"] = Date().addingTimeInterval(-100)
        cache.set(entry, forKey: key)
        await service.fetchTickets(for: date)
        precondition(TicketReplies.queries == 4 && service.tickets.count == 1)
        print("Ticket checks passed for malformed HTTP 200, retry, valid cache, corrupt cache and expiration.")
    }
}
