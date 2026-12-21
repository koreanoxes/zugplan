import SwiftUI

/// Мягкое появление блока при открытии экрана: снизу вверх, один за другим
private struct AppearIn: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 18)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)
                    .delay(Double(min(index, 6)) * 0.06)) { shown = true }
            }
    }
}

extension View {
    func appearIn(_ index: Int) -> some View { modifier(AppearIn(index: index)) }

    /// Цифры и короткие подписи прокручиваются, а не перескакивают
    func rolling<V: Equatable>(_ value: V) -> some View {
        contentTransition(.numericText()).animation(.snappy, value: value)
    }
}
