import SwiftUI

extension Date {
    var hm: String { formatted(date: .omitted, time: .shortened) }
}

func durationText(_ interval: TimeInterval?) -> String {
    guard let interval else { return "–" }
    let minutes = Int(interval / 60)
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
    case "nationalExpress": return Color(red: 0.75, green: 0.1, blue: 0.15)
    case "national": return Color(red: 0.6, green: 0.2, blue: 0.2)
    case "regionalExpress", "regional": return Color(red: 0.35, green: 0.35, blue: 0.4)
    case "suburban": return Color(red: 0.1, green: 0.55, blue: 0.3)
    case "subway": return Color(red: 0.1, green: 0.3, blue: 0.7)
    case "tram": return Color(red: 0.8, green: 0.25, blue: 0.1)
    case "bus": return Color(red: 0.5, green: 0.2, blue: 0.6)
    case "ferry": return Color(red: 0.1, green: 0.5, blue: 0.7)
    default: return .gray
    }
}

struct LineBadge: View {
    let line: Line?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: productSymbol(line?.product))
                .font(.caption2)
            Text(line?.name ?? "?")
                .font(.caption.bold())
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .foregroundStyle(Color(hex: line?.textColor) ?? .white)
        .background(Color(hex: line?.color) ?? productColor(line?.product),
                    in: RoundedRectangle(cornerRadius: 5))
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

struct DelayText: View {
    let delay: Int?
    let cancelled: Bool

    var body: some View {
        if cancelled {
            Text("отменён")
                .font(.caption.bold())
                .foregroundStyle(.red)
        } else if let delay {
            let minutes = delay / 60
            if minutes > 0 {
                Text("+\(minutes)")
                    .font(.caption.bold())
                    .foregroundStyle(minutes >= 5 ? .red : .orange)
            } else if minutes < 0 {
                Text("\(minutes)")
                    .font(.caption.bold())
                    .foregroundStyle(.green)
            } else {
                Text("вовремя")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }
}

/// Плановое время + фактическое, если отличается.
struct TimeLabel: View {
    let planned: Date?
    let actual: Date?
    let delay: Int?
    var cancelled: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(planned?.hm ?? actual?.hm ?? "–")
                .font(.body.monospacedDigit().bold())
                .strikethrough(cancelled)
            if cancelled {
                DelayText(delay: nil, cancelled: true)
            } else if let actual, let delay, delay / 60 != 0 {
                Text(actual.hm)
                    .font(.caption.monospacedDigit().bold())
                    .foregroundStyle(delay > 0 ? .red : .green)
            } else if delay != nil {
                DelayText(delay: delay, cancelled: false)
            }
        }
    }
}

struct PlatformText: View {
    let actual: String?
    let planned: String?

    var body: some View {
        if let value = actual ?? planned {
            let changed = actual != nil && planned != nil && actual != planned
            Text("Путь \(value)")
                .font(.caption.bold())
                .foregroundStyle(changed ? .orange : .secondary)
        }
    }
}

struct ProductIcons: View {
    let products: [String: Bool]?
    private let order = ["nationalExpress", "regional", "suburban", "subway", "tram", "bus"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(order.filter { products?[$0] == true }, id: \.self) { p in
                Image(systemName: productSymbol(p))
                    .font(.caption2)
                    .foregroundStyle(productColor(p))
            }
        }
    }
}

struct ErrorRow: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)
            .font(.callout)
    }
}
