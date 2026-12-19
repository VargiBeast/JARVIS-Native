import SwiftUI

/// Centralized design system for J.A.R.V.I.S. Native.
/// All colors, spacing, radii, and materials live here.
enum JARVISTheme {

    // MARK: - Colors

    enum Colors {
        // Backgrounds
        static let backgroundPrimary = Color(red: 0.02, green: 0.03, blue: 0.06)      // near-black
        static let backgroundSecondary = Color(red: 0.04, green: 0.06, blue: 0.12)    // midnight navy
        static let backgroundElevated = Color(red: 0.06, green: 0.09, blue: 0.16)

        // Accents
        static let cyan = Color(red: 0.0, green: 0.85, blue: 0.95)                     // electric cyan
        static let blue = Color(red: 0.2, green: 0.55, blue: 1.0)                      // bright blue
        static let blueSoft = Color(red: 0.4, green: 0.7, blue: 1.0).opacity(0.7)
        static let purpleSubtle = Color(red: 0.45, green: 0.3, blue: 0.75).opacity(0.35)

        // Text
        static let textPrimary = Color.white.opacity(0.92)
        static let textSecondary = Color.white.opacity(0.55)
        static let textTertiary = Color.white.opacity(0.35)

        // Borders & glass
        static let borderSubtle = Color.white.opacity(0.08)
        static let borderAccent = cyan.opacity(0.35)
        static let glassFill = Color.white.opacity(0.04)
        static let glassStroke = Color.white.opacity(0.10)

        // Status
        static let statusIdle = cyan.opacity(0.6)
        static let statusActive = cyan
        static let statusError = Color(red: 1.0, green: 0.35, blue: 0.35)
        static let statusWarning = Color(red: 1.0, green: 0.75, blue: 0.2)
    }

    // MARK: - Typography

    enum Typography {
        static let largeTitle = Font.system(size: 28, weight: .semibold, design: .rounded)
        static let title = Font.system(size: 20, weight: .semibold, design: .rounded)
        static let headline = Font.system(size: 15, weight: .semibold, design: .default)
        static let body = Font.system(size: 14, weight: .regular, design: .default)
        static let callout = Font.system(size: 13, weight: .medium, design: .default)
        static let caption = Font.system(size: 11, weight: .medium, design: .default)
        static let mono = Font.system(size: 12, weight: .regular, design: .monospaced)
    }

    // MARK: - Spacing

    enum Spacing {
        static let xxxs: CGFloat = 2
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
        static let xxl: CGFloat = 48
    }

    // MARK: - Radii

    enum Radius {
        static let sm: CGFloat = 6
        static let md: CGFloat = 10
        static let lg: CGFloat = 14
        static let xl: CGFloat = 20
        static let pill: CGFloat = 999
    }

    // MARK: - Animation

    enum Animation {
        static let quick = SwiftUI.Animation.easeInOut(duration: 0.18)
        static let standard = SwiftUI.Animation.easeInOut(duration: 0.28)
        static let slow = SwiftUI.Animation.easeInOut(duration: 0.45)
        static let orbPulse = SwiftUI.Animation.easeInOut(duration: 2.4).repeatForever(autoreverses: true)
    }
}
