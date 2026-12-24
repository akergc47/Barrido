import SwiftUI
import UIKit

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// Color que cambia solo entre modo claro y oscuro.
    init(light: UInt, dark: UInt) {
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }

    static let screen = Color(light: 0xF2F2F7, dark: 0x0C0C10)
    static let card = Color(light: 0xFFFFFF, dark: 0x1C1C23)
    static let drop = Color(hex: 0xC81E33)
    static let keep = Color(hex: 0x15803D)
}

enum Accent: Int, CaseIterable, Identifiable {
    case purple, blue, green, orange, pink
    var id: Int { rawValue }
    var color: Color { Color(hex: [0x6D48F0, 0x1D4ED8, 0x15803D, 0xC2410C, 0xC0266F][rawValue]) }
    var deep: Color { Color(hex: [0x4E2FD0, 0x1E3A8A, 0x115E37, 0x9A2C12, 0x8E1F8A][rawValue]) }
    var name: String { ["Morado", "Azul", "Verde", "Naranja", "Rosa"][rawValue] }
    var gradient: LinearGradient {
        LinearGradient(colors: [color, deep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "Sistema"
        case .light: return "Claro"
        case .dark: return "Oscuro"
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

struct PillButtonStyle: ButtonStyle {
    var fill: Color
    var text: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.heavy))
            .foregroundStyle(text)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

enum Fmt {
    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "Sin fecha" }
        return date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "es_MX")))
    }
}
