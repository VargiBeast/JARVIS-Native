import SwiftUI

/// Centralized design system for J.A.R.V.I.S. Native.
enum JARVISTheme {

    // MARK: - Colors

    enum Colors {
        // Deep space backgrounds
        static let backgroundPrimary = Color(red: 0.01, green: 0.02, blue: 0.05)
        static let backgroundSecondary = Color(red: 0.03, green: 0.05, blue: 0.10)
        static let backgroundElevated = Color(red: 0.05, green: 0.08, blue: 0.14)
        static let backgroundPanel = Color(red: 0.04, green: 0.07, blue: 0.13).opacity(0.85)

        // Accents — electric cyan / blue
        static let cyan = Color(red: 0.0, green: 0.88, blue: 1.0)
        static let cyanDim = Color(red: 0.0, green: 0.65, blue: 0.85)
        static let blue = Color(red: 0.15, green: 0.50, blue: 1.0)
        static let blueSoft = Color(red: 0.35, green: 0.65, blue: 1.0).opacity(0.75)
        static let purpleSubtle = Color(red: 0.40, green: 0.25, blue: 0.70).opacity(0.40)

        // Text
        static let textPrimary = Color.white.opacity(0.95)
        static let textSecondary = Color.white.opacity(0.60)
        static let textTertiary = Color.white.opacity(0.38)
        static let textAccent = cyan

        // Borders & glass
        static let borderSubtle = Color.white.opacity(0.08)
        static let borderMedium = Color.white.opacity(0.14)
        static let borderAccent = cyan.opacity(0.40)
        static let glassFill = Color.white.opacity(0.04)
        static let glassStroke = Color.white.opacity(0.12)

        // Status
        static let statusOnline = Color(red: 0.2, green: 0.95, blue: 0.5)
        static let statusIdle = cyan.opacity(0.7)
        static let statusActive = cyan
        static let statusError = Color(red: 1.0, green: 0.32, blue: 0.32)
        static let statusWarning = Color(red: 1.0, green: 0.72, blue: 0.18)
        static let statusNeutral = Color.white.opacity(0.35)
    }

    // MARK: - Typography

    enum Typography {
        static let largeTitle = Font.system(size: 26, weight: .semibold, design: .rounded)
        static let title = Font.system(size: 18, weight: .semibold, design: .rounded)
        static let headline = Font.system(size: 14, weight: .semibold, design: .default)
        static let body = Font.system(size: 13, weight: .regular, design: .default)
        static let callout = Font.system(size: 12.5, weight: .medium, design: .default)
        static let caption = Font.system(size: 11, weight: .medium, design: .default)
        static let micro = Font.system(size: 10, weight: .medium, design: .default)
        static let mono = Font.system(size: 11, weight: .regular, design: .monospaced)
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
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 22
        static let pill: CGFloat = 999
    }

    // MARK: - Animation

    enum Animation {
        static let quick = SwiftUI.Animation.easeInOut(duration: 0.16)
        static let standard = SwiftUI.Animation.easeInOut(duration: 0.26)
        static let slow = SwiftUI.Animation.easeInOut(duration: 0.42)
        static let orbPulse = SwiftUI.Animation.easeInOut(duration: 2.8).repeatForever(autoreverses: true)
        static let orbRotate = SwiftUI.Animation.linear(duration: 48).repeatForever(autoreverses: false)
        static let ringRotate = SwiftUI.Animation.linear(duration: 18).repeatForever(autoreverses: false)
    }
}
