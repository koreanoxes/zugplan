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

private extension ActivityViewContext where Attributes == TripActivityAttributes {
    var lineTint: Color { color(hex: attributes.lineColor) }
    /// Поезд уже отправился (staleDate = время отправления)
    var departed: Bool { isStale || state.departure <= Date() }
    var target: Date { departed ? state.arrival : state.departure }
}

/// Отсчёт до отправления, после отправления — до прибытия.
/// Стиль .timer сам обновляется и показывает «12:34», а больше часа — «4:24:47».
private struct Countdown: View {
    let context: ActivityViewContext<TripActivityAttributes>

    var body: some View {
        if context.state.cancelled {
            Text("отменён").foregroundStyle(lateColor)
        } else {
            Text(context.target, style: .timer)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Значок линии: сплошная плашка цвета линии, белый значок и номер
private struct LineChip: View {
    let attributes: TripActivityAttributes
    var large = false

    var body: some View {
        HStack(spacing: large ? 5 : 3) {
            Image(systemName: symbol(for: attributes.product))
                .font(large ? .footnote.weight(.semibold) : .caption2.weight(.semibold))
            Text(attributes.lineName)
                .font(large ? .subheadline.weight(.bold) : .caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, large ? 9 : 6)
        .padding(.vertical, large ? 4 : 2)
        .background(color(hex: attributes.lineColor),
                    in: RoundedRectangle(cornerRadius: large ? 8 : 6, style: .continuous))
    }
}

private struct PlatformChip: View {
    let platform: String

    var body: some View {
        Text("Пл. \(platform)")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(platformColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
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
                Text(hm(planned))
                    .font(.title3.weight(.bold))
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

/// Полоса поездки: сама заполняется от отправления до прибытия
private struct TripProgress: View {
    let context: ActivityViewContext<TripActivityAttributes>

    var body: some View {
        let start = context.state.departure
        let end = max(context.state.arrival, start.addingTimeInterval(60))
        ProgressView(timerInterval: start...end, countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(context.lineTint)
        .labelsHidden()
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
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LineChip(attributes: context.attributes, large: true)
                        .padding(.leading, 6)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let p = context.state.platform {
                        PlatformChip(platform: p)
                            .padding(.trailing, 6)
                            .padding(.top, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        HStack(alignment: .top) {
                            TimeColumn(planned: context.state.plannedDeparture,
                                       actual: context.state.departure,
                                       realtime: context.state.realtime,
                                       station: context.attributes.fromName)
                            Spacer(minLength: 8)
                            TimeColumn(planned: context.state.plannedArrival,
                                       actual: context.state.arrival,
                                       realtime: context.state.realtime,
                                       station: context.attributes.toName,
                                       alignment: .trailing)
                        }
                        TripProgress(context: context)
                        HStack {
                            Text(context.departed ? "До прибытия" : "До отправления")
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.7))
                            Spacer()
                            Countdown(context: context)
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(context.lineTint)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                // значок целиком в цвете линии
                HStack(spacing: 3) {
                    Image(systemName: symbol(for: context.attributes.product))
                        .font(.caption2.weight(.bold))
                    Text(context.attributes.lineName)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(context.lineTint, in: Capsule())
            } compactTrailing: {
                Countdown(context: context)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(context.lineTint)
                    .frame(maxWidth: 62)
            } minimal: {
                Image(systemName: symbol(for: context.attributes.product))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(context.lineTint, in: Circle())
            }
            .keylineTint(context.lineTint)
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<TripActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                LineChip(attributes: context.attributes, large: true)
                if !context.attributes.direction.isEmpty {
                    Text("→ \(context.attributes.direction)")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let p = context.state.platform {
                    PlatformChip(platform: p)
                }
            }
            HStack(alignment: .top) {
                TimeColumn(planned: context.state.plannedDeparture,
                           actual: context.state.departure,
                           realtime: context.state.realtime,
                           station: context.attributes.fromName)
                Spacer(minLength: 8)
                TimeColumn(planned: context.state.plannedArrival,
                           actual: context.state.arrival,
                           realtime: context.state.realtime,
                           station: context.attributes.toName,
                           alignment: .trailing)
            }
            TripProgress(context: context)
            HStack {
                Text(context.departed ? "До прибытия" : "До отправления")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                Countdown(context: context)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(context.lineTint)
                Spacer()
                Text(context.attributes.changes == 0 ? "без пересадок" : "пересадок: \(context.attributes.changes)")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}
