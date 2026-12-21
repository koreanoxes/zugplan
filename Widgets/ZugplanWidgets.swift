import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ZugplanWidgetBundle: WidgetBundle {
    var body: some Widget {
        TripLiveActivity()
    }
}

// MARK: - Вспомогательное

private func symbol(for product: String) -> String {
    switch product {
    case "nationalExpress", "national": return "train.side.front.car"
    case "regionalExpress", "regional": return "train.side.middle.car"
    case "suburban": return "lightrail"
    case "subway": return "tram.tunnel.fill"
    case "tram": return "tram.fill"
    case "bus": return "bus.fill"
    case "ferry": return "ferry.fill"
    default: return "tram.fill"
    }
}

/// Цвет линии приходит уже из палитры приложения (см. LiveActivityManager)
private func color(hex: String?) -> Color {
    let fallback = Color(red: 0.36, green: 0.40, blue: 0.45)
    guard var s = hex?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return fallback }
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return fallback }
    return Color(red: Double((v >> 16) & 0xFF) / 255,
                 green: Double((v >> 8) & 0xFF) / 255,
                 blue: Double(v & 0xFF) / 255)
}

private let onTimeColor = Color(red: 0.50, green: 0.82, blue: 0.40)
private let lateColor = Color(red: 1.0, green: 0.42, blue: 0.38)
private let platformColor = Color(red: 0.16, green: 0.30, blue: 0.70)

private func hm(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

/// Что сейчас главное: какой транспорт, до какого момента считать и как это назвать.
/// Считается в момент отрисовки; iOS перерисовывает остров на каждой пересадке (staleDate).
private struct Focus {
    let line: String
    let product: String
    let color: Color
    let platform: String?
    let target: Date
    let label: String
    let index: Int?

    init(_ context: ActivityViewContext<TripActivityAttributes>, now: Date = Date()) {
        let a = context.attributes
        if let legs = context.legs, let i = legs.currentIndex(at: now) {
            let leg = legs[i]
            line = leg.line
            product = leg.product
            color = ZugplanWidgets_color(leg.color)
            platform = leg.platform
            index = i
            if leg.departure > now {
                target = leg.departure
                label = i == 0 ? "До отправления" : "До пересадки на \(leg.line)"
            } else {
                target = leg.arrival
                label = i == legs.count - 1 ? "До прибытия" : "До выхода: \(leg.to)"
            }
        } else {
            // старая активность без списка частей
            line = a.lineName
            product = a.product
            color = ZugplanWidgets_color(a.lineColor)
            platform = context.state.platform
            index = nil
            let departed = context.isStale || context.state.departure <= now
            target = departed ? context.state.arrival : context.state.departure
            label = departed ? "До прибытия" : "До отправления"
        }
    }
}

private extension ActivityViewContext where Attributes == TripActivityAttributes {
    var legs: [TripLegInfo]? { state.legs ?? attributes.legs }
}

private func ZugplanWidgets_color(_ hex: String?) -> Color { color(hex: hex) }

/// Отсчёт: «12:34», больше часа — «4:24:47»
private struct Countdown: View {
    let target: Date
    let cancelled: Bool

    var body: some View {
        if cancelled {
            Text("отменён").foregroundStyle(lateColor)
        } else {
            Text(target, style: .timer)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Плашка линии: сплошной цвет, белый значок и номер
private struct LineChip: View {
    let line: String
    let product: String
    let color: Color
    var large = false

    var body: some View {
        HStack(spacing: large ? 5 : 3) {
            Image(systemName: symbol(for: product))
                .font(large ? .footnote.weight(.semibold) : .caption2.weight(.semibold))
            Text(line)
                .font(large ? .subheadline.weight(.bold) : .caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, large ? 9 : 6)
        .padding(.vertical, large ? 4 : 2)
        .background(color, in: RoundedRectangle(cornerRadius: large ? 8 : 6, style: .continuous))
    }
}

private struct PlatformChip: View {
    let platform: String
    var small = false

    var body: some View {
        Text("Пл. \(platform)")
            .font(small ? .caption2.weight(.bold) : .subheadline.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, small ? 5 : 8)
            .padding(.vertical, small ? 1 : 3)
            .background(platformColor, in: RoundedRectangle(cornerRadius: small ? 4 : 6, style: .continuous))
    }
}

/// Время: плановое и (при онлайн-данных) фактическое цветом опоздания
private struct TimeColumn: View {
    let planned: Date
    let actual: Date
    let realtime: Bool
    let station: String
    var alignment: HorizontalAlignment = .leading

    private var late: Bool { actual.timeIntervalSince(planned) >= 6 * 60 }

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            HStack(spacing: 4) {
                Text(hm(planned)).font(.title3.weight(.bold))
                if realtime && abs(actual.timeIntervalSince(planned)) >= 60 {
                    Text(hm(actual))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(late ? lateColor : onTimeColor)
                }
            }
            .monospacedDigit()
            Text(station)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
        }
    }
}

/// Отрезок полосы, который сам заполняется от start до end
private struct FillingSegment: View {
    let start: Date
    let end: Date
    let tint: Color

    var body: some View {
        ProgressView(timerInterval: start...max(end, start.addingTimeInterval(60)), countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(tint)
        .labelsHidden()
    }
}

/// Полоса поездки как в приложении: каждый транспорт — свой отрезок своего цвета
/// (длина по времени в пути), пересадки — серые точки между ними.
private struct TripProgress: View {
    let context: ActivityViewContext<TripActivityAttributes>
    let tint: Color

    var body: some View {
        if let legs = context.legs, legs.count > 1 {
            GeometryReader { geo in
                let gaps = legs.count - 1
                let dot: CGFloat = 4, spacing: CGFloat = 3
                let available = max(geo.size.width - CGFloat(gaps) * (dot + spacing * 2), 10)
                let secs = legs.map { max($0.arrival.timeIntervalSince($0.departure), 60) }
                let total = secs.reduce(0, +)
                // короткие поездки не должны исчезать: минимум 14 pt
                let minW: CGFloat = min(14, available / CGFloat(legs.count))
                let raw = secs.map { max(available * CGFloat($0 / total), minW) }
                let scale = available / raw.reduce(0, +)
                HStack(spacing: spacing) {
                    ForEach(Array(legs.enumerated()), id: \.offset) { i, leg in
                        if i > 0 {
                            Circle().fill(.white.opacity(0.35)).frame(width: dot, height: dot)
                        }
                        FillingSegment(start: leg.departure, end: leg.arrival, tint: color(hex: leg.color))
                            .frame(width: raw[i] * scale)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 6)
        } else {
            FillingSegment(start: context.state.departure, end: context.state.arrival, tint: tint)
        }
    }
}

/// Список частей поездки: линия, откуда, путь, время и «через сколько»
private struct LegList: View {
    let legs: [TripLegInfo]
    let current: Int?
    var maxRows = 4
    var compact = false

    var body: some View {
        let now = Date()
        // уже проеханные не нужны; в острове текущий транспорт и так наверху — показываем следующие
        let base = current ?? 0
        let start = min(compact ? base + 1 : base, legs.count)
        let shown = Array(legs.enumerated()).dropFirst(start).prefix(maxRows)
        VStack(spacing: compact ? 4 : 6) {
            ForEach(Array(shown), id: \.offset) { i, leg in
                if compact {
                    // одна строка: линия · станция пересадки · время · через сколько
                    HStack(spacing: 6) {
                        LineChip(line: leg.line, product: leg.product, color: color(hex: leg.color))
                        Text(leg.from)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(hm(leg.departure))
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                        if leg.departure > now {
                            Text(timerInterval: now...leg.departure, countsDown: true)
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(color(hex: leg.color))
                                .multilineTextAlignment(.trailing)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                } else {
                HStack(spacing: 8) {
                    LineChip(line: leg.line, product: leg.product, color: color(hex: leg.color))
                        .frame(minWidth: 48, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(i == 0 ? leg.from : "пересадка · \(leg.from)")
                            .font(.caption)
                            .lineLimit(1)
                        if !compact, let p = leg.platform {
                            Text("Пл. \(p)")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(hm(leg.departure))
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                        Group {
                            if leg.departure > now {
                                // останавливается на 0:00, а не считает дальше
                                Text(timerInterval: now...leg.departure, countsDown: true)
                            } else if leg.arrival > now {
                                Text("в пути")
                            } else {
                                Text("✓")
                            }
                        }
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(color(hex: leg.color).opacity(0.95))
                        .frame(maxWidth: 64, alignment: .trailing)
                    }
                }
                }
            }
        }
    }
}

// MARK: - Live Activity

struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let focus = Focus(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LineChip(line: focus.line, product: focus.product, color: focus.color, large: true)
                        .padding(.leading, 6)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let p = focus.platform {
                        PlatformChip(platform: p)
                            .padding(.trailing, 6)
                            .padding(.top, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 7) {
                        HStack {
                            Text(focus.label)
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                            Spacer()
                            Countdown(target: focus.target, cancelled: context.state.cancelled)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(focus.color)
                        }
                        TripProgress(context: context, tint: focus.color)
                        if let legs = context.legs, legs.count > 1 {
                            // в острове мало места: две следующие пересадки в одну строку
                            LegList(legs: legs, current: focus.index, maxRows: 2, compact: true)
                        } else {
                            HStack {
                                Text("\(context.attributes.fromName) → \(context.attributes.toName)")
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(hm(context.state.departure)) – \(hm(context.state.arrival))")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                // значок целиком в цвете текущего транспорта
                HStack(spacing: 3) {
                    Image(systemName: symbol(for: focus.product))
                        .font(.caption2.weight(.bold))
                    Text(focus.line)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(focus.color, in: Capsule())
            } compactTrailing: {
                Countdown(target: focus.target, cancelled: context.state.cancelled)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(focus.color)
                    .frame(maxWidth: 62)
            } minimal: {
                Image(systemName: symbol(for: focus.product))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(focus.color, in: Circle())
            }
            .keylineTint(focus.color)
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<TripActivityAttributes>

    var body: some View {
        let focus = Focus(context)
        // экран блокировки — не выше ~160 pt, иначе iOS обрезает верх: всё компактно
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LineChip(line: focus.line, product: focus.product, color: focus.color, large: true)
                if let p = focus.platform {
                    PlatformChip(platform: p, small: true)
                }
                Text(focus.label)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Countdown(target: focus.target, cancelled: context.state.cancelled)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(focus.color)
            }
            HStack(spacing: 4) {
                Text("\(context.attributes.fromName) → \(context.attributes.toName)")
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 4)
                Text("прибытие \(hm(context.state.arrival))")
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(context.state.realtime &&
                                     context.state.arrival.timeIntervalSince(context.state.plannedArrival) >= 6 * 60
                                     ? lateColor : .white)
            }
            .font(.caption)
            TripProgress(context: context, tint: focus.color)
            if let legs = context.legs, legs.count > 1 {
                LegList(legs: legs, current: focus.index, maxRows: 2, compact: true)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}
