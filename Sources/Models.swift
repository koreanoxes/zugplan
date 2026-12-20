import Foundation

// Модели ответа API db-rest (transport.rest, v6).
// Почти все поля опциональные: API иногда опускает их или присылает null.

struct Coordinates: Codable, Hashable {
    var latitude: Double?
    var longitude: Double?
}

struct Stop: Codable, Hashable {
    var type: String?
    var id: String?
    var name: String?
    var location: Coordinates?
    var products: [String: Bool]?

    var key: String { id ?? name ?? "?" }
    var displayName: String { name ?? "Без названия" }
}

struct Line: Codable, Hashable {
    var name: String?
    var productName: String?
    var product: String?
    var mode: String?
    var fahrtNr: String?
}

struct Remark: Codable, Hashable {
    var type: String?
    var code: String?
    var summary: String?
    var text: String?

    var displayText: String { summary ?? text ?? "" }
    var isImportant: Bool { type == "warning" || type == "status" }
}

struct Departure: Codable, Identifiable {
    var tripId: String?
    var stop: Stop?
    var when: Date?
    var plannedWhen: Date?
    var delay: Int?
    var platform: String?
    var plannedPlatform: String?
    var direction: String?
    var line: Line?
    var cancelled: Bool?
    var remarks: [Remark]?

    var id: String { (tripId ?? "\(line?.name ?? "")-\(direction ?? "")") + "\(plannedWhen?.timeIntervalSince1970 ?? 0)" }
}

/// v6 отдаёт `{ "departures": [...] }`, старые версии — просто массив.
struct DeparturesResponse: Decodable {
    let departures: [Departure]

    private enum CodingKeys: String, CodingKey { case departures }

    init(from decoder: Decoder) throws {
        if let array = try? decoder.singleValueContainer().decode([Departure].self) {
            departures = array
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        departures = try c.decode([Departure].self, forKey: .departures)
    }
}

struct Stopover: Codable, Hashable {
    var stop: Stop?
    var arrival: Date?
    var plannedArrival: Date?
    var arrivalDelay: Int?
    var arrivalPlatform: String?
    var departure: Date?
    var plannedDeparture: Date?
    var departureDelay: Int?
    var departurePlatform: String?
    var cancelled: Bool?
}

struct Price: Codable, Hashable {
    var amount: Double?
    var currency: String?
}

struct Leg: Codable, Identifiable {
    var tripId: String?
    var origin: Stop?
    var destination: Stop?

    var departure: Date?
    var plannedDeparture: Date?
    var departureDelay: Int?
    var departurePlatform: String?
    var plannedDeparturePlatform: String?

    var arrival: Date?
    var plannedArrival: Date?
    var arrivalDelay: Int?
    var arrivalPlatform: String?
    var plannedArrivalPlatform: String?

    var line: Line?
    var direction: String?
    var walking: Bool?
    var distance: Int?
    var cancelled: Bool?
    var stopovers: [Stopover]?
    var remarks: [Remark]?

    var id: String {
        (tripId ?? "walk-\(origin?.key ?? "")-\(destination?.key ?? "")")
            + "\(plannedDeparture?.timeIntervalSince1970 ?? 0)"
    }

    var isWalking: Bool { walking == true }
    var isCancelled: Bool { cancelled == true }
}

struct Journey: Codable, Identifiable {
    var legs: [Leg]
    var refreshToken: String?
    var price: Price?

    var id: String { legs.map(\.id).joined(separator: "|") }

    var rideLegs: [Leg] { legs.filter { !$0.isWalking } }
    var changes: Int { max(rideLegs.count - 1, 0) }
    var isCancelled: Bool { legs.contains { $0.isCancelled } }

    var plannedDeparture: Date? { legs.first?.plannedDeparture }
    var departure: Date? { legs.first?.departure }
    var departureDelay: Int? { legs.first?.departureDelay }
    var plannedArrival: Date? { legs.last?.plannedArrival }
    var arrival: Date? { legs.last?.arrival }
    var arrivalDelay: Int? { legs.last?.arrivalDelay }

    var duration: TimeInterval? {
        guard let start = departure ?? plannedDeparture,
              let end = arrival ?? plannedArrival else { return nil }
        return end.timeIntervalSince(start)
    }
}

struct JourneysResponse: Decodable {
    var journeys: [Journey]
    var earlierRef: String?
    var laterRef: String?
}

struct ServerError: Decodable {
    var message: String?
    var msg: String?
}

struct JourneyQuery: Hashable {
    var from: Stop
    var to: Stop
    var date: Date
    var isArrival: Bool
    var regionalOnly: Bool
}
