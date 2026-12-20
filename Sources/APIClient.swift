import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum DateParsing {
    static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let d = plain.date(from: s) ?? fractional.date(from: s) { return d }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Неверная дата: \(s)")
        }
        return decoder
    }

    static func string(from date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = .current
        return f.string(from: date)
    }
}

// MARK: - Ответы MOTIS (Transitous)

private struct MotisMatch: Decodable {
    var type: String?
    var id: String?
    var name: String?
    var lat: Double?
    var lon: Double?
    var modes: [String]?
}

private struct MotisAlert: Decodable {
    var headerText: String?
    var descriptionText: String?
}

private struct MotisPlace: Decodable {
    var name: String?
    var stopId: String?
    var lat: Double?
    var lon: Double?
    var arrival: Date?
    var departure: Date?
    var scheduledArrival: Date?
    var scheduledDeparture: Date?
    var track: String?
    var scheduledTrack: String?
    var cancelled: Bool?
    var alerts: [MotisAlert]?
}

private struct MotisStopTime: Decodable {
    var place: MotisPlace
    var mode: String?
    var realTime: Bool?
    var headsign: String?
    var tripId: String?
    var routeShortName: String?
    var tripShortName: String?
    var displayName: String?
    var routeColor: String?
    var routeTextColor: String?
    var cancelled: Bool?
    var tripCancelled: Bool?
    var tripTo: MotisPlace?
    var tripFrom: MotisPlace?
}

private struct MotisStopTimesResponse: Decodable {
    var stopTimes: [MotisStopTime]
}

private struct MotisLeg: Decodable {
    var mode: String?
    var from: MotisPlace
    var to: MotisPlace
    var startTime: Date?
    var endTime: Date?
    var scheduledStartTime: Date?
    var scheduledEndTime: Date?
    var realTime: Bool?
    var headsign: String?
    var tripId: String?
    var routeShortName: String?
    var tripShortName: String?
    var displayName: String?
    var routeColor: String?
    var routeTextColor: String?
    var cancelled: Bool?
    var distance: Double?
    var intermediateStops: [MotisPlace]?
    var alerts: [MotisAlert]?
    var agencyName: String?
    var bikesAllowed: Bool?
    var wheelchairAccessible: String?
}

private struct MotisItinerary: Decodable {
    var legs: [MotisLeg]
}

private struct MotisPlanResponse: Decodable {
    var itineraries: [MotisItinerary]
    var previousPageCursor: String?
    var nextPageCursor: String?
}

private struct ServerError: Decodable {
    var message: String?
    var error: String?
}

// MARK: - Перевод MOTIS → модели приложения

private enum Mapping {
    static func product(_ mode: String?) -> String? {
        switch mode {
        case "HIGHSPEED_RAIL": return "nationalExpress"
        case "LONG_DISTANCE", "NIGHT_RAIL": return "national"
        case "REGIONAL_FAST_RAIL": return "regionalExpress"
        case "REGIONAL_RAIL", "RAIL": return "regional"
        case "SUBURBAN": return "suburban"
        case "SUBWAY": return "subway"
        case "TRAM", "CABLE_CAR", "FUNICULAR": return "tram"
        case "BUS", "COACH", "ODM": return "bus"
        case "FERRY": return "ferry"
        default: return nil
        }
    }

    static func products(_ modes: [String]?) -> [String: Bool]? {
        guard let modes else { return nil }
        var dict: [String: Bool] = [:]
        for m in modes {
            guard let p = product(m) else { continue }
            dict[p] = true
            if p == "national" { dict["nationalExpress"] = true }
            if p == "regionalExpress" { dict["regional"] = true }
        }
        return dict
    }

    /// Поезда: displayName («ICE 847», «RE6 (89715)» → «RE6»).
    /// Автобусы, трамваи, метро: номер линии («780», «U79»).
    static func line(mode: String?, short: String?, trip: String?, display: String?,
                     color: String?, textColor: String?) -> Line {
        let isRail = mode.map { $0.contains("RAIL") || $0 == "LONG_DISTANCE" } ?? false
        let disp = display.flatMap { $0.isEmpty ? nil : $0 }
        let shortName = short.flatMap { $0.isEmpty ? nil : $0 }
        var name: String?
        if isRail, let disp {
            name = disp.components(separatedBy: " (").first
        } else if let shortName {
            if let trip, !trip.isEmpty, shortName.allSatisfy(\.isLetter) {
                name = "\(shortName) \(trip)"
            } else {
                name = shortName
            }
        } else {
            name = disp
        }
        return Line(name: name, fullName: disp ?? name, product: product(mode),
                    color: color, textColor: textColor)
    }

    static func delay(_ actual: Date?, _ planned: Date?, realTime: Bool?) -> Int? {
        guard realTime == true, let actual, let planned else { return nil }
        return Int(actual.timeIntervalSince(planned))
    }

    /// В DELFI у многих остановок «путь» — внутренний код площадки, а не номер.
    /// Узнаём его так: две цифры, и первая совпадает с первой цифрой зоны в stopId
    /// («de:05711:5500:92:94» → зона 92, код 94).
    ///  • 9x — поезда: путь = последняя цифра (Bielefeld Hbf 94 → 4; у ICE там же так и записано);
    ///  • 8x — Stadtbahn/U-Bahn: платформа = последняя цифра (81–84 → «Stadtbahn 1…4»);
    ///  • 7x — автобусные стоянки: номер стоянки = последняя цифра (72 → 2).
    /// x0 и x9 — неизвестно. Остальные значения («17», «1», «Gleis 3») — как есть.
    static func track(_ raw: String?, stopId: String?) -> String? {
        guard var t = raw?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        if t.lowercased().hasPrefix("gleis ") { t = String(t.dropFirst(6)) }
        guard t.count == 2, t.allSatisfy(\.isNumber), let first = t.first, let last = t.last else { return t }

        let parts = (stopId ?? "").split(separator: ":")
        let area = parts.count >= 2 ? parts[parts.count - 2] : ""
        let isInternal = area.count == 2 && area.allSatisfy(\.isNumber) && area.first == first
        // без зоны в stopId: коды 91–98 у поездов всё равно служебные
        guard isInternal || first == "9" else { return t }

        if last == "0" || last == "9" { return nil }
        // поезда (9x), Stadtbahn (8x), автобусные стоянки (7x) — номер = последняя цифра
        return String(last)
    }

    static func stop(_ p: MotisPlace?) -> Stop? {
        guard let p else { return nil }
        return Stop(id: p.stopId, name: p.name, latitude: p.lat, longitude: p.lon, products: nil)
    }

    static func remarks(_ alerts: [MotisAlert]?) -> [Remark]? {
        alerts?.map { Remark(type: "warning", summary: $0.headerText, text: $0.descriptionText) }
    }
}

/// Клиент для MOTIS API (по умолчанию — открытый сервер Transitous).
/// Документация: https://transitous.org/api/
final class APIClient {
    static let shared = APIClient()
    static let defaultBaseURL = "https://api.transitous.org"
    static let baseURLKey = "motisBaseURL"

    private let session: URLSession
    private let decoder = DateParsing.makeDecoder()

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        // Transitous просит, чтобы клиенты представлялись
        config.httpAdditionalHeaders = ["User-Agent": "Zugplan-iOS/1.1 (personal sideloaded app)"]
        session = URLSession(configuration: config)
    }

    private var baseURL: URL {
        let raw = UserDefaults.standard.string(forKey: Self.baseURLKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return URL(string: raw.isEmpty ? Self.defaultBaseURL : raw) ?? URL(string: Self.defaultBaseURL)!
    }

    private func get<T: Decodable>(_ path: String, _ query: [URLQueryItem]) async throws -> T {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError(message: "Неверный адрес API-сервера")
        }
        let basePath = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        comps.path = basePath + path
        comps.queryItems = query
        // "+" в query иначе читается сервером как пробел (часовой пояс "+01:00")
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = comps.url else { throw APIError(message: "Неверный адрес запроса") }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch let error as URLError where error.code == .cannotFindHost || error.code == .notConnectedToInternet {
            throw APIError(message: "Нет связи с сервером \(baseURL.host ?? ""). Проверьте интернет.")
        }
        let (data, response) = result
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 429 {
                throw APIError(message: "Слишком много запросов к серверу. Подождите немного.")
            }
            let server = try? JSONDecoder().decode(ServerError.self, from: data)
            throw APIError(message: server?.message ?? server?.error ?? "Ошибка сервера (\(http.statusCode))")
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError(message: "Не удалось разобрать ответ API: \(error.localizedDescription)")
        }
    }

    // MARK: - Поиск станций

    func searchStations(_ text: String) async throws -> [Stop] {
        let matches: [MotisMatch] = try await get("/api/v1/geocode", [
            .init(name: "text", value: text),
            .init(name: "type", value: "STOP"),
            .init(name: "language", value: "de"),
        ])
        var seen = Set<String>()
        return matches.compactMap { m -> Stop? in
            guard m.type == "STOP", let id = m.id else { return nil }
            // одна и та же станция может прийти из разных наборов данных
            let dedupeKey = "\(m.name ?? "")|\(Int((m.lat ?? 0) * 500))|\(Int((m.lon ?? 0) * 500))"
            guard seen.insert(dedupeKey).inserted else { return nil }
            return Stop(id: id, name: m.name, latitude: m.lat, longitude: m.lon,
                        products: Mapping.products(m.modes))
        }
    }

    // MARK: - Табло отправлений

    /// Табло: отправления или (arrivals = true) прибытия
    func departures(stopID: String, when: Date? = nil, arrivals: Bool = false) async throws -> [Departure] {
        var q: [URLQueryItem] = [
            .init(name: "stopId", value: stopID),
            .init(name: "n", value: "50"),
            .init(name: "language", value: "de"),
        ]
        if arrivals { q.append(.init(name: "arriveBy", value: "true")) }
        if let when { q.append(.init(name: "time", value: DateParsing.string(from: when))) }
        let r: MotisStopTimesResponse = try await get("/api/v5/stoptimes", q)

        return r.stopTimes.compactMap { st -> Departure? in
            let p = st.place
            let actual = arrivals ? p.arrival : p.departure
            let planned = arrivals ? p.scheduledArrival : p.scheduledDeparture
            // на табло отправлений нет конечных, на табло прибытий — начальных остановок
            guard planned != nil || actual != nil else { return nil }
            let cancelled = st.cancelled == true || st.tripCancelled == true || p.cancelled == true
            return Departure(
                tripId: st.tripId,
                when: actual,
                plannedWhen: planned ?? actual,
                delay: Mapping.delay(actual, planned, realTime: st.realTime),
                platform: Mapping.track(p.track, stopId: p.stopId),
                plannedPlatform: Mapping.track(p.scheduledTrack, stopId: p.stopId),
                direction: arrivals ? (st.tripFrom?.name.map { "из \($0)" }) : (st.headsign ?? st.tripTo?.name),
                line: Mapping.line(mode: st.mode, short: st.routeShortName, trip: st.tripShortName,
                                   display: st.displayName, color: st.routeColor, textColor: st.routeTextColor),
                cancelled: cancelled,
                remarks: Mapping.remarks(p.alerts),
                realtime: st.realTime == true
            )
        }
    }

    // MARK: - Весь рейс (все остановки поезда / автобуса)

    func trip(id: String) async throws -> Leg {
        let r: MotisItinerary = try await get("/api/v5/trip", [
            .init(name: "tripId", value: id),
            .init(name: "language", value: "de"),
        ])
        guard let leg = r.legs.first(where: { $0.tripId != nil }) ?? r.legs.first else {
            throw APIError(message: "Рейс не найден")
        }
        return Self.makeLeg(leg)
    }

    // MARK: - Поиск маршрутов

    func journeys(_ query: JourneyQuery, earlierThan: String? = nil, laterThan: String? = nil) async throws -> JourneysResponse {
        guard let fromID = query.from.id, let toID = query.to.id else {
            throw APIError(message: "Не выбрана станция")
        }
        var q: [URLQueryItem] = [
            .init(name: "fromPlace", value: fromID),
            .init(name: "toPlace", value: toID),
            .init(name: "time", value: DateParsing.string(from: query.date)),
            .init(name: "arriveBy", value: query.isArrival ? "true" : "false"),
            .init(name: "numItineraries", value: "6"),
            .init(name: "detailedTransfers", value: "false"),
            .init(name: "language", value: "de"),
        ]
        if let cursor = earlierThan ?? laterThan {
            q.append(.init(name: "pageCursor", value: cursor))
        }
        if query.regionalOnly {
            q.append(.init(name: "transitModes",
                           value: "REGIONAL_FAST_RAIL,REGIONAL_RAIL,SUBURBAN,SUBWAY,TRAM,BUS,FERRY"))
        }
        let r: MotisPlanResponse = try await get("/api/v5/plan", q)

        let journeys = r.itineraries.map { it in
            Journey(legs: it.legs.map(Self.makeLeg), price: nil)
        }
        return JourneysResponse(journeys: journeys,
                                earlierRef: r.previousPageCursor,
                                laterRef: r.nextPageCursor)
    }

    private static func makeLeg(_ l: MotisLeg) -> Leg {
        let walking = l.mode == "WALK" || l.mode == "BIKE" || l.mode == "CAR"
        let rt = l.realTime
        var stopovers: [Stopover] = []
        if !walking {
            let places = [l.from] + (l.intermediateStops ?? []) + [l.to]
            stopovers = places.map { p in
                Stopover(stop: Mapping.stop(p),
                         arrival: p.arrival, plannedArrival: p.scheduledArrival,
                         arrivalDelay: Mapping.delay(p.arrival, p.scheduledArrival, realTime: rt),
                         arrivalPlatform: Mapping.track(p.track, stopId: p.stopId),
                         departure: p.departure, plannedDeparture: p.scheduledDeparture,
                         departureDelay: Mapping.delay(p.departure, p.scheduledDeparture, realTime: rt),
                         departurePlatform: Mapping.track(p.track, stopId: p.stopId),
                         cancelled: p.cancelled)
            }
        }
        let plannedDep = l.from.scheduledDeparture ?? l.scheduledStartTime ?? l.startTime
        let plannedArr = l.to.scheduledArrival ?? l.scheduledEndTime ?? l.endTime
        let actualDep = l.from.departure ?? l.startTime
        let actualArr = l.to.arrival ?? l.endTime

        return Leg(
            tripId: l.tripId,
            origin: Mapping.stop(l.from),
            destination: Mapping.stop(l.to),
            departure: actualDep,
            plannedDeparture: plannedDep,
            departureDelay: walking ? nil : Mapping.delay(actualDep, plannedDep, realTime: rt),
            departurePlatform: Mapping.track(l.from.track, stopId: l.from.stopId),
            plannedDeparturePlatform: Mapping.track(l.from.scheduledTrack, stopId: l.from.stopId),
            arrival: actualArr,
            plannedArrival: plannedArr,
            arrivalDelay: walking ? nil : Mapping.delay(actualArr, plannedArr, realTime: rt),
            arrivalPlatform: Mapping.track(l.to.track, stopId: l.to.stopId),
            plannedArrivalPlatform: Mapping.track(l.to.scheduledTrack, stopId: l.to.stopId),
            line: walking ? nil : Mapping.line(mode: l.mode, short: l.routeShortName, trip: l.tripShortName,
                                               display: l.displayName, color: l.routeColor, textColor: l.routeTextColor),
            direction: l.headsign,
            walking: walking,
            distance: l.distance.map { Int($0) },
            cancelled: l.cancelled,
            stopovers: stopovers,
            remarks: Mapping.remarks(l.alerts),
            realtime: rt == true,
            operatorName: walking ? nil : l.agencyName.flatMap { $0.isEmpty ? nil : $0 },
            bikesAllowed: walking ? nil : l.bikesAllowed,
            wheelchairAccessible: walking ? nil : l.wheelchairAccessible.flatMap { value -> Bool? in
                switch value {
                case "ACCESSIBLE": return true
                case "NOT_ACCESSIBLE": return false
                default: return nil
                }
            }
        )
    }
}
