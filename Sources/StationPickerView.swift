import SwiftUI

struct StationPickerView: View {
    let title: String
    let onSelect: (Stop) -> Void

    @EnvironmentObject private var favorites: FavoritesStore
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [Stop] = []
    @State private var isLoading = false
    @State private var errorText: String?

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            List {
                if trimmed.count < 2 {
                    if !favorites.stops.isEmpty {
                        Section("Избранное") {
                            ForEach(favorites.stops, id: \.key) { row($0, icon: "star.fill") }
                        }
                    }
                    if !favorites.recents.isEmpty {
                        Section("Недавние") {
                            ForEach(favorites.recents, id: \.key) { row($0, icon: "clock") }
                        }
                    }
                } else {
                    if let errorText { ErrorRow(text: errorText) }
                    ForEach(results, id: \.key) { row($0, icon: "mappin.circle.fill") }
                    if !isLoading && results.isEmpty && errorText == nil {
                        Text("Ничего не найдено").foregroundStyle(.secondary)
                    }
                }
            }
            .overlay { if isLoading && results.isEmpty { ProgressView() } }
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Станция или остановка")
            .autocorrectionDisabled()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
            .task(id: query) { await search() }
        }
    }

    private func row(_ stop: Stop, icon: String) -> some View {
        Button {
            favorites.addRecent(stop)
            onSelect(stop)
            dismiss()
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(.tint)
                Text(stop.displayName).foregroundStyle(Color.primary)
                Spacer()
                ProductIcons(products: stop.products)
            }
        }
        .buttonStyle(.pressRow)
    }

    private func search() async {
        let q = trimmed
        guard q.count >= 2 else {
            results = []
            errorText = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(300)) // debounce
        if Task.isCancelled { return }
        isLoading = true
        do {
            let found = try await APIClient.shared.searchStations(q)
            if Task.isCancelled { return }
            withAnimation(.snappy) { results = found }
            errorText = nil
        } catch {
            if !Task.isCancelled { errorText = error.localizedDescription }
        }
        isLoading = false
    }
}
