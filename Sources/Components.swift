import SwiftUI

extension Date {
    var hm: String { formatted(date: .omitted, time: .shortened) }

    /// «пн, 21 декабря 2026 г.»
    var ruLongDate: String {
        formatted(Date.FormatStyle(locale: Locale(identifier: "ru_RU"))
            .weekday(.abbreviated).day().month(.wide).year())
    }

    /// «21 дек., 23:26»
    var ruShortDateTime: String {
        formatted(Date.FormatStyle(locale: Locale(identifier: "ru_RU"))
            .day().month(.abbreviated).hour().minute())
    }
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

/// Своя палитра по виду транспорта (цвета из данных перевозчиков бывают случайными и кислотными)
func paletteHex(product: String?, name: String?) -> String {
    switch product {
    case "nationalExpress": return "2E4A70"   // ICE — глубокий синий
    case "national": return "5A4A9C"          // IC / EC — индиго
    case "regionalExpress": return "A3366E"   // RE — малиновый
    case "regional":
        return (name ?? "").hasPrefix("RE") ? "A3366E" : "C9702A"  // RB — янтарный
    case "suburban": return "1F8A4E"          // S-Bahn — зелёный
    case "subway": return "2364C4"            // U-Bahn — синий
    case "tram": return "D0463B"              // трамвай — алый
    case "bus": return "7A45A8"               // автобус — фиолетовый
    case "ferry": return "128FA3"             // паром — бирюзовый
    default: return "5F6673"
    }
}

func lineColor(_ line: Line?) -> Color {
    Color(hex: paletteHex(product: line?.product, name: line?.name)) ?? .gray
}

func productColor(_ product: String?) -> Color {
    Color(hex: paletteHex(product: product, name: nil)) ?? .gray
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
    var large: Bool = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: productSymbol(line?.product))
                .font(large ? .subheadline : .caption)
            Rectangle()
                .frame(width: 1, height: large ? 18 : 14)
                .opacity(0.5)
            Text((full ? line?.fullName : line?.name) ?? line?.name ?? "?")
                .font(large ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, large ? 10 : 8)
        .padding(.vertical, large ? 6 : 4)
        .foregroundStyle(.white)
        .background(lineColor(line), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .fixedSize()
    }
}

/// Маленький серый значок-свойство поездки (велосипед, доступность и т.п.)
struct FeatureChip: View {
    let icon: String
    var crossed: Bool = false

    var body: some View {
        Image(systemName: icon)
            .font(.subheadline)
            .foregroundStyle(crossed ? Color.secondary : Color.primary)
            .frame(width: 34, height: 30)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                if crossed {
                    Rectangle()
                        .fill(Color.secondary)
                        .frame(width: 26, height: 2)
                        .rotationEffect(.degrees(-35))
                }
            }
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

    private var font: Font { large ? .title3.weight(.semibold) : .body.weight(.medium) }

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(planned?.hm ?? actual?.hm ?? "–")
                .font(font)
                .monospacedDigit()
                .strikethrough(cancelled)
                .rolling(planned)
            if cancelled {
                Text("отменён")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.late)
            } else if realtime, let actual {
                Text(actual.hm)
                    .font(font)
                    .monospacedDigit()
                    .foregroundStyle(delayMinutes >= 6 ? Theme.late : Theme.onTime)
                    .rolling(actual)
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
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(changed ? Theme.late : Theme.platform,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .fixedSize()
                .rolling(value)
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
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 18)
                    .background(productColor(p), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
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
                .foregroundStyle(Color.secondary)
                .frame(width: 22)
            Text(stop.displayName)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            ProductIcons(products: stop.products)
        }
        .contentShape(Rectangle())
        .tint(Color.primary)
    }
}

struct RouteRow: View {
    let route: SavedRoute
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().stroke(Color.secondary, lineWidth: 2).frame(width: 8, height: 8)
                    Text(route.from.displayName).lineLimit(1).foregroundStyle(Color.primary)
                }
                HStack(spacing: 6) {
                    Circle().fill(Color.secondary).frame(width: 8, height: 8)
                    Text(route.to.displayName).lineLimit(1).foregroundStyle(Color.primary)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.secondary)
        }
        .contentShape(Rectangle())
    }
}
