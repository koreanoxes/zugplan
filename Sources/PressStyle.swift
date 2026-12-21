import SwiftUI

/// Общая анимация кнопок: при нажатии сжимается, при отпускании пружинит обратно.
struct PressStyle: ButtonStyle {
    enum Kind {
        /// цвета задаёт сама кнопка
        case plain
        /// текстовая кнопка цвета акцента
        case tinted
        /// строка списка: акцент и нажатие по всей ширине
        case row
    }
    var kind: Kind = .plain

    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, kind: kind)
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
    static var pressTinted: PressStyle { PressStyle(kind: .tinted) }
    static var pressRow: PressStyle { PressStyle(kind: .row) }
}

private struct PressBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: PressStyle.Kind

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var down = false

    private var scale: CGFloat {
        guard down, !reduceMotion else { return 1 }
        // широкие строки сжимаем меньше, иначе они заметно «прыгают»
        return kind == .row ? 0.97 : 0.93
    }

    var body: some View {
        label
            .contentShape(Rectangle())
            .scaleEffect(scale)
            .opacity(down ? 0.7 : 1)
            .task(id: configuration.isPressed) {
                if configuration.isPressed {
                    withAnimation(.easeOut(duration: 0.1)) { down = true }
                } else if down {
                    // даже короткое касание должно успеть показать нажатие
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled else { return }
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { down = false }
                }
            }
    }

    @ViewBuilder
    private var label: some View {
        switch kind {
        case .plain:
            configuration.label
        case .tinted:
            tinted
        case .row:
            tinted.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var tinted: some View {
        configuration.label
            .foregroundStyle(configuration.role == .destructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tint))
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Значок-переключатель на панели (закладка, колокольчик): подпрыгивает и плавно меняется
struct ToggleSymbol: View {
    let on: Bool
    let name: String

    var body: some View {
        Image(systemName: on ? name + ".fill" : name)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: on)
            .animation(.snappy, value: on)
    }
}

/// Стрелка «дальше» для строк, которые открываются обычной кнопкой
struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(.tertiaryLabel))
    }
}
