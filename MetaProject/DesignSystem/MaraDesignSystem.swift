import SwiftUI
import UIKit

// MARK: - Utilidades de color

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// Color que cambia solo entre modo claro y oscuro.
    nonisolated init(light: Color, dark: Color) {
        let l = UIColor(light), d = UIColor(dark)
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? d : l })
    }
}

// MARK: - Paleta de identidad de Mara

enum MaraPalette {
    static let midnight = Color(hex: 0x0D1117)
    static let graphite = Color(hex: 0x161B22)
    static let teal = Color(hex: 0x2DD4BF)
    static let mint = Color(hex: 0x99F6E4)
    static let white = Color(hex: 0xF8FAFC)
    static let slate = Color(hex: 0x94A3B8)
}

// MARK: - Colores semánticos (adaptan claro y oscuro)

enum MaraColor {
    /// Fondo general de pantalla.
    static let background = Color(light: MaraPalette.white, dark: MaraPalette.midnight)
    /// Tarjetas y superficies elevadas.
    static let surface = Color(light: .white, dark: MaraPalette.graphite)
    /// Superficies de segundo nivel (huecos, campos).
    static let surfaceSecondary = Color(light: Color(hex: 0xEEF2F6), dark: Color(hex: 0x1F2630))
    static let textPrimary = Color(light: MaraPalette.midnight, dark: MaraPalette.white)
    /// Slate de la marca en oscuro; una variante más profunda en claro para mantener el contraste.
    static let textSecondary = Color(light: Color(hex: 0x64748B), dark: MaraPalette.slate)
    /// Mara Teal: relleno, iconos y selección.
    static let accent = MaraPalette.teal
    /// Acento para texto: más oscuro sobre fondo claro (contraste), Soft Mint sobre oscuro.
    static let accentText = Color(light: Color(hex: 0x0F766E), dark: MaraPalette.mint)
    static let accentSoft = MaraPalette.teal.opacity(0.16)
    static let stroke = Color(light: MaraPalette.midnight.opacity(0.08), dark: MaraPalette.white.opacity(0.10))
    /// Texto sobre fondos de acento.
    static let onAccent = MaraPalette.midnight
    static let warning = Color.orange
    static let danger = Color.red
}

// MARK: - Espaciado y radios

enum MaraSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 28
}

enum MaraRadius {
    static let s: CGFloat = 10
    static let m: CGFloat = 12
    static let l: CGFloat = 14
    static let xl: CGFloat = 18
}

// MARK: - Tipografía (SF Pro del sistema, con Dynamic Type)

enum MaraFont {
    static let largeTitle = Font.title.weight(.bold)
    static let title = Font.title2.weight(.semibold)
    static let headline = Font.callout.weight(.semibold)
    static let body = Font.callout
    static let subheadline = Font.subheadline
    static let caption = Font.caption.weight(.medium)
    /// Cifras grandes de telemetría.
    static let metric = Font.title2.weight(.semibold).monospacedDigit()
}
