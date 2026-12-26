import SwiftUI

struct Theme: Equatable {
    let index: Int
    let background: Color
    let text: Color
    let secondary: Color
    let shadowDark: Color
    let shadowLight: Color
    let edge: Color
    let card: Color
    let highlight: Color
    let sheet: Color

    var isDark: Bool { index > 0 }

    static let all = [
        Theme(index: 0, background: Color(hex: 0xf3eee3), text: Color(hex: 0x4a463d), secondary: Color(hex: 0x6b655a),
              shadowDark: Color(hex: 0xd8d1c2), shadowLight: Color(hex: 0xfffdf7), edge: .clear,
              card: Color(hex: 0xe9e3d6), highlight: Color(hex: 0xfbf8f0), sheet: Color(hex: 0xf6f2e9)),
        Theme(index: 1, background: Color(hex: 0x2b2b2e), text: Color(hex: 0xececee), secondary: Color(hex: 0xa5a5ab),
              shadowDark: Color(hex: 0x1c1c1f), shadowLight: Color(hex: 0x38383d), edge: .white.opacity(0.05),
              card: Color(hex: 0x222225), highlight: Color(hex: 0x37373c), sheet: Color(hex: 0x343438)),
        Theme(index: 2, background: .black, text: Color(hex: 0xd8d8dc), secondary: Color(hex: 0x8a8a90),
              shadowDark: .black, shadowLight: Color(hex: 0x141416), edge: .white.opacity(0.14),
              card: Color(hex: 0x0e0e10), highlight: Color(hex: 0x17171a), sheet: Color(hex: 0x101012))
    ]
}

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }
}

extension View {
    /// Raised “soft UI” surface.
    func soft<S: InsettableShape>(_ theme: Theme, _ shape: S) -> some View {
        background {
            shape.fill(theme.background)
                .shadow(color: theme.shadowDark, radius: 6, x: 5, y: 5)
                .shadow(color: theme.shadowLight, radius: 6, x: -5, y: -5)
                .overlay(shape.strokeBorder(theme.edge, lineWidth: 1))
        }
    }

    /// Pressed-in recess.
    func sunken<S: InsettableShape>(_ theme: Theme, _ shape: S) -> some View {
        background {
            shape.fill(theme.background
                .shadow(.inner(color: theme.shadowDark, radius: 5, x: 4, y: 4))
                .shadow(.inner(color: theme.shadowLight, radius: 5, x: -4, y: -4)))
                .overlay(shape.strokeBorder(theme.edge, lineWidth: 1))
        }
    }
}
