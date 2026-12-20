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

                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    VStack(spacing: 0) {
                        ForEach(Array(journey.legs.enumerated()), id: \.offset) { index, leg in
                            if leg.isWalking {
                                WalkBand(leg: leg)
                            } else {
                                if let gap = transferGap(before: index) {
                                    GapBand(title: "Пересадка · \(gap) мин",
                                            subtitle: gap < 5 ? "Мало времени на пересадку" : (leg.origin?.displayName ?? ""),
                                            icon: "arrow.triangle.swap", warning: gap < 5)
                                }
                                LegBlock(leg: leg, now: ctx.date)
                            }
                            Divider()
                        }
                    }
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
    var now: Date = Date()
    @State private var expanded = false

    private var baseColor: Color { lineColor(leg.line) }

    /// Пройденная часть линии — насыщенная, впереди — бледная
    private func tint(after time: Date?) -> Color {
        guard let time else { return baseColor.opacity(0.4) }
        return time <= now ? baseColor : baseColor.opacity(0.4)
    }

    private var depTime: Date? { leg.departure ?? leg.plannedDeparture }
    private var arrTime: Date? { leg.arrival ?? leg.plannedArrival }
    /// Цвет основного отрезка: насыщенный, как только поезд отправился
    private var color: Color { tint(after: depTime) }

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
                    if let tripId = leg.tripId {
                        NavigationLink {
                            TripView(tripId: tripId, line: leg.line, highlight: leg.origin)
                        } label: {
                            HStack(spacing: 6) {
                                LineBadge(line: leg.line, full: true, large: true)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        LineBadge(line: leg.line, full: true, large: true)
                    }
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
                    TimelineRow(marker: .stop, color: tint(after: s.departure ?? s.plannedDeparture ?? s.arrival)) {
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
            TimelineRow(marker: .end, color: tint(after: arrTime)) {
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
    @Environment(\.openURL) private var openURL

    private var minutes: Int {
        guard let d = leg.departure ?? leg.plannedDeparture,
              let a = leg.arrival ?? leg.plannedArrival else { return 0 }
        return max(Int(a.timeIntervalSince(d) / 60), 1)
    }

    /// Пешком в Apple Картах от точки до точки
    private var mapsURL: URL? {
        guard let o = leg.origin, let d = leg.destination,
              let olat = o.latitude, let olon = o.longitude,
              let dlat = d.latitude, let dlon = d.longitude else { return nil }
        return URL(string: "https://maps.apple.com/?saddr=\(olat),\(olon)&daddr=\(dlat),\(dlon)&dirflg=w")
    }

    var body: some View {
        if leg.origin?.key == leg.destination?.key || (leg.distance ?? 0) < 30 {
            GapBand(title: "Пересадка · \(minutes) мин",
                    subtitle: leg.destination?.displayName ?? "",
                    icon: "arrow.triangle.swap")
        } else {
            GapBand(title: "Пешком · \(minutes) мин",
                    subtitle: [leg.distance.map { "\($0) м" }, leg.destination.map { "до \($0.displayName)" }]
                        .compactMap { $0 }.joined(separator: " · "),
                    icon: "figure.walk",
                    action: mapsURL.map { url in { openURL(url) } })
        }
    }
}

/// Карточка между поездками: значок в кружке, заголовок, подпись, при желании — кнопка карты
private struct GapBand: View {
    let title: String
    let subtitle: String
    var icon: String
    var warning: Bool = false
    var action: (() -> Void)? = nil

    private var tint: Color { warning ? .orange : Theme.accent }

    var body: some View {
        TimelineRow(marker: .line, color: Theme.rail.opacity(0.6), dotted: true) {
            Color.clear.frame(height: 1)
        } content: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(warning ? Color.orange : Color.primary)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if let action {
                    Button(action: action) {
                        Image(systemName: "map")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 34, height: 34)
                            .background(Color(.tertiarySystemFill), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .padding(.vertical, 10)
            .padding(.trailing, 2)
        }
    }
}

/// Пунктир между точками «откуда» и «куда» в шапке
struct DottedConnector: View {
    var body: some View {
        VLine()
            .stroke(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 4]))
    }
}

// MARK: - Полоска маршрута с прогрессом

/// Отрезки окрашены цветом транспорта; пройденная часть — насыщенная,
/// оставшаяся — бледная, и полоска «заполняется» по мере поездки.
struct RouteBar: View {
    let journey: Journey

    private struct Segment {
        let color: Color
        let start: Date?
        let end: Date?
        let seconds: Double
        let walking: Bool
    }

    private var segments: [Segment] {
        journey.legs.map { leg in
            let start = leg.departure ?? leg.plannedDeparture
            let end = leg.arrival ?? leg.plannedArrival
            let seconds = (start != nil && end != nil) ? max(end!.timeIntervalSince(start!), 60) : 60
            return Segment(color: leg.isWalking ? Color.secondary : lineColor(leg.line),
                           start: start, end: end, seconds: seconds, walking: leg.isWalking)
        }
    }

    private func progress(_ s: Segment, now: Date) -> Double {
        guard let a = s.start, let b = s.end, b > a else { return 0 }
        return min(max(now.timeIntervalSince(a) / b.timeIntervalSince(a), 0), 1)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            GeometryReader { geo in
                let segs = segments
                let total = segs.reduce(0) { $0 + $1.seconds }
                let spacing: CGFloat = 2
                let available = max(geo.size.width - spacing * CGFloat(max(segs.count - 1, 0)), 1)
                HStack(spacing: spacing) {
                    ForEach(Array(segs.enumerated()), id: \.offset) { _, seg in
                        let w = max(available * CGFloat(seg.seconds / max(total, 1)), 4)
                        let h: CGFloat = seg.walking ? 3 : 6
                        ZStack(alignment: .leading) {
                            Capsule().fill(seg.color.opacity(seg.walking ? 0.25 : 0.35))
                            Capsule().fill(seg.color.opacity(seg.walking ? 0.6 : 1))
                                .frame(width: w * CGFloat(progress(seg, now: ctx.date)))
                        }
                        .frame(width: w, height: h)
                    }
                }
                .frame(maxHeight: .infinity)
            }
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
