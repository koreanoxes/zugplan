import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @AppStorage(APIClient.baseURLKey) private var baseURL = ""

    var body: some View {
        Form {
            Section {
                TextField(APIClient.defaultBaseURL, text: $baseURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !baseURL.isEmpty {
                    Button("Сбросить на стандартный") { baseURL = "" }
                }
            } header: {
                Text("API-сервер")
            } footer: {
                Text("Пусто — используется публичный \(APIClient.defaultBaseURL). Можно указать свой сервер db-rest, например http://192.168.1.10:3000.")
            }

            Section("Данные") {
                Button("Очистить недавние станции", role: .destructive) {
                    favorites.clearRecents()
                }
            }

            Section("О приложении") {
                Text("Неофициальный клиент для расписания поездов в Германии. Данные — Deutsche Bahn через открытый API db-rest. Не связан с Deutsche Bahn AG.")
                    .font(.callout)
                Link("Документация API", destination: URL(string: "https://v6.db.transport.rest/")!)
                LabeledContent("Версия",
                               value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            }
        }
        .navigationTitle("Настройки")
    }
}
