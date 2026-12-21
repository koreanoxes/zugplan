import SwiftUI

struct JourneyDetailView: View {
    /// Меняется при обновлении: потянуть вниз
    @State private var journey: Journey
    @State private var updateNote: String?
    @State private var updateFailed = false

    init(journey: Journey) {
        _journey = State(initialValue: journey)
    }

    @EnvironmentObject private var trackingStore: TrackingStore
    @State private var tracking = false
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

                TimelineView(.periodic(from: .now, by: 10)) { ctx in
                    VStack(spacing: 0) {
                        ForEach(Array(journey.legs.enumerated()), id: \.offset) { index, leg in
                            Group {
                            if leg.isWalking {
                                WalkBand(leg: leg, transferMinutes: walkTransfer(at: index),
                                         missed: walkTransfer(at: index) != nil && missed(before: index + 1))
                            } else {
                                if let gap = transferGap(before: index) {
                                    GapBand(text: missed(before: index) ? "Пересадка · можно не успеть"
                                                : gap < 5 ? "Пересадка · мало времени" : "Пересадка",
                                            minutes: gap, warning: gap < 5)
                                }
                                LegBlock(leg: leg, now: ctx.date)
                            }
                            }
                            .appearIn(index)
                            Divider()
                        }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .refreshable {
            // отдельная задача: перерисовка экрана не должна отменить загрузку
            await Task { await reload() }.value
        }
        .background(Color(.systemBackground))
        .navigationTitle("Детали поездки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task {
                        if tracking {
                            await LiveActivityManager.end(journey: journey)
                        } else {
                            do {
                                try await LiveActivityManager.start(journey: journey)
                            } catch {
                                trackError = error.localizedDescription
                            }
                        }
                        trackingStore.refresh()
                        tracking = LiveActivityManager.isTracking(journey)
                    }
                } label: {
                    ToggleSymbol(on: tracking, name: "bell")
                }
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .onAppear { tracking = LiveActivityManager.isTracking(journey) }
        .onReceive(trackingStore.$items) { _ in tracking = LiveActivityManager.isTracking(journey) }
        .alert("Не удалось включить отслеживание",
               isPresented: Binding(get: { trackError != nil }, set: { if !$0 { trackError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(trackError ?? "")
        }
    }

    private func reload() async {
        let result = await JourneyRefresher.refresh(journey)
        if result.updated > 0 {
            withAnimation(.snappy) { journey = result.journey }
            if LiveActivityManager.isTracking(result.journey) {
                await LiveActivityManager.update(journey: result.journey)
                trackingStore.refresh()
                Task { await PCSync.shared.push() }
            }
        }
        withAnimation(.snappy) {
            updateFailed = result.failed > 0
            if result.failed == 0 {
                updateNote = "Обновлено в \(Date().hm)"
            } else if result.updated > 0 {
                updateNote = "Обновлено не всё: \(result.updated) из \(result.updated + result.failed)"
            } else {
                updateNote = "Не удалось обновить. Проверьте интернет."
            }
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

            if let updateNote {
                Label(updateNote, systemImage: updateFailed ? "exclamationmark.triangle" : "arrow.clockwise")
                    .font(.footnote)
                    .foregroundStyle(updateFailed ? Color.orange : Color.secondary)
            }
        }
        .padding(16)
    }

    /// После обновления может оказаться, что следующий транспорт уходит раньше, чем мы до него доберёмся
    private func missed(before index: Int) -> Bool {
        guard index > 0, index < journey.legs.count,
              let ready = journey.legs[index - 1].arrival ?? journey.legs[index - 1].plannedArrival,
              let dep = journey.legs[index].departure ?? journey.legs[index].plannedDeparture else { return false }
        return dep < ready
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

    /// Всё время на пересадку вокруг пешего отрезка: от прибытия до следующего отправления.
    /// nil — пешком в начале или в конце поездки, пересадки нет.
    private func walkTransfer(at index: Int) -> Int? {
        guard let prev = journey.legs[..<index].last(where: { !$0.isWalking }),
              let next = journey.legs[(index + 1)...].first(where: { !$0.isWalking }),
              let arr = prev.arrival ?? prev.plannedArrival,
              let dep = next.departure ?? next.plannedDeparture else { return nil }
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
            TimelineRow(marker: .start, color: color, lineHidden: true) {
                TimeStack(planned: leg.plannedDeparture, actual: leg.departure,
                          realtime: leg.realtime, cancelled: leg.isCancelled, large: true)
            } content: {
                stationTitle(leg.origin, platform: PlatformBadge(actual: leg.departurePlatform,
                                                                planned: leg.plannedDeparturePlatform,
                                                                realtime: leg.realtime))
            }

            // Поезд / автобус
            TimelineRow(marker: .line, color: color, lineHidden: true) {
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
                        .buttonStyle(.press)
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
                            withAnimation(.snappy(duration: 0.4)) { expanded.toggle() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "chevron.down")
                                    .rotationEffect(.degrees(expanded ? -180 : 0))
                                    .foregroundStyle(Theme.accent)
                                    .font(.subheadline.weight(.semibold))
                                Text(stopsText(intermediate.count))
                                    .foregroundStyle(Color.primary)
                            }
                        }
                        .buttonStyle(.press)
                    }
                }
                .padding(.vertical, 8)
            }

            // Промежуточные остановки: всегда на месте, но окно над ними раскрывается от нуля.
            // Так они открываются вслед за линией и не налезают на строку прибытия.
            VStack(spacing: 0) {
                ForEach(Array(intermediate.enumerated()), id: \.offset) { i, s in
                    TimelineRow(marker: .stop, color: tint(after: stopTime(s)), lineHidden: true) {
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
                    .anchorPreference(key: RowAnchors.self, value: .bounds) { [i: $0] }
                }
            }
            .frame(height: expanded ? nil : 0, alignment: .top)
            .clipped()
            .opacity(expanded ? 1 : 0)
            .accessibilityHidden(!expanded)

            // Прибытие
            TimelineRow(marker: .end, color: tint(after: arrTime), lineHidden: true) {
                TimeStack(planned: leg.plannedArrival, actual: leg.arrival,
                          realtime: leg.realtime, cancelled: leg.isCancelled, large: true)
            } content: {
                stationTitle(leg.destination, platform: PlatformBadge(actual: leg.arrivalPlatform,
                                                                     planned: leg.plannedArrivalPlatform,
                                                                     realtime: leg.realtime))
            }
            .anchorPreference(key: RowAnchors.self, value: .bounds) { [LegLine.endRow: $0] }
        }
        .backgroundPreferenceValue(RowAnchors.self) { anchors in
            GeometryReader { geo in
                if let end = anchors[LegLine.endRow] {
                    // верхний край кружка прибытия — на 6 ниже начала строки
                    let bottom = geo[end].minY + 6
                    LegLine(color: baseColor, bottom: bottom,
                            fill: fillEnd(bottom: bottom) { i in anchors[i].map { geo[$0].minY } }, now: now)
                }
            }
        }
        .animation(.easeInOut(duration: 0.8), value: now)
        .padding(.top, 16)
        .background(Theme.block)
    }

    private func stopTime(_ s: Stopover) -> Date? {
        s.departure ?? s.plannedDeparture ?? s.arrival ?? s.plannedArrival
    }

    /// Свёрнуто — доля пути по времени; развёрнуто — до ближайшей ещё не пройденной остановки
    private func fillEnd(bottom: CGFloat, rowTop: (Int) -> CGFloat?) -> CGFloat {
        guard let start = depTime, start <= now else { return LegLine.top }
        if expanded, !intermediate.isEmpty {
            guard let next = intermediate.firstIndex(where: { (stopTime($0) ?? .distantFuture) > now }),
                  let y = rowTop(next) else { return bottom }
            return y + 11 // верхний край точки остановки
        }
        guard let end = arrTime, end > start else { return bottom }
        let done = min(now.timeIntervalSince(start) / end.timeIntervalSince(start), 1)
        return LegLine.top + (bottom - LegLine.top) * CGFloat(done)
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
                .buttonStyle(.press)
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
    /// Слева показываем время на пересадку, а сколько идти — в тексте
    let transferMinutes: Int?
    var missed = false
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
        if leg.origin?.key == leg.destination?.key {
            GapBand(text: missed ? "Пересадка · можно не успеть" : "Пересадка",
                    minutes: transferMinutes ?? minutes, warning: missed)
        } else {
            let distance = leg.distance.map { "\($0) м пешком" } ?? "Пешком"
            // нажатие открывает пеший маршрут в Apple Картах
            Button {
                if let mapsURL { openURL(mapsURL) }
            } label: {
                GapBand(text: "\(distance) (≈\(minutes) мин)" + (missed ? " · можно не успеть" : ""),
                        minutes: transferMinutes ?? minutes, icon: "figure.walk", warning: missed)
            }
            .buttonStyle(.press)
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
                .rolling(minutes)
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
                                .animation(.easeInOut(duration: 0.8), value: ctx.date)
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
    /// Оставить только кружок: линию рисует LegLine
    var lineHidden: Bool = false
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

    @ViewBuilder
    private var rail: some View {
        if dotted {
            DottedRail(color: color)
        } else {
            solidRail
        }
    }

    private var solidRail: some View {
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
                    // под точкой проходит общая линия — чтобы не просвечивала
                    .background(Circle().fill(lineHidden ? Theme.block : Color.clear))
                    .frame(width: 9, height: 9)
                    .padding(.vertical, 5)
            case .line:
                EmptyView()
            }
            segment(visible: marker != .end)
                .frame(maxHeight: .infinity)
        }
    }

    /// Плоские концы: круглые залезали друг на друга и на кружки станций,
    /// и на полупрозрачной линии были видны «шарики»
    private func segment(visible: Bool) -> some View {
        VLine()
            .stroke(visible && !lineHidden ? color : Color.clear, style: StrokeStyle(lineWidth: 4, lineCap: .butt))
            .frame(width: 4)
    }
}

/// Где находятся строки остановок (0, 1, …) и прибытия (LegLine.endRow)
private struct RowAnchors: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Непрерывная линия от кружка отправления до кружка прибытия.
/// Одна и та же для свёрнутых и развёрнутых остановок, поэтому плавно растягивается.
private struct LegLine: View {
    static let endRow = -1
    /// Нижний край кружка отправления: 6 + 20
    static let top: CGFloat = 26

    let color: Color
    let bottom: CGFloat
    /// До какой высоты закрашено ярко
    let fill: CGFloat
    let now: Date

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(color.opacity(0.4))
            Rectangle().fill(color)
                .frame(height: max(min(fill, bottom) - Self.top, 0))
                .animation(.easeInOut(duration: 0.8), value: now)
        }
        .frame(width: 4, height: max(bottom - Self.top, 0))
        // геометрия TimelineRow: отступ 16 + время 66 + промежуток 12 + половина колонки 20
        .offset(x: 104 - 2, y: Self.top)
        .accessibilityHidden(true)
    }
}

/// Пунктир пешего отрезка: аккуратные колечки в начале и конце,
/// точки между ними плавно появляются и исчезают
private struct DottedRail: View {
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Circle()
                .strokeBorder(color, lineWidth: 2)
                .frame(width: 10, height: 10)
            VLine()
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 9]))
                .frame(width: 4)
                .padding(.vertical, 4)
                .mask(
                    LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0),
                                           .init(color: .black, location: 0.3),
                                           .init(color: .black, location: 0.7),
                                           .init(color: .black.opacity(0.25), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                )
            Circle()
                .strokeBorder(color, lineWidth: 2)
                .frame(width: 10, height: 10)
        }
        .padding(.vertical, 6)
    }
}
