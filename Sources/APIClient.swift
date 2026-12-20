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

/// Клиент для REST API Deutsche Bahn (db-rest / transport.rest).
/// Документация: https://v6.db.transport.rest/
final class APIClient {
    static let shared = APIClient()
    static let defaultBaseURL = "https://v6.db.transport.rest"
    static let baseURLKey = "apiBaseURL"

    private let session: URLSession
    private let decoder = DateParsing.makeDecoder()

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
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
        // "+" в query иначе читается сервером как пробел (часовой пояс "+01:00", "S+U Berlin")
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = comps.url else { throw APIError(message: "Неверный адрес запроса") }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 429 {
                throw APIError(message: "Превышен лимит запросов к API (около 100 в минуту). Подождите немного.")
            }
            let server = try? JSONDecoder().decode(ServerError.self, from: data)
            throw APIError(message: server?.message ?? server?.msg ?? "Ошибка сервера (\(http.statusCode))")
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError(message: "Не удалось разобрать ответ API: \(error.localizedDescription)")
        }
    }

    // MARK: - Эндпоинты

    func searchStations(_ text: String) async throws -> [Stop] {
        let stops: [Stop] = try await get("/locations", [
            .init(name: "query", value: text),
            .init(name: "results", value: "12"),
            .init(name: "stops", value: "true"),
            .init(name: "addresses", value: "false"),
            .init(name: "poi", value: "false"),
            .init(name: "linesOfStops", value: "false"),
            .init(name: "language", value: "de"),
        ])
        return stops.filter { $0.id != nil && ($0.type == "stop" || $0.type == "station") }
    }

    func departures(stopID: String, when: Date? = nil, duration: Int = 90) async throws -> [Departure] {
        var q: [URLQueryItem] = [
            .init(name: "duration", value: String(duration)),
            .init(name: "results", value: "50"),
            .init(name: "remarks", value: "true"),
            .init(name: "language", value: "de"),
        ]
        if let when { q.append(.init(name: "when", value: DateParsing.string(from: when))) }
        let response: DeparturesResponse = try await get("/stops/\(stopID)/departures", q)
        return response.departures
    }

    func journeys(_ query: JourneyQuery, earlierThan: String? = nil, laterThan: String? = nil) async throws -> JourneysResponse {
        guard let fromID = query.from.id, let toID = query.to.id else {
            throw APIError(message: "Не выбрана станция")
        }
        var q: [URLQueryItem] = [
            .init(name: "from", value: fromID),
            .init(name: "to", value: toID),
            .init(name: "results", value: "6"),
            .init(name: "stopovers", value: "true"),
            .init(name: "remarks", value: "true"),
            .init(name: "language", value: "de"),
        ]
        if let earlierThan {
            q.append(.init(name: "earlierThan", value: earlierThan))
        } else if let laterThan {
            q.append(.init(name: "laterThan", value: laterThan))
        } else {
            q.append(.init(name: query.isArrival ? "arrival" : "departure",
                           value: DateParsing.string(from: query.date)))
        }
        if query.regionalOnly {
            q.append(.init(name: "nationalExpress", value: "false"))
            q.append(.init(name: "national", value: "false"))
        }
        return try await get("/journeys", q)
    }
}
