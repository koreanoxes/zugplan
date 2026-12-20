import SwiftUI

enum Theme {
    static let accent = Color(red: 0.92, green: 0.18, blue: 0.22)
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
