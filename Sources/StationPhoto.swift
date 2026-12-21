import MapKit
import Network
import SwiftUI
import UIKit

/// Фото станций из Википедии: ищем рядом с координатами станции статью о вокзале.
/// Загружается только при открытии станции и только если включено в настройках.
enum PhotoSettings {
    static let enabledKey = "stationPhotos"
    static let wifiOnlyKey = "photosWifiOnly"
    /// Нет фото в Википедии — показывать панораму улицы Apple
    static let streetKey = "photosStreet"
}

struct StationPhotoResult: @unchecked Sendable {
    let image: UIImage
    let title: String
    var isStreet = false

    var credit: String { isStreet ? "Панорама улицы: Apple Look Around" : "Фото: Википедия · \(title)" }
}

/// Панорама улицы у остановки (Apple Look Around) — запасной вариант, если фото нет.
@MainActor
enum StreetView {
    /// nil — у Apple здесь нет панорамы; ошибка — нет сети, попробуем позже
    static func image(latitude: Double, longitude: Double) async throws -> UIImage? {
        let request = MKLookAroundSceneRequest(
            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        guard let scene = try await request.scene else { return nil }
        let options = MKLookAroundSnapshotter.Options()
        options.size = CGSize(width: 400, height: 260)
        return try await MKLookAroundSnapshotter(scene: scene, options: options).snapshot.image
    }
}

actor StationPhotos {
    static let shared = StationPhotos()

    private var cache: [String: StationPhotoResult] = [:]
    /// Станции, для которых Википедия точно ничего не нашла
    private var misses: Set<String> = []
    private var streetCache: [String: StationPhotoResult] = [:]
    private var streetMisses: Set<String> = []

    private struct WikiResponse: Decodable {
        struct Query: Decodable { let pages: [String: Page] }
        struct Page: Decodable {
            let index: Int?
            let title: String
            let thumbnail: Thumb?
        }
        struct Thumb: Decodable { let source: String }
        let query: Query?
    }

    private let keywords = ["bahnhof", "haltepunkt", "hauptbahnhof", "station", "busbahnhof"]

    /// Запросы, которые уже идут: много строк списка просят одну и ту же станцию
    private var inflight: [String: Task<StationPhotoResult?, Never>] = [:]

    /// Сначала фото из Википедии; если его точно нет и это разрешено — панорама улицы.
    func photo(for stop: Stop, allowCellular: Bool, street: Bool) async -> StationPhotoResult? {
        let key = stop.key
        if let hit = cache[key] { return hit }
        if !misses.contains(key) {
            let found = await shared("wiki-" + key) {
                await self.load(stop, key: key, allowCellular: allowCellular)
            }
            if let found { return found }
        }
        guard street, misses.contains(key) else { return nil }
        if let hit = streetCache[key] { return hit }
        if streetMisses.contains(key) { return nil }
        return await shared("street-" + key) {
            await self.loadStreet(stop, key: key, allowCellular: allowCellular)
        }
    }

    private func shared(_ id: String,
                        _ work: @escaping @Sendable () async -> StationPhotoResult?) async -> StationPhotoResult? {
        if let running = inflight[id] { return await running.value }
        let task = Task { await work() }
        inflight[id] = task
        let result = await task.value
        inflight[id] = nil
        return result
    }

    private func loadStreet(_ stop: Stop, key: String, allowCellular: Bool) async -> StationPhotoResult? {
        guard let lat = stop.latitude, let lon = stop.longitude else { return nil }
        // MapKit не умеет «только Wi-Fi», поэтому проверяем сеть сами
        if !allowCellular, await !Self.onWifi() { return nil }
        do {
            guard let image = try await StreetView.image(latitude: lat, longitude: lon) else {
                streetMisses.insert(key)
                return nil
            }
            let result = StationPhotoResult(image: image, title: stop.displayName, isStreet: true)
            streetCache[key] = result
            return result
        } catch {
            return nil
        }
    }

    private static func onWifi() async -> Bool {
        for await path in NWPathMonitor() {
            return path.status == .satisfied && !path.isExpensive
        }
        return false
    }

    private func load(_ stop: Stop, key: String, allowCellular: Bool) async -> StationPhotoResult? {
        guard let lat = stop.latitude, let lon = stop.longitude else { return nil }

        var comps = URLComponents(string: "https://de.wikipedia.org/w/api.php")!
        comps.queryItems = [
            .init(name: "action", value: "query"),
            .init(name: "format", value: "json"),
            .init(name: "generator", value: "geosearch"),
            .init(name: "ggscoord", value: "\(lat)|\(lon)"),
            .init(name: "ggsradius", value: "400"),
            .init(name: "ggslimit", value: "10"),
            .init(name: "prop", value: "pageimages"),
            .init(name: "piprop", value: "thumbnail"),
            .init(name: "pithumbsize", value: "900"),
        ]
        guard let url = comps.url else { return nil }

        do {
            let data = try await fetch(url, allowCellular: allowCellular)
            let response = try JSONDecoder().decode(WikiResponse.self, from: data)
            let pages = (response.query?.pages.values.map { $0 } ?? [])
                .sorted { ($0.index ?? 0) < ($1.index ?? 0) }
            let match = pages.first { page in
                page.thumbnail != nil && keywords.contains { page.title.lowercased().contains($0) }
            }
            guard let match, let thumb = match.thumbnail, let imageURL = URL(string: thumb.source) else {
                misses.insert(key)
                return nil
            }
            let imageData = try await fetch(imageURL, allowCellular: allowCellular)
            guard let image = UIImage(data: imageData) else { return nil }
            let result = StationPhotoResult(image: image, title: match.title)
            cache[key] = result
            return result
        } catch {
            // нет сети / только Wi-Fi — попробуем в следующий раз
            return nil
        }
    }

    private func fetch(_ url: URL, allowCellular: Bool) async throws -> Data {
        var request = URLRequest(url: url)
        request.allowsCellularAccess = allowCellular
        request.allowsExpensiveNetworkAccess = allowCellular
        request.setValue("Zugplan-iOS/1.4 (personal sideloaded app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

/// Фото станции как фон: непрозрачное у своего края, к центру плавно исчезает.
struct FadedStationPhoto: View {
    let stop: Stop?
    /// true — фото у левого края, false — у правого
    let leading: Bool
    /// Задано — фото целиком, без среза, с такой непрозрачностью (для плиток)
    var strength: Double? = nil

    @AppStorage(PhotoSettings.enabledKey) private var enabled = true
    @AppStorage(PhotoSettings.wifiOnlyKey) private var wifiOnly = false
    @AppStorage(PhotoSettings.streetKey) private var street = true
    @Environment(\.colorScheme) private var scheme
    @AppStorage(PhotoCut.key) private var cut = PhotoCut.diagonal.rawValue
    @State private var photo: StationPhotoResult?

    /// Фото занимает только внешнюю часть своей половины, к центру не доходит
    @ViewBuilder
    private func mask(size: CGSize) -> some View {
        let fadeDir: (UnitPoint, UnitPoint) = leading ? (.leading, .trailing) : (.trailing, .leading)
        if strength != nil {
            Rectangle()
        } else if PhotoCut(rawValue: cut) == .soft {
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black.opacity(0.75), location: 0.2),
                                   .init(color: .black.opacity(0.3), location: 0.5),
                                   .init(color: .clear, location: 0.8)],
                           startPoint: fadeDir.0, endPoint: fadeDir.1)
        } else {
            // срез под 45°: смещение по горизонтали равно высоте
            DiagonalCut(leading: leading, topWidth: min(size.width * 0.72, size.height + size.width * 0.3))
                .fill(LinearGradient(colors: [.black, .black.opacity(0.55)],
                                     startPoint: fadeDir.0, endPoint: fadeDir.1))
                // широкая растушёвка скошенного края, без резкой границы
                .blur(radius: 22)
        }
    }

    var body: some View {
        GeometryReader { geo in
            if enabled, let photo {
                Image(uiImage: photo.image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .mask { mask(size: geo.size) }
                    .opacity(strength ?? (scheme == .dark ? 0.5 : 0.35))
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .task(id: "\(enabled)-\(wifiOnly)-\(street)-\(stop?.key ?? "")") {
            guard enabled, let stop else { photo = nil; return }
            let result = await StationPhotos.shared.photo(for: stop, allowCellular: !wifiOnly, street: street)
            withAnimation(.easeOut(duration: 0.3)) { photo = result }
        }
    }
}

/// Трапеция со скошенным под 45° внутренним краем
struct DiagonalCut: Shape {
    let leading: Bool
    /// Ширина по верхнему краю (по нижнему — на высоту меньше)
    let topWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let top = min(topWidth, rect.width)
        let bottom = max(top - rect.height, 0)
        var p = Path()
        if leading {
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + top, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + bottom, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        } else {
            // зеркально: скос идёт параллельно левому («/» слева и «/» справа)
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - bottom, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - top, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
        p.closeSubpath()
        return p
    }
}

/// Фон строки поездки: слева станция отправления, справа — прибытия
struct RoutePhotoBackground: View {
    let from: Stop?
    let to: Stop?

    var body: some View {
        ZStack {
            Color(.secondarySystemGroupedBackground)
            HStack(spacing: 0) {
                FadedStationPhoto(stop: from, leading: true)
                FadedStationPhoto(stop: to, leading: false)
            }
        }
    }
}

/// Шапка с фото станции. Пустая, если фото нет или они отключены.
struct StationPhotoHeader: View {
    let stop: Stop

    @AppStorage(PhotoSettings.enabledKey) private var enabled = true
    @AppStorage(PhotoSettings.wifiOnlyKey) private var wifiOnly = false
    @AppStorage(PhotoSettings.streetKey) private var street = true
    @State private var photo: StationPhotoResult?

    var body: some View {
        Group {
            if enabled, let photo {
                ZStack(alignment: .bottomLeading) {
                    Image(uiImage: photo.image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 180)
                        .frame(maxWidth: .infinity)
                        .clipped()
                    LinearGradient(colors: [.clear, .black.opacity(0.55)],
                                   startPoint: .center, endPoint: .bottom)
                    Text(photo.credit)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(8)
                }
                .frame(height: 180)
                .transition(.opacity)
            }
        }
        .task(id: "\(enabled)-\(wifiOnly)-\(street)-\(stop.key)") {
            guard enabled else { photo = nil; return }
            let result = await StationPhotos.shared.photo(for: stop, allowCellular: !wifiOnly, street: street)
            withAnimation(.easeOut(duration: 0.25)) { photo = result }
        }
    }
}
