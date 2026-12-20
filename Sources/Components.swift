import SwiftUI

extension Date {
    var hm: String { formatted(date: .omitted, time: .shortened) }
}

func durationText(_ interval: TimeInterval?) -> String {
    guard let interval else { return "–" }
    let minutes = max(Int(interval / 60), 0)
    if minutes < 60 { return "\(minutes) мин" }
    return "\(minutes / 60) ч \(minutes % 60) мин"
}

func productSymbol(_ product: String?) -> String {
    switch product {
    case "nationalExpress", "national": return "train.side.front.car"
    case "regionalExpress", "regional": return "train.side.middle.car"
    case "suburban": return "lightrail"
    case "subway": return "tram.tunnel.fill"
    case "tram": return "tram.fill"
    case "bus": return "bus"
    case "ferry": return "ferry"
    case "taxi": return "car"
    default: return "tram"
    }
}

func productColor(_ product: String?) -> Color {
    switch product {
    case "suburban": return Color(red: 0.2, green: 0.5, blue: 0.25)
    case "subway": return Color(red: 0.1, green: 0.3, blue: 0.7)
    case "tram": return Color(red: 0.75, green: 0.25, blue: 0.15)
    case "bus": return Color(red: 0.5, green: 0.3, blue: 0.65)
    default: return Color(.systemGray)
    }
}

extension Color {
    /// "00beb7" или "#00beb7" → Color; nil, если строка пустая или неверная
    init?(hex: String?) {
        guard var s = hex?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}

// MARK: - Линия

struct LineBadge: View {
    let line: Line?
    var full: Bool = false

    private var background: Color { Color(hex: line?.color) ?? productColor(line?.product) }
    private var foreground: Color { Color(hex: line?.textColor) ?? .white }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: productSymbol(line?.product))
                .font(.caption)
            Rectangle()
                .frame(width: 1, height: 14)
                .opacity(0.6)
            Text((full ? line?.fullName : line?.name) ?? line?.name ?? "?")
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(foreground)
        .background(background, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .fixedSize()
    }
}

// MARK: - Время

/// Плановое время, под ним — фактическое (зелёным, если опоздание меньше 6 мин, иначе красным).
struct TimeStack: View {
    let planned: Date?
    let actual: Date?
    var realtime: Bool = false
    var cancelled: Bool = false
    var large: Bool = false
    var alignment: HorizontalAlignment = .leading

    private var delayMinutes: Int {
        guard let planned, let actual else { return 0 }
        return Int(actual.timeIntervalSince(planned) / 60)
    }

    private var font: Font { large ? .title3.weight(.bold) : .body.weight(.semibold) }

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(planned?.hm ?? actual?.hm ?? "–")
                .font(font)
                .monospacedDigit()
                .strikethrough(cancelled)
            if cancelled {
                Text("отменён")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.late)
            } else if realtime, let actual {
                Text(actual.hm)
                    .font(font)
                    .monospacedDigit()
                    .foregroundStyle(delayMinutes >= 6 ? Theme.late : Theme.onTime)
            }
        }
    }
}

// MARK: - Путь

struct PlatformBadge: View {
    let actual: String?
    let planned: String?
    var realtime: Bool = false

    var body: some View {
        if let value = actual ?? planned {
            let changed = platformChanged(actual, planned, realtime: realtime)
            Text("Пл. \(value)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(changed ? Theme.late : Theme.platform,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .fixedSize()
        }
    }
}

// MARK: - Прочее

struct ProductIcons: View {
    let products: [String: Bool]?
    private let order = ["nationalExpress", "regional", "suburban", "subway", "tram", "bus"]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(order.filter { products?[$0] == true }, id: \.self) { p in
                Image(systemName: productSymbol(p))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ErrorRow: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(Theme.late)
            .font(.callout)
    }
}

struct StationRow: View {
    let stop: Stop
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Text(stop.displayName)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            ProductIcons(products: stop.products)
        }
        .contentShape(Rectangle())
    }
}

struct RouteRow: View {
    let route: SavedRoute
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(route.from.displayName).lineLimit(1)
                Text(route.to.displayName).lineLimit(1).foregroundStyle(.secondary)
            }
            .font(.subheadline)
            Spacer(minLength: 4)
        }
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}
