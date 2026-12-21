import Foundation

// Модели, с которыми работают экраны приложения.
// APIClient переводит в них ответы MOTIS (Transitous).

struct Stop: Codable, Hashable {
    var id: String?
    var name: String?
    var latitude: Double?
    var longitude: Double?
    var products: [String: Bool]?

    var key: String { id ?? name ?? "?" }
    var displayName: String { name ?? "Без названия" }
}

struct Line: Hashable, Codable {
    /// Короткое имя: «RE6», «ICE 847», «S6», «780»
    var name: String?
    /// Полное имя с номером рейса: «RE6 (89715)»
    var fullName: String?
    var product: String?
    /// Цвет линии от перевозчика, hex без '#'
    var color: String?
    var textColor: String?
}

struct Remark: Hashable, Codable {
    var type: String?
    var summary: String?
    var text: String?

    var displayText: String { summary ?? text ?? "" }
    var isImportant: Bool { type == "warning" || type == "status" }
}

struct Departure: Identifiable {
    var tripId: String?
    var when: Date?
    var plannedWhen: Date?
    var delay: Int?
    var platform: String?
    var plannedPlatform: String?
    var direction: String?
    var line: Line?
    var cancelled: Bool?
    var remarks: [Remark]?
    /// Есть ли онлайн-данные (задержки, фактический путь)
    var realtime: Bool = false

    var id: String { (tripId ?? "\(line?.name ?? "")-\(direction ?? "")") + "\(plannedWhen?.timeIntervalSince1970 ?? 0)" }
}

struct Stopover: Hashable, Codable {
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

struct Price: Hashable, Codable {
    var amount: Double?
    var currency: String?
}

struct Leg: Identifiable, Codable {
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
    var realtime: Bool = false
    var operatorName: String? = nil
    var bikesAllowed: Bool? = nil
    var wheelchairAccessible: Bool? = nil

    var id: String {
        (tripId ?? "walk-\(origin?.key ?? "")-\(destination?.key ?? "")")
            + "\(plannedDeparture?.timeIntervalSince1970 ?? 0)"
    }

    var isWalking: Bool { walking == true }
    var isCancelled: Bool { cancelled == true }
}

struct Journey: Identifiable, Codable {
    var legs: [Leg]
    var price: Price?

    var id: String { legs.map(\.id).joined(separator: "|") }

    var rideLegs: [Leg] { legs.filter { !$0.isWalking } }
    var changes: Int { max(rideLegs.count - 1, 0) }
    var isCancelled: Bool { legs.contains { $0.isCancelled } }
    var realtime: Bool { legs.contains { $0.realtime } }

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

struct JourneysResponse {
    var journeys: [Journey]
    var earlierRef: String?
    var laterRef: String?
}

struct JourneyQuery: Hashable {
    var from: Stop
    var to: Stop
    var date: Date
    var isArrival: Bool
    var regionalOnly: Bool
}
