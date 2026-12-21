import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @AppStorage(APIClient.baseURLKey) private var baseURL = ""
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @AppStorage("textSize") private var textSize = TextSize.compact.rawValue
    @AppStorage(PhotoSettings.enabledKey) private var photosEnabled = true
    @AppStorage(PhotoSettings.wifiOnlyKey) private var photosWifiOnly = false
    @AppStorage(PhotoSettings.streetKey) private var photosStreet = true
    @AppStorage(Theme.accentKey) private var accent = AccentChoice.blue.rawValue
    @AppStorage(PhotoCut.key) private var photoCut = PhotoCut.diagonal.rawValue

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

            Section("Цвет кнопок") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                    ForEach(AccentChoice.allCases) { c in
                        Button {
                            accent = c.rawValue
                        } label: {
                            Circle()
                                .fill(c.color)
                                .frame(width: 30, height: 30)
                                .overlay {
                                    if accent == c.rawValue {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel(c.title)
                    }
                }
                .padding(.vertical, 4)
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
                Toggle("Если фото нет — панорама улицы", isOn: $photosStreet)
                    .disabled(!photosEnabled)
                Toggle("Только по Wi-Fi", isOn: $photosWifiOnly)
                    .disabled(!photosEnabled)
                Picker("Край фото в поездках", selection: $photoCut) {
                    ForEach(PhotoCut.allCases) { c in Text(c.title).tag(c.rawValue) }
                }
                .disabled(!photosEnabled)
            } header: {
                Text("Фото станций")
            } footer: {
                Text("Фото из Википедии, ~100 КБ на станцию. Если его нет, показывается панорама улицы Apple. Загружаются один раз и хранятся в памяти.")
            }

            Section {
                NavigationLink {
                    PCSyncSettingsView()
                } label: {
                    Label("Поездки на компьютере", systemImage: "desktopcomputer")
                }
            } footer: {
                Text("Показывать отсчёт до транспорта в Dynamic Island на ПК.")
            }

            Section {
                TextField(APIClient.defaultBaseURL, text: $baseURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !baseURL.isEmpty {
                    Button("Сбросить на стандартный") { baseURL = "" }
                        .buttonStyle(.pressRow)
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
                .buttonStyle(.pressRow)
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
