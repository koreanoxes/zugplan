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
                HStack {
                    Text((journey.plannedDeparture ?? Date()).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                    Spacer()
                    Text("В пути: \(durationText(journey.duration))")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                ForEach(Array(journey.legs.enumerated()), id: \.offset) { index, leg in
                    if leg.isWalking {
                        WalkBand(leg: leg)
                    } else {
                        if let gap = transferGap(before: index) {
                            GapBand(text: "Пересадка", minutes: gap)
                        }
                        LegBlock(leg: leg)
                    }
                }
            }
            .padding(.bottom, 24)
        }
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
            TimelineRow(marker: .start) {
                TimeStack(planned: leg.plannedDeparture, actual: leg.departure,
                          realtime: leg.realtime, cancelled: leg.isCancelled, large: true)
            } content: {
                stationTitle(leg.origin, platform: PlatformBadge(actual: leg.departurePlatform,
                                                                planned: leg.plannedDeparturePlatform,
                                                                realtime: leg.realtime))
            }

            // Поезд / автобус
            TimelineRow(marker: .line) {
                Text(durationText(legDuration))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 30)
            } content: {
                VStack(alignment: .leading, spacing: 8) {
                    LineBadge(line: leg.line, full: true)
                    if let d = leg.direction {
                        Text("в сторону \(d)")
                            .font(.subheadline)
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
                                    .foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                }
                .padding(.top, 6)
            }

            // Промежуточные остановки
            if expanded {
                ForEach(Array(intermediate.enumerated()), id: \.offset) { _, s in
                    TimelineRow(marker: .stop) {
                        TimeStack(planned: s.plannedDeparture ?? s.plannedArrival,
                                  actual: s.departure ?? s.arrival,
                                  realtime: leg.realtime, cancelled: s.cancelled == true)
                            .font(.subheadline)
                    } content: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(s.stop?.displayName ?? "")
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 6)
                            if let p = s.departurePlatform ?? s.arrivalPlatform {
                                Text("Пл. \(p)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            // Прибытие
            TimelineRow(marker: .end) {
                TimeStack(planned: leg.plannedArrival, actual: leg.arrival,
                          realtime: leg.realtime, cancelled: leg.isCancelled, large: true)
            } content: {
                stationTitle(leg.destination, platform: PlatformBadge(actual: leg.arrivalPlatform,
                                                                     planned: leg.plannedArrivalPlatform,
                                                                     realtime: leg.realtime))
            }
        }
        .padding(.top, 14)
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
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(stop.displayName)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text(stop?.displayName ?? "").font(.headline)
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

    var body: some View {
        TimelineRow(marker: .line, dotted: true) {
            Text("\(minutes) мин")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 14)
        } content: {
            Label(text, systemImage: icon)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.vertical, 14)
        }
        .background(Theme.band)
    }
}

// MARK: - Строка шкалы

enum TimelineMarker { case start, line, stop, end }

struct TimelineRow<Left: View, Content: View>: View {
    let marker: TimelineMarker
    var dotted: Bool = false
    @ViewBuilder let left: Left
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            left
                .frame(width: 62, alignment: .leading)
            rail
                .frame(width: 18)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, marker == .end ? 16 : 12)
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
                    .strokeBorder(Theme.rail, lineWidth: 3)
                    .frame(width: 16, height: 16)
            case .stop:
                Circle()
                    .fill(Theme.rail)
                    .frame(width: 8, height: 8)
                    .padding(.vertical, 4)
            case .line:
                EmptyView()
            }
            segment(visible: marker != .end)
                .frame(maxHeight: .infinity)
        }
    }

    private func segment(visible: Bool) -> some View {
        VLine()
            .stroke(visible ? Theme.rail : Color.clear,
                    style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: dotted ? [0.1, 7] : []))
            .frame(width: 3)
    }
}
