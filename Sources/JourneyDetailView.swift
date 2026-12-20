import SwiftUI

struct JourneyDetailView: View {
    let journey: Journey

    @State private var tracking = LiveActivityManager.hasActive
    @State private var trackError: String?

    private var shareText: String {
        var lines = ["\(journey.legs.first?.origin?.displayName ?? "") → \(journey.legs.last?.destination?.displayName ?? "")"]
        for leg in journey.rideLegs {
            lines.append("\(leg.line?.name ?? "") \(leg.plannedDeparture?.hm ?? "") \(leg.origin?.displayName ?? "") → \(leg.plannedArrival?.hm ?? "") \(leg.destination?.displayName ?? "")")
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                summary
                Divider()

                ForEach(Array(journey.legs.enumerated()), id: \.offset) { index, leg in
                    if leg.isWalking {
                        WalkBand(leg: leg)
                    } else {
                        if let gap = transferGap(before: index) {
                            GapBand(text: gap < 5 ? "Пересадка · мало времени" : "Пересадка",
                                    minutes: gap, warning: gap < 5)
                        }
                        LegBlock(leg: leg)
                    }
                    Divider()
                }
            }
            .padding(.bottom, 24)
        }
        .background(Color(.systemBackground))
        .navigationTitle("Детали поездки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task {
                        if tracking {
                            await LiveActivityManager.endAll()
                            tracking = false
                        } else {
                            do {
                                try await LiveActivityManager.start(journey: journey)
                                tracking = true
                            } catch {
                                trackError = error.localizedDescription
                            }
                        }
                    }
                } label: {
                    Image(systemName: tracking ? "bell.fill" : "bell")
                }
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .alert("Не удалось включить отслеживание",
               isPresented: Binding(get: { trackError != nil }, set: { if !$0 { trackError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(trackError ?? "")
        }
    }

    /// Шапка: дата, длительность, пересадки, полоска маршрута
    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text((journey.plannedDeparture ?? Date()).ruLongDate)
                Spacer()
                Text("В пути: \(durationText(journey.duration))")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Text(journey.legs.first?.origin?.displayName ?? "")
                Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Text(journey.legs.last?.destination?.displayName ?? "")
            }
            .font(.headline)
            .lineLimit(1)

            RouteBar(journey: journey)

            HStack(spacing: 14) {
                Label(journey.changes == 0 ? "без пересадок" : "пересадок: \(journey.changes)",
                      systemImage: "arrow.left.arrow.right")
                if journey.realtime {
                    Label("онлайн-данные", systemImage: "dot.radiowaves.left.and.right")
                        .foregroundStyle(Theme.onTime)
                } else {
                    Label("по расписанию", systemImage: "calendar")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(16)
    }

    /// Минуты между двумя поездками подряд (если между ними нет пешего отрезка)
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

// MARK: - Блок одной поездки

private struct LegBlock: View {
    let leg: Leg
    @State private var expanded = false

    private var color: Color { lineColor(leg.line) }

    private var intermediate: [Stopover] {
        let all = leg.stopovers ?? []
        guard all.count > 2 else { return [] }
        return Array(all.dropFirst().dropLast())
    }

    private var legDuration: TimeInterval? {
        guard let d = leg.departure ?? leg.plannedDeparture,
              let a = leg.arrival ?? leg.plannedArrival else { return nil }
        return a.timeIntervalSince(d)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Отправление
            TimelineRow(marker: .start, color: color) {
                TimeStack(planned: leg.plannedDeparture, actual: leg.departure,
                          realtime: leg.realtime, cancelled: leg.isCancelled, large: true)
            } content: {
                stationTitle(leg.origin, platform: PlatformBadge(actual: leg.departurePlatform,
                                                                planned: leg.plannedDeparturePlatform,
                                                                realtime: leg.realtime))
            }

            // Поезд / автобус
            TimelineRow(marker: .line, color: color) {
                Text(durationText(legDuration))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 40)
            } content: {
                VStack(alignment: .leading, spacing: 10) {
                    LineBadge(line: leg.line, full: true, large: true)
                    if let d = leg.direction {
                        Text("в сторону \(d)")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 6) {
                        if let bikes = leg.bikesAllowed {
                            FeatureChip(icon: "bicycle", crossed: !bikes)
                        }
                        if let wheel = leg.wheelchairAccessible {
                            FeatureChip(icon: "figure.roll", crossed: !wheel)
                        }
                        if leg.realtime {
                            FeatureChip(icon: "dot.radiowaves.left.and.right")
                        }
                    }

                    if let op = leg.operatorName {
                        Label(op, systemImage: "building.2")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(Array((leg.remarks ?? []).filter(\.isImportant).enumerated()), id: \.offset) { _, r in
                        Label(r.displayText, systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }

                    if !intermediate.isEmpty {
                        Button {
                            withAnimation(.snappy) { expanded.toggle() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                    .foregroundStyle(Theme.accent)
                                    .font(.subheadline.weight(.semibold))
                                Text(stopsText(intermediate.count))
                                    .foregroundStyle(Color.primary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)
            }

            // Промежуточные остановки
            if expanded {
                ForEach(Array(intermediate.enumerated()), id: \.offset) { _, s in
                    TimelineRow(marker: .stop, color: color) {
                        TimeStack(planned: s.plannedDeparture ?? s.plannedArrival,
                                  actual: s.departure ?? s.arrival,
                                  realtime: leg.realtime, cancelled: s.cancelled == true)
                    } content: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(s.stop?.displayName ?? "")
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 6)
                            if let p = s.departurePlatform ?? s.arrivalPlatform {
                                Text("Пл. \(p)").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            // Прибытие
            TimelineRow(marker: .end, color: color) {
                TimeStack(planned: leg.plannedArrival, actual: leg.arrival,
                          realtime: leg.realtime, cancelled: leg.isCancelled, large: true)
            } content: {
                stationTitle(leg.destination, platform: PlatformBadge(actual: leg.arrivalPlatform,
                                                                     planned: leg.plannedArrivalPlatform,
                                                                     realtime: leg.realtime))
            }
        }
        .padding(.top, 16)
        .background(Theme.block)
    }

    private func stopsText(_ n: Int) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod10 == 1 && mod100 != 11 { return "\(n) остановка" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "\(n) остановки" }
        return "\(n) остановок"
    }

    @ViewBuilder
    private func stationTitle(_ stop: Stop?, platform: PlatformBadge) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let stop, stop.id != nil {
                NavigationLink {
                    StationView(stop: stop)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(stop.displayName)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text(stop?.displayName ?? "").font(.title3.weight(.semibold))
            }
            Spacer(minLength: 6)
            platform
        }
    }
}

// MARK: - Пешком / пересадка

private struct WalkBand: View {
    let leg: Leg

    private var minutes: Int {
        guard let d = leg.departure ?? leg.plannedDeparture,
              let a = leg.arrival ?? leg.plannedArrival else { return 0 }
        return max(Int(a.timeIntervalSince(d) / 60), 1)
    }

    var body: some View {
        if leg.origin?.key == leg.destination?.key {
            GapBand(text: "Пересадка", minutes: minutes)
        } else {
            let distance = leg.distance.map { "\($0) м пешком" } ?? "Пешком"
            GapBand(text: "\(distance) (≈\(minutes) мин)", minutes: minutes, icon: "figure.walk")
        }
    }
}

private struct GapBand: View {
    let text: String
    let minutes: Int
    var icon: String = "arrow.left.arrow.right"
    var warning: Bool = false

    var body: some View {
        TimelineRow(marker: .line, color: Theme.rail, dotted: true) {
            Text("\(minutes) мин")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
        } content: {
            Label(text, systemImage: icon)
                .font(.body)
                .foregroundStyle(warning ? Color.orange : Color.secondary)
                .padding(.vertical, 18)
        }
        .background(Theme.band)
    }
}

// MARK: - Полоска пропорций маршрута

struct RouteBar: View {
    let journey: Journey

    private var segments: [(Color, Double, Bool)] {
        journey.legs.map { leg in
            let start = leg.departure ?? leg.plannedDeparture
            let end = leg.arrival ?? leg.plannedArrival
            let seconds = (start != nil && end != nil) ? max(end!.timeIntervalSince(start!), 60) : 60
            return (leg.isWalking ? Color.secondary.opacity(0.35) : lineColor(leg.line), seconds, leg.isWalking)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let total = segments.reduce(0) { $0 + $1.1 }
            let spacing: CGFloat = 2
            let available = max(geo.size.width - spacing * CGFloat(max(segments.count - 1, 0)), 1)
            HStack(spacing: spacing) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    Capsule()
                        .fill(seg.0)
                        .frame(width: max(available * CGFloat(seg.1 / max(total, 1)), 4),
                               height: seg.2 ? 3 : 6)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 8)
    }
}

// MARK: - Строка шкалы

enum TimelineMarker { case start, line, stop, end }

struct TimelineRow<Left: View, Content: View>: View {
    let marker: TimelineMarker
    var color: Color = Theme.rail
    var dotted: Bool = false
    @ViewBuilder let left: Left
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            left
                .frame(width: 66, alignment: .leading)
            rail
                .frame(width: 20)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, marker == .end ? 18 : 12)
        }
        .padding(.horizontal, 16)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var rail: some View {
        VStack(spacing: 0) {
            segment(visible: marker != .start)
                .frame(height: 6)
            switch marker {
            case .start, .end:
                Circle()
                    .strokeBorder(color, lineWidth: 4)
                    .background(Circle().fill(Theme.block))
                    .frame(width: 20, height: 20)
            case .stop:
                Circle()
                    .fill(color)
                    .frame(width: 9, height: 9)
                    .padding(.vertical, 5)
            case .line:
                EmptyView()
            }
            segment(visible: marker != .end)
                .frame(maxHeight: .infinity)
        }
    }

    private func segment(visible: Bool) -> some View {
        VLine()
            .stroke(visible ? color : Color.clear,
                    style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: dotted ? [0.1, 8] : []))
            .frame(width: 4)
    }
}
