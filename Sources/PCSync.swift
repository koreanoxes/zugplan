import ActivityKit
import Foundation
import Network
import SwiftUI

/// Передача отслеживаемых поездок на ПК («Dynamic Island» для Windows) по локальной сети.
/// Протокол: docs/pc-sync-protocol.md
@MainActor
final class PCSync: ObservableObject {
    static let shared = PCSync()

    static let enabledKey = "pcSyncEnabled"
    static let addressKey = "pcSyncAddress"
    static let codeKey = "pcSyncCode"
    static let nameKey = "pcSyncName"
    nonisolated private static let payloadsKey = "pcSyncPayloads.v1"
    static let serviceType = "_zugplan._tcp"

    struct Found: Identifiable, Hashable {
        let name: String
        let endpoint: NWEndpoint
        var id: String { name }
    }

    @Published private(set) var found: [Found] = []
    @Published private(set) var status: String = ""
    @Published private(set) var lastSync: Date?
    @Published private(set) var busy = false

    private var browser: NWBrowser?

    private var defaults: UserDefaults { .standard }
    var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }
    private var address: String {
        (defaults.string(forKey: Self.addressKey) ?? "").trimmingCharacters(in: .whitespaces)
    }

    // MARK: Данные поездок

    struct LegPayload: Codable {
        var tripId: String?
        var line: String?
        var product: String?
        var color: String
        var fromName: String?
        var fromStopId: String?
        var toName: String?
        var toStopId: String?
        var plannedDeparture: Date?
        var departure: Date?
        var plannedArrival: Date?
        var arrival: Date?
        var platform: String?
    }

    struct TripPayload: Codable {
        var id: String
        var line: String
        var product: String
        var color: String
        var direction: String
        var from: String
        var to: String
        var platform: String?
        var plannedDeparture: Date
        var departure: Date
        var plannedArrival: Date
        var arrival: Date
        var realtime: Bool
        var cancelled: Bool
        var changes: Int
        var legs: [LegPayload]
    }

    private struct Envelope: Encodable {
        var `protocol` = 1
        var sentAt = Date()
        var trips: [TripPayload]
    }

    /// Запомнить поездку целиком (с tripId частей) — Live Activity хранит только краткие данные
    nonisolated static func remember(_ journey: Journey, key: String) {
        guard let first = journey.rideLegs.first, let last = journey.rideLegs.last,
              let dep = first.departure ?? first.plannedDeparture,
              let arr = last.arrival ?? last.plannedArrival else { return }
        let legs = journey.rideLegs.map { l in
            LegPayload(tripId: l.tripId, line: l.line?.name, product: l.line?.product,
                       color: "#" + paletteHex(product: l.line?.product, name: l.line?.name),
                       fromName: l.origin?.displayName, fromStopId: l.origin?.id,
                       toName: l.destination?.displayName, toStopId: l.destination?.id,
                       plannedDeparture: l.plannedDeparture, departure: l.departure ?? l.plannedDeparture,
                       plannedArrival: l.plannedArrival, arrival: l.arrival ?? l.plannedArrival,
                       platform: l.departurePlatform ?? l.plannedDeparturePlatform)
        }
        let trip = TripPayload(
            id: key, line: first.line?.name ?? "", product: first.line?.product ?? "",
            color: "#" + paletteHex(product: first.line?.product, name: first.line?.name),
            direction: first.direction ?? "",
            from: first.origin?.displayName ?? "", to: last.destination?.displayName ?? "",
            platform: first.departurePlatform ?? first.plannedDeparturePlatform,
            plannedDeparture: first.plannedDeparture ?? dep, departure: dep,
            plannedArrival: last.plannedArrival ?? arr, arrival: arr,
            realtime: journey.realtime, cancelled: journey.isCancelled,
            changes: journey.changes, legs: legs)
        var all = loadPayloads()
        all[key] = trip
        savePayloads(all)
    }

    nonisolated private static func loadPayloads() -> [String: TripPayload] {
        guard let data = UserDefaults.standard.data(forKey: payloadsKey) else { return [:] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([String: TripPayload].self, from: data)) ?? [:]
    }

    nonisolated private static func savePayloads(_ all: [String: TripPayload]) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(all) { UserDefaults.standard.set(data, forKey: payloadsKey) }
    }

    /// Поездки, которые сейчас в Dynamic Island
    private func currentTrips() -> [TripPayload] {
        let active = LiveActivityManager.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        let keys = Set(active.compactMap(\.attributes.journeyKey))
        var all = Self.loadPayloads()
        // лишние (отключённые) больше не храним
        all = all.filter { keys.contains($0.key) }
        Self.savePayloads(all)
        return all.values.sorted { $0.departure < $1.departure }
    }

    // MARK: Сеть

    private func request(_ method: String, _ path: String, body: Data? = nil) async throws -> (Data, Int) {
        guard !address.isEmpty else { throw APIError(message: "Не выбран компьютер") }
        let base = address.hasPrefix("http") ? address : "http://\(address)"
        guard let url = URL(string: base + path) else { throw APIError(message: "Неверный адрес ПК") }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.httpMethod = method
        req.setValue((defaults.string(forKey: Self.codeKey) ?? "").trimmingCharacters(in: .whitespaces),
                     forHTTPHeaderField: "X-Zugplan-Code")
        // ПК показывает это имя в статусе синхронизации
        req.setValue(UIDevice.current.model + " · Zugplan", forHTTPHeaderField: "X-Zugplan-Device")
        if let body {
            req.httpBody = body
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 403 { throw APIError(message: "Неверный код подключения — посмотрите его на экране ПК") }
        if code == 429 { throw APIError(message: "Слишком много неверных кодов. Подождите 10 минут и введите код заново.") }
        return (data, code)
    }

    /// Проверка связи
    func test() async {
        busy = true
        defer { busy = false }
        do {
            let (data, code) = try await request("GET", "/zugplan/ping")
            guard code == 200 else { status = "ПК ответил ошибкой \(code)"; return }
            let name = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["name"] as? String
            if let name { defaults.set(name, forKey: Self.nameKey) }
            status = "Связь есть: \(name ?? address)"
        } catch {
            status = describe(error)
        }
    }

    /// Отправить текущий список (пустой — значит всё отключено)
    func push(force: Bool = false) async {
        guard isEnabled || force, !address.isEmpty else { return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let body = try? enc.encode(Envelope(trips: currentTrips())) else { return }
        busy = true
        defer { busy = false }
        do {
            let (_, code) = try await request("PUT", "/zugplan/trips", body: body)
            if (200..<300).contains(code) {
                lastSync = Date()
                status = "Отправлено в \(Date().hm)"
            } else {
                status = "ПК ответил ошибкой \(code)"
            }
        } catch {
            status = describe(error)
        }
    }

    private func describe(_ error: Error) -> String {
        if let e = error as? APIError { return e.message }
        if let e = error as? URLError {
            switch e.code {
            case .timedOut, .cannotConnectToHost, .cannotFindHost, .networkConnectionLost:
                return "ПК не отвечает. Он включён, в той же Wi-Fi сети и программа запущена?"
            case .notConnectedToInternet:
                return "Нет Wi-Fi"
            default: break
            }
        }
        return error.localizedDescription
    }

    // MARK: Поиск ПК в сети (Bonjour)

    func startBrowsing() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let list = results.compactMap { r -> Found? in
                if case let .service(name, _, _, _) = r.endpoint { return Found(name: name, endpoint: r.endpoint) }
                return nil
            }
            Task { @MainActor in self?.found = list.sorted { $0.name < $1.name } }
        }
        b.start(queue: .main)
        browser = b
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
    }

    /// Узнать IP:порт найденного ПК и запомнить его
    func choose(_ item: Found) async {
        busy = true
        defer { busy = false }
        guard let hostPort = await resolve(item.endpoint) else {
            status = "Не удалось узнать адрес «\(item.name)». Введите его вручную."
            return
        }
        defaults.set(hostPort, forKey: Self.addressKey)
        defaults.set(item.name, forKey: Self.nameKey)
        objectWillChange.send()
        await test()
    }

    private func resolve(_ endpoint: NWEndpoint) async -> String? {
        let params = NWParameters.tcp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let conn = NWConnection(to: endpoint, using: params)
        return await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            var finished = false
            func finish(_ value: String?) {
                guard !finished else { return }
                finished = true
                conn.cancel()
                cont.resume(returning: value)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case let .hostPort(host, port)? = conn.currentPath?.remoteEndpoint {
                        var h = "\(host)"
                        if let pct = h.firstIndex(of: "%") { h = String(h[..<pct]) }
                        finish("\(h):\(port.rawValue)")
                    } else {
                        finish(nil)
                    }
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }
            conn.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { finish(nil) }
        }
    }
}

// MARK: - Экран настройки

struct PCSyncSettingsView: View {
    @ObservedObject private var sync = PCSync.shared
    @AppStorage(PCSync.enabledKey) private var enabled = false
    @AppStorage(PCSync.addressKey) private var address = ""
    @AppStorage(PCSync.codeKey) private var code = ""
    @AppStorage(PCSync.nameKey) private var pcName = ""

    var body: some View {
        Form {
            Section {
                Toggle("Отправлять поездки на ПК", isOn: $enabled)
            } footer: {
                Text("Поездки из «Слежу» (🔔) передаются программе Dynamic Island на компьютере по Wi-Fi. Дальше ПК сам ведёт отсчёт и обновляет задержки.")
            }

            if enabled {
                Section {
                    if sync.found.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Ищу компьютеры в этой сети…").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(sync.found) { item in
                        Button {
                            Task { await sync.choose(item) }
                        } label: {
                            HStack {
                                Image(systemName: "desktopcomputer")
                                Text(item.name).foregroundStyle(Color.primary)
                                Spacer()
                                if item.name == pcName && !address.isEmpty {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                }
                            }
                        }
                        .buttonStyle(.pressRow)
                    }
                } header: {
                    Text("Компьютеры рядом")
                }

                Section {
                    TextField("192.168.1.20:47390", text: $address)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Код с экрана ПК", text: $code)
                        .keyboardType(.numberPad)
                } header: {
                    Text("Подключение")
                } footer: {
                    Text("Адрес и 4-значный код — в настройках острова на ПК: «Работа → Поездки с iPhone». При первой связи Windows спросит про брандмауэр — разрешите доступ в частных сетях.")
                }

                Section {
                    Button("Проверить связь") { Task { await sync.test() } }
                        .buttonStyle(.pressRow)
                        .disabled(address.isEmpty || sync.busy)
                    Button("Отправить поездки сейчас") { Task { await sync.push(force: true) } }
                        .buttonStyle(.pressRow)
                        .disabled(address.isEmpty || sync.busy)
                    if !sync.status.isEmpty {
                        Text(sync.status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Компьютер")
        .animation(.snappy, value: enabled)
        .animation(.snappy, value: sync.found)
        .animation(.snappy, value: sync.status)
        .onAppear { if enabled { sync.startBrowsing() } }
        .onChange(of: enabled) { _, on in
            if on { sync.startBrowsing() } else { sync.stopBrowsing() }
        }
        .onDisappear { sync.stopBrowsing() }
    }
}
