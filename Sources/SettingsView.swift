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
                Text("Пусто — используется открытый сервер Transitous (\(APIClient.defaultBaseURL)). Можно указать свой сервер MOTIS, например http://192.168.1.10:8080.")
            }

            Section("Данные") {
                Button("Очистить недавние станции", role: .destructive) {
                    favorites.clearRecents()
                }
            }

            Section("О приложении") {
                Text("Неофициальный клиент для расписания поездов и транспорта в Германии. Данные — открытые расписания DELFI/DB с онлайн-задержками через проект Transitous (MOTIS). Не связан с Deutsche Bahn AG.")
                    .font(.callout)
                Link("Transitous", destination: URL(string: "https://transitous.org/")!)
                LabeledContent("Версия",
                               value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            }
        }
        .navigationTitle("Настройки")
    }
}
