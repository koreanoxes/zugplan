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
    case "bus": return "bus"
    case "ferry": return "ferry"
    default: return "tram"
    }
}

private func color(hex: String?) -> Color {
    guard var s = hex?.trimmingCharacters(in: .whitespaces), !s.isEmpty else {
        return Color(red: 0.92, green: 0.18, blue: 0.22)
    }
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return Color(red: 0.92, green: 0.18, blue: 0.22) }
    return Color(red: Double((v >> 16) & 0xFF) / 255,
                 green: Double((v >> 8) & 0xFF) / 255,
                 blue: Double(v & 0xFF) / 255)
}

private let onTimeColor = Color(red: 0.50, green: 0.78, blue: 0.32)
private let lateColor = Color(red: 0.95, green: 0.30, blue: 0.28)

private func delayColor(planned: Date, actual: Date) -> Color {
    actual.timeIntervalSince(planned) >= 6 * 60 ? lateColor : onTimeColor
}

private func hm(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

/// Обратный отсчёт до отправления, после отправления — время прибытия
private struct Countdown: View {
    let context: ActivityViewContext<TripActivityAttributes>

    var body: some View {
        let now = Date()
        if context.state.cancelled {
            Text("отменён").foregroundStyle(lateColor)
        } else if !context.isStale && context.state.departure > now {
            Text(timerInterval: now...context.state.departure, countsDown: true, showsHours: false)
        } else {
            Text("→ \(hm(context.state.arrival))")
        }
    }
}

private struct LineChip: View {
    let attributes: TripActivityAttributes

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol(for: attributes.product))
                .font(.caption2)
            Text(attributes.lineName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .foregroundStyle(.white)
        .background(color(hex: attributes.lineColor), in: RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - Live Activity

struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.72))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LineChip(attributes: context.attributes)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let p = context.state.platform {
                        Text("Пл. \(p)")
                            .font(.subheadline.weight(.semibold))
                            .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(context.attributes.fromName) → \(context.attributes.toName)")
                            .font(.subheadline)
                            .lineLimit(1)
                        HStack {
                            TimePair(planned: context.state.plannedDeparture,
                                     actual: context.state.departure,
                                     realtime: context.state.realtime)
                            Text("–")
                            TimePair(planned: context.state.plannedArrival,
                                     actual: context.state.arrival,
                                     realtime: context.state.realtime)
                            Spacer()
                            Countdown(context: context)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    Image(systemName: symbol(for: context.attributes.product))
                    Text(context.attributes.lineName)
                        .lineLimit(1)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(color(hex: context.attributes.lineColor))
            } compactTrailing: {
                Countdown(context: context)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: symbol(for: context.attributes.product))
                    .foregroundStyle(color(hex: context.attributes.lineColor))
            }
            .keylineTint(color(hex: context.attributes.lineColor))
        }
    }
}

private struct TimePair: View {
    let planned: Date
    let actual: Date
    let realtime: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(hm(planned)).font(.subheadline.weight(.semibold))
            if realtime {
                Text(hm(actual))
                    .font(.subheadline)
                    .foregroundStyle(delayColor(planned: planned, actual: actual))
            }
        }
        .monospacedDigit()
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<TripActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                LineChip(attributes: context.attributes)
                if !context.attributes.direction.isEmpty {
                    Text("→ \(context.attributes.direction)")
                        .font(.subheadline)
                        .lineLimit(1)
                }
                Spacer()
                if let p = context.state.platform {
                    Text("Пл. \(p)").font(.subheadline.weight(.semibold))
                }
            }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.fromName).font(.caption).opacity(0.75).lineLimit(1)
                    TimePair(planned: context.state.plannedDeparture,
                             actual: context.state.departure,
                             realtime: context.state.realtime)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(context.attributes.toName).font(.caption).opacity(0.75).lineLimit(1)
                    TimePair(planned: context.state.plannedArrival,
                             actual: context.state.arrival,
                             realtime: context.state.realtime)
                }
            }
            HStack {
                Text(context.isStale ? "В пути, прибытие" : "До отправления")
                    .font(.caption)
                    .opacity(0.75)
                Countdown(context: context)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                Spacer()
                Text(context.attributes.changes == 0 ? "без пересадок" : "пересадок: \(context.attributes.changes)")
                    .font(.caption)
                    .opacity(0.75)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}
