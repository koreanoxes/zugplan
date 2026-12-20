import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @AppStorage(APIClient.baseURLKey) private var baseURL = ""
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @AppStorage("textSize") private var textSize = TextSize.compact.rawValue
    @AppStorage(PhotoSettings.enabledKey) private var photosEnabled = true
    @AppStorage(PhotoSettings.wifiOnlyKey) private var photosWifiOnly = false

    var body: some View {
        Form {
            Section {
                Picker("Оформление", selection: $appearance) {
                    ForEach(Appearance.allCases) { a in
                        Text(a.title).tag(a.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Тема")
            } footer: {
                Text("«Системная» следует настройке iPhone.")
            }

            Section("Размер текста") {
                Picker("Размер текста", selection: $textSize) {
                    ForEach(TextSize.allCases) { s in
                        Text(s.title).tag(s.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                Toggle("Показывать фото станций", isOn: $photosEnabled)
                Toggle("Только по Wi-Fi", isOn: $photosWifiOnly)
                    .disabled(!photosEnabled)
            } header: {
                Text("Фото станций")
            } footer: {
                Text("Фото из Википедии, ~100 КБ на станцию. Загружаются только при открытии табло станции.")
            }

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
                Button("Очистить недавние станции и маршруты", role: .destructive) {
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
