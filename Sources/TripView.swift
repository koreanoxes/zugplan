import SwiftUI

/// Весь рейс поезда / автобуса: все остановки со временем и путём.
/// Пройденная часть линии закрашена насыщенно, оставшаяся — бледно.
struct TripView: View {
    let tripId: String
    var line: Line?
    /// Станция, с которой пришли — подсвечивается
    var highlight: Stop?

    @State private var leg: Leg?
    @State private var errorText: String?
    @State private var lastUpdate: Date?

    private var color: Color { lineColor(leg?.line ?? line) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    header
                    Divider()
                    if let errorText {
                        ErrorRow(text: errorText).padding()
                    }
                    if let leg {
                        TimelineView(.periodic(from: .now, by: 10)) { ctx in
                            stops(leg, now: ctx.date)
                                .animation(.easeInOut(duration: 0.8), value: ctx.date)
                        }
                    }
                    if let lastUpdate {
                        Text("Обновлено в \(lastUpdate.hm)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 12)
                    }
                }
                .padding(.bottom, 24)
            }
            .onChange(of: lastUpdate) { old, _ in
                // при первом открытии — прокрутить к своей станции
                if old == nil, let key = highlightIndex.map({ "stop-\($0)" }) {
                    withAnimation { proxy.scrollTo(key, anchor: .center) }
                }
            }
        }
        .overlay {
            if leg == nil && errorText == nil { ProgressView() }
        }
        .navigationTitle(leg?.line?.name ?? line?.name ?? "Рейс")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            LineBadge(line: leg?.line ?? line, full: true, large: true)
            if let d = leg?.direction ?? leg?.destination?.displayName {
                Text("→ \(d)").font(.headline)
            }
            HStack(spacing: 6) {
                if let bikes = leg?.bikesAllowed { FeatureChip(icon: "bicycle", crossed: !bikes) }
                if let wheel = leg?.wheelchairAccessible { FeatureChip(icon: "figure.roll", crossed: !wheel) }
                if leg?.realtime == true { FeatureChip(icon: "dot.radiowaves.left.and.right") }
            }
            if let op = leg?.operatorName {
                Label(op, systemImage: "building.2")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private var highlightIndex: Int? {
        guard let highlight, let list = leg?.stopovers else { return nil }
        return list.firstIndex { s in
            if let id = s.stop?.id, let hid = highlight.id, id.hasPrefix(hid) || hid.hasPrefix(id) { return true }
            return s.stop?.name == highlight.name
        }
    }

    private func passed(_ s: Stopover, now: Date) -> Bool {
        guard let t = s.departure ?? s.plannedDeparture ?? s.arrival ?? s.plannedArrival else { return false }
        return t <= now
    }

    private func stops(_ leg: Leg, now: Date) -> some View {
        let list = leg.stopovers ?? []
        return VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.offset) { i, s in
                let isFirst = i == 0, isLast = i == list.count - 1
                let isMine = i == highlightIndex
                // линия «до следующей остановки» насыщенная, если поезд уже отправился отсюда
                let done = passed(s, now: now)
                TimelineRow(marker: isFirst ? .start : (isLast ? .end : .stop),
                            color: done ? color : color.opacity(0.3)) {
                    TimeStack(planned: s.plannedDeparture ?? s.plannedArrival,
                              actual: s.departure ?? s.arrival,
                              realtime: leg.realtime, cancelled: s.cancelled == true,
                              large: isFirst || isLast || isMine)
                } content: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let stop = s.stop, stop.id != nil {
                            NavigationLink {
                                StationView(stop: stop)
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text(stop.displayName)
                                        .font(isFirst || isLast || isMine ? .headline : .body)
                                        .foregroundStyle(done && !isMine ? Color.secondary : Color.primary)
                                        .multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .buttonStyle(.press)
                        } else {
                            Text(s.stop?.displayName ?? "")
                        }
                        Spacer(minLength: 6)
                        if let p = s.departurePlatform ?? s.arrivalPlatform {
                            Text("Пл. \(p)")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(isMine ? Color.white : Color.secondary)
                                .padding(.horizontal, isMine ? 6 : 0)
                                .padding(.vertical, isMine ? 2 : 0)
                                .background(isMine ? Theme.platform : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
                .background(isMine ? Theme.accent.opacity(0.10) : Color.clear)
                .id("stop-\(i)")
            }
        }
        .padding(.top, 12)
    }

    private func load() async {
        do {
            let l = try await APIClient.shared.trip(id: tripId)
            if Task.isCancelled { return }
            withAnimation(.snappy) { leg = l }
            errorText = nil
            lastUpdate = Date()
        } catch {
            if !Task.isCancelled { errorText = error.localizedDescription }
        }
    }
}
