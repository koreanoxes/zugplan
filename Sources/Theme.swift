import SwiftUI

// MARK: - Цвета и оформление

enum Theme {
    static let accent = Color(red: 0.86, green: 0.09, blue: 0.17)
    static let accentDeep = Color(red: 0.50, green: 0.03, blue: 0.10)
    /// Фон карточек — сам подстраивается под светлую/тёмную тему
    static let card = Color(.secondarySystemGroupedBackground)
    static let page = Color(.systemGroupedBackground)
    static let field = Color(.tertiarySystemFill)
}

enum Appearance: Int, CaseIterable, Identifiable {
    case system, light, dark
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .system: return "Системная"
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View { modifier(CardModifier(padding: padding)) }
}

// MARK: - Общие элементы

struct SectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold())
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
            }
        }
    }
}

struct StatusInfo {
    let text: String
    let color: Color
    let icon: String

    static func make(cancelled: Bool, platformChanged: Bool, delay: Int?) -> StatusInfo {
        if cancelled {
            return StatusInfo(text: "Отменён", color: .red, icon: "xmark.circle.fill")
        }
        if platformChanged {
            return StatusInfo(text: "Смена пути", color: .orange, icon: "exclamationmark.triangle.fill")
        }
        guard let delay else {
            return StatusInfo(text: "По плану", color: .gray, icon: "clock")
        }
        let minutes = delay / 60
        if minutes >= 5 {
            return StatusInfo(text: "+\(minutes) мин", color: .red, icon: "clock.badge.exclamationmark.fill")
        }
        if minutes >= 1 {
            return StatusInfo(text: "+\(minutes) мин", color: .orange, icon: "clock.fill")
        }
        return StatusInfo(text: "Вовремя", color: .green, icon: "checkmark.circle.fill")
    }

    static func forJourney(_ j: Journey) -> StatusInfo {
        let delays = [j.rideLegs.first?.departureDelay, j.rideLegs.last?.arrivalDelay].compactMap { $0 }
        let changed = j.rideLegs.contains { leg in
            platformChanged(leg.departurePlatform, leg.plannedDeparturePlatform)
                || platformChanged(leg.arrivalPlatform, leg.plannedArrivalPlatform)
        }
        return make(cancelled: j.isCancelled, platformChanged: changed, delay: delays.max())
    }

    static func forDeparture(_ d: Departure) -> StatusInfo {
        make(cancelled: d.cancelled == true,
             platformChanged: platformChanged(d.platform, d.plannedPlatform),
             delay: d.delay)
    }

    static func forLeg(_ l: Leg) -> StatusInfo {
        make(cancelled: l.isCancelled,
             platformChanged: platformChanged(l.departurePlatform, l.plannedDeparturePlatform),
             delay: l.departureDelay ?? l.arrivalDelay)
    }
}

func platformChanged(_ actual: String?, _ planned: String?) -> Bool {
    if let actual, let planned { return actual != planned }
    return false
}

struct StatusPill: View {
    let status: StatusInfo

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.icon).font(.caption2)
            Text(status.text).font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(status.color)
        .background(status.color.opacity(0.15), in: Capsule())
        .fixedSize()
    }
}

/// Крупное время для карточек поездок
struct BigTime: View {
    let planned: Date?
    let actual: Date?
    let delay: Int?
    var cancelled: Bool = false
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(planned?.hm ?? actual?.hm ?? "–")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .monospacedDigit()
                .strikethrough(cancelled)
            if !cancelled, let actual, let delay, delay / 60 != 0 {
                Text(actual.hm)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(delay > 0 ? Color.red : Color.green)
            }
        }
    }
}

/// Линия с точками между временем отправления и прибытия
struct RouteLine: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle().frame(width: 7, height: 7)
            Rectangle().frame(height: 2)
            Circle().frame(width: 7, height: 7)
        }
        .foregroundStyle(.secondary)
    }
}

struct InfoChip: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption)
            Text(text).font(.caption.weight(.medium)).lineLimit(1)
        }
        .foregroundStyle(.secondary)
    }
}

func productShortName(_ product: String?) -> String? {
    switch product {
    case "nationalExpress": return "ICE"
    case "national": return "IC/EC"
    case "regionalExpress", "regional": return "RE/RB"
    case "suburban": return "S-Bahn"
    case "subway": return "U-Bahn"
    case "tram": return "Tram"
    case "bus": return "Bus"
    case "ferry": return "Fähre"
    default: return nil
    }
}

/// Плитка-«обложка» станции: градиент + иконка вместо фото
struct StationArtwork: View {
    var cornerRadius: CGFloat = 14
    var symbolSize: CGFloat = 44

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent, Theme.accentDeep],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "building.columns.fill")
                .font(.system(size: symbolSize))
                .foregroundStyle(.white.opacity(0.9))
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
