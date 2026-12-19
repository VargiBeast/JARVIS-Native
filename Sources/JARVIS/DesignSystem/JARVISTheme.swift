import SwiftUI

/// Centralized design system for J.A.R.V.I.S. Native.
enum JARVISTheme {

    // MARK: - Colors

    enum Colors {
        // Deep space midnight navy / obsidian backgrounds
        static let backgroundPrimary = Color(red: 0.008, green: 0.022, blue: 0.055)
        static let backgroundSecondary = Color(red: 0.020, green: 0.048, blue: 0.115)
        static let backgroundElevated = Color(red: 0.040, green: 0.082, blue: 0.175)
        static let backgroundPanel = Color(red: 0.028, green: 0.068, blue: 0.150).opacity(0.62)
        static let backgroundPanelDeep = Color(red: 0.015, green: 0.040, blue: 0.095).opacity(0.72)

        // Accents — vivid electric cyan / sapphire blue
        static let cyan = Color(red: 0.12, green: 0.85, blue: 1.0)
        static let cyanBright = Color(red: 0.45, green: 0.94, blue: 1.0)
        static let cyanDim = Color(red: 0.04, green: 0.58, blue: 0.88)
        static let blue = Color(red: 0.10, green: 0.48, blue: 1.0)
        static let blueElectric = Color(red: 0.16, green: 0.56, blue: 1.0)
        static let blueDeep = Color(red: 0.03, green: 0.22, blue: 0.58)
        static let blueSoft = Color(red: 0.35, green: 0.68, blue: 1.0).opacity(0.82)
        static let purpleSubtle = Color(red: 0.48, green: 0.32, blue: 0.95)

        // Text
        static let textPrimary = Color.white.opacity(0.96)
        static let textSecondary = Color(red: 0.72, green: 0.82, blue: 0.96).opacity(0.78)
        static let textTertiary = Color(red: 0.56, green: 0.69, blue: 0.88).opacity(0.58)
        static let textAccent = cyanBright

        // Borders & Liquid Glass highlights
        static let borderSubtle = Color(red: 0.38, green: 0.68, blue: 1.0).opacity(0.18)
        static let borderMedium = Color(red: 0.38, green: 0.76, blue: 1.0).opacity(0.30)
        static let borderBright = Color(red: 0.52, green: 0.88, blue: 1.0).opacity(0.58)
        static let borderAccent = cyan.opacity(0.55)
        static let glassFill = Color(red: 0.10, green: 0.26, blue: 0.55).opacity(0.16)
        static let glassStroke = Color(red: 0.46, green: 0.80, blue: 1.0).opacity(0.28)
        static let windowStroke = Color(red: 0.24, green: 0.64, blue: 1.0).opacity(0.42)

        // Status
        static let statusOnline = Color(red: 0.18, green: 0.95, blue: 0.46)
        static let statusIdle = cyan.opacity(0.85)
        static let statusActive = cyanBright
        static let statusError = Color(red: 1.0, green: 0.34, blue: 0.36)
        static let statusWarning = Color(red: 1.0, green: 0.74, blue: 0.20)
        static let statusNeutral = Color.white.opacity(0.40)
    }

    // MARK: - Typography

    enum Typography {
        static let largeTitle = Font.system(size: 26, weight: .semibold, design: .rounded)
        static let title = Font.system(size: 18, weight: .semibold, design: .rounded)
        static let headline = Font.system(size: 13.5, weight: .semibold, design: .default)
        static let body = Font.system(size: 13, weight: .regular, design: .default)
        static let callout = Font.system(size: 12.5, weight: .medium, design: .default)
        static let caption = Font.system(size: 11.5, weight: .medium, design: .default)
        static let micro = Font.system(size: 10.5, weight: .semibold, design: .default)
        static let mono = Font.system(size: 12, weight: .medium, design: .monospaced)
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
        static let sm: CGFloat = 10
        static let md: CGFloat = 14
        static let lg: CGFloat = 18
        static let xl: CGFloat = 26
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
