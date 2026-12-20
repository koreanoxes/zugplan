import SwiftUI

struct JourneyDetailView: View {
    let journey: Journey

    private var shareText: String {
        var lines = ["\(journey.legs.first?.origin?.displayName ?? "") → \(journey.legs.last?.destination?.displayName ?? "")"]
        for leg in journey.rideLegs {
            let dep = leg.plannedDeparture?.hm ?? ""
            let arr = leg.plannedArrival?.hm ?? ""
            lines.append("\(leg.line?.name ?? "") \(dep) \(leg.origin?.displayName ?? "") → \(arr) \(leg.destination?.displayName ?? "")")
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                summaryCard

                ForEach(Array(journey.legs.enumerated()), id: \.offset) { index, leg in
                    if leg.isWalking {
                        WalkRow(leg: leg)
                    } else {
                        if let gap = transferGap(before: index) {
                            TransferRow(minutes: gap)
                        }
                        LegCard(leg: leg)
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.page)
        .navigationTitle(durationText(journey.duration))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }

    private var summaryCard: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                BigTime(planned: journey.rideLegs.first?.plannedDeparture ?? journey.plannedDeparture,
                        actual: journey.rideLegs.first?.departure ?? journey.departure,
                        delay: journey.rideLegs.first?.departureDelay,
                        cancelled: journey.isCancelled)
                VStack(spacing: 4) {
                    RouteLine()
                    Text(durationText(journey.duration))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
                BigTime(planned: journey.rideLegs.last?.plannedArrival ?? journey.plannedArrival,
                        actual: journey.rideLegs.last?.arrival ?? journey.arrival,
                        delay: journey.rideLegs.last?.arrivalDelay,
                        cancelled: journey.isCancelled,
                        alignment: .trailing)
            }
            HStack {
                InfoChip(icon: "arrow.left.arrow.right",
                         text: journey.changes == 0 ? "без пересадок" : "пересадок: \(journey.changes)")
                Spacer()
                StatusPill(status: .forJourney(journey))
            }
        }
        .card()
    }

    /// Минуты пересадки между двумя поездками подряд (без пешего отрезка между ними)
    private func transferGap(before index: Int) -> Int? {
        guard index > 0 else { return nil }
        let prev = journey.legs[index - 1]
        let cur = journey.legs[index]
        guard !prev.isWalking,
              let arr = prev.arrival ?? prev.plannedArrival,
              let dep = cur.departure ?? cur.plannedDeparture else { return nil }
        return max(Int(dep.timeIntervalSince(arr) / 60), 0)
    }
}

// MARK: - Отрезок поездки

private struct LegCard: View {
    let leg: Leg
    @State private var expanded = false

    private var lineColor: Color { Color(hex: leg.line?.color) ?? productColor(leg.line?.product) }

    private var intermediate: [Stopover] {
        let all = leg.stopovers ?? []
        guard all.count > 2 else { return [] }
        return Array(all.dropFirst().dropLast())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                LineBadge(line: leg.line).fixedSize()
                if let d = leg.direction {
                    Text("→ \(d)")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                StatusPill(status: .forLeg(leg))
            }
            .padding(.bottom, 12)

            TimelineRow(position: .first, color: lineColor, major: true) {
                TimeLabel(planned: leg.plannedDeparture, actual: leg.departure,
                          delay: leg.departureDelay, cancelled: leg.isCancelled)
            } content: {
                stationLine(leg.origin?.displayName, platform: PlatformText(actual: leg.departurePlatform,
                                                                           planned: leg.plannedDeparturePlatform))
            }

            if !intermediate.isEmpty {
                if expanded {
                    ForEach(Array(intermediate.enumerated()), id: \.offset) { _, s in
                        TimelineRow(position: .middle, color: lineColor) {
                            TimeLabel(planned: s.plannedDeparture ?? s.plannedArrival,
                                      actual: s.departure ?? s.arrival,
                                      delay: s.departureDelay ?? s.arrivalDelay,
                                      cancelled: s.cancelled == true)
                        } content: {
                            Text(s.stop?.displayName ?? "")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                TimelineRow(position: .middle, color: lineColor, dot: false) {
                    Color.clear.frame(height: 1)
                } content: {
                    Button {
                        withAnimation(.snappy) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(expanded ? "Скрыть остановки" : "Остановок в пути: \(intermediate.count)")
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            TimelineRow(position: .last, color: lineColor, major: true) {
                TimeLabel(planned: leg.plannedArrival, actual: leg.arrival,
                          delay: leg.arrivalDelay, cancelled: leg.isCancelled)
            } content: {
                stationLine(leg.destination?.displayName, platform: PlatformText(actual: leg.arrivalPlatform,
                                                                                planned: leg.plannedArrivalPlatform))
            }

            ForEach(Array((leg.remarks ?? []).filter(\.isImportant).enumerated()), id: \.offset) { _, r in
                Label(r.displayText, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.top, 6)
            }
        }
        .card()
    }

    private func stationLine(_ name: String?, platform: PlatformText) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name ?? "").font(.body.weight(.semibold))
            Spacer(minLength: 4)
            platform
        }
    }
}

enum TimelinePosition { case first, middle, last }

/// Строка с вертикальной линией маршрута слева
struct TimelineRow<Time: View, Content: View>: View {
    let position: TimelinePosition
    let color: Color
    var dot: Bool = true
    var major: Bool = false
    @ViewBuilder let time: Time
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            time
                .frame(width: 54, alignment: .leading)
                .padding(.top, 2)
            VStack(spacing: 0) {
                Rectangle()
                    .fill(position == .first ? Color.clear : color)
                    .frame(width: 4, height: 6)
                if dot {
                    Circle()
                        .strokeBorder(color, lineWidth: 3)
                        .background(Circle().fill(Theme.card))
                        .frame(width: major ? 14 : 10, height: major ? 14 : 10)
                }
                Rectangle()
                    .fill(position == .last ? Color.clear : color)
                    .frame(width: 4)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 16)
            content
                .padding(.top, 2)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct WalkRow: View {
    let leg: Leg

    private var text: String {
        if leg.origin?.key == leg.destination?.key { return "Пересадка" }
        var t = "Пешком"
        if let dep = leg.departure ?? leg.plannedDeparture, let arr = leg.arrival ?? leg.plannedArrival {
            t += " \(max(Int(arr.timeIntervalSince(dep) / 60), 1)) мин"
        }
        if let d = leg.distance, d > 0 { t += " · \(d) м" }
        if let name = leg.destination?.displayName, !name.isEmpty { t += " до \(name)" }
        return t
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "figure.walk")
                .frame(width: 28, height: 28)
                .background(Theme.field, in: Circle())
            Text(text).lineLimit(2)
            Spacer()
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
    }
}

private struct TransferRow: View {
    let minutes: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.left.arrow.right")
                .frame(width: 28, height: 28)
                .background(Theme.field, in: Circle())
            Text("Пересадка · \(minutes) мин")
            if minutes < 5 {
                Text("мало времени")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }
            Spacer()
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
    }
}
