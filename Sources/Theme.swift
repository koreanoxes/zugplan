import SwiftUI

enum Theme {
    static let accentKey = "accentColor"
    /// Цвет кнопок и акцентов — выбирается в настройках
    static var accent: Color {
        (AccentChoice(rawValue: UserDefaults.standard.integer(forKey: accentKey)) ?? .blue).color
    }
    /// Фактическое время: вовремя / небольшая задержка
    static let onTime = Color(red: 0.50, green: 0.78, blue: 0.32)
    /// Фактическое время: задержка от 6 минут
    static let late = Color(red: 0.95, green: 0.30, blue: 0.28)
    static let platform = Color(red: 0.13, green: 0.25, blue: 0.62)
    /// Фон блока поездки на экране деталей
    static let block = Color(.secondarySystemBackground)
    /// Фон пешего отрезка
    static let band = Color(.tertiarySystemFill)
    static let rail = Color(.systemGray)
}

enum AccentChoice: Int, CaseIterable, Identifiable {
    case blue, teal, green, indigo, purple, orange, red, graphite
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .blue: return "Синий"
        case .teal: return "Бирюзовый"
        case .green: return "Зелёный"
        case .indigo: return "Индиго"
        case .purple: return "Фиолетовый"
        case .orange: return "Оранжевый"
        case .red: return "Красный"
        case .graphite: return "Графит"
        }
    }

    var color: Color {
        switch self {
        case .blue: return Color(red: 0.16, green: 0.47, blue: 0.96)
        case .teal: return Color(red: 0.05, green: 0.60, blue: 0.66)
        case .green: return Color(red: 0.15, green: 0.62, blue: 0.36)
        case .indigo: return Color(red: 0.36, green: 0.36, blue: 0.88)
        case .purple: return Color(red: 0.58, green: 0.32, blue: 0.86)
        case .orange: return Color(red: 0.95, green: 0.52, blue: 0.13)
        case .red: return Color(red: 0.92, green: 0.18, blue: 0.22)
        case .graphite: return Color(.systemGray)
        }
    }
}

/// Как фото станции растворяется к центру строки
enum PhotoCut: Int, CaseIterable, Identifiable {
    case diagonal, soft
    var id: Int { rawValue }
    var title: String { self == .diagonal ? "Под углом 45°" : "Плавно" }
    static let key = "photoCut"
}

enum Appearance: Int, CaseIterable, Identifiable {
    case system, light, dark
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .system: return "Системная"
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum TextSize: Int, CaseIterable, Identifiable {
    case compact, normal, system
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .compact: return "Компактный"
        case .normal: return "Обычный"
        case .system: return "Как в iOS"
        }
    }

    var range: ClosedRange<DynamicTypeSize> {
        switch self {
        case .compact: return DynamicTypeSize.small...DynamicTypeSize.small
        case .normal: return DynamicTypeSize.large...DynamicTypeSize.large
        case .system: return DynamicTypeSize.xSmall...DynamicTypeSize.accessibility5
        }
    }
}

/// Путь сменился — только если есть онлайн-данные (без них данные о путях бывают неточными)
func platformChanged(_ actual: String?, _ planned: String?, realtime: Bool) -> Bool {
    guard realtime, let actual, let planned else { return false }
    return actual != planned
}

/// Вертикальная линия для шкалы маршрута
struct VLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}
