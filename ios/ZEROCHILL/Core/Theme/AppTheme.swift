import SwiftUI
import Combine

/// The seven built-in ZEROCHILL accents. Cyan is the default.
enum AppAccent: String, CaseIterable, Identifiable {
    case cyan
    case purple
    case blue
    case green
    case red
    case pink
    case white

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cyan: return "Cyan"
        case .purple: return "Purple"
        case .blue: return "Blue"
        case .green: return "Green"
        case .red: return "Red"
        case .pink: return "Pink"
        case .white: return "White"
        }
    }

    var hex: UInt32 {
        switch self {
        case .cyan: return 0x0892D0
        case .purple: return 0xA06CFF
        case .blue: return 0x4A89FF
        case .green: return 0x42D39B
        case .red: return 0xFF5B65
        case .pink: return 0xFF69B6
        case .white: return 0xFFFFFF
        }
    }

    var color: Color { Color(hex: hex) }

    /// Text and icons drawn on top of the accent color.
    var onAccent: Color {
        self == .white ? Color(hex: 0x15202E) : Color(hex: 0x020F17)
    }

    var isLight: Bool { self == .white }
}

/// Theme colors derived from the active accent.
struct ThemePalette {
    let accent: Color
    let onAccent: Color
    let background: Color
    let surface: Color
    let raised: Color
    let floating: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let divider: Color
    let selection: Color
    let destructive: Color
    let warning: Color
    let success: Color
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    /// Blends two 0xRRGGBB colors. `t` = 0 returns `a`, `t` = 1 returns `b`.
    static func blend(_ a: UInt32, _ b: UInt32, _ t: Double) -> Color {
        let amount = min(max(t, 0), 1)
        let ar = Double((a >> 16) & 0xFF), ag = Double((a >> 8) & 0xFF), ab = Double(a & 0xFF)
        let br = Double((b >> 16) & 0xFF), bg = Double((b >> 8) & 0xFF), bb = Double(b & 0xFF)
        return Color(
            .sRGB,
            red: (ar + (br - ar) * amount) / 255.0,
            green: (ag + (bg - ag) * amount) / 255.0,
            blue: (ab + (bb - ab) * amount) / 255.0,
            opacity: 1
        )
    }
}

/// Observable appearance state. Every value is saved to UserDefaults and
/// survives an app restart.
final class AppTheme: ObservableObject {
    private enum Keys {
        static let accent = "zc.theme.accent"
        static let glassEnabled = "zc.theme.glassEnabled"
        static let glassStrength = "zc.theme.glassStrength"
        static let motionEnabled = "zc.theme.motionEnabled"
        static let hapticsEnabled = "zc.theme.hapticsEnabled"
        static let useSystemFont = "zc.theme.useSystemFont"
        static let textScale = "zc.theme.textScale"
    }

    private let defaults: UserDefaults

    @Published var accent: AppAccent {
        didSet { defaults.set(accent.rawValue, forKey: Keys.accent) }
    }

    @Published var glassEnabled: Bool {
        didSet { defaults.set(glassEnabled, forKey: Keys.glassEnabled) }
    }

    @Published var glassStrength: Double {
        didSet { defaults.set(glassStrength, forKey: Keys.glassStrength) }
    }

    @Published var motionEnabled: Bool {
        didSet { defaults.set(motionEnabled, forKey: Keys.motionEnabled) }
    }

    @Published var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    @Published var useSystemFont: Bool {
        didSet { defaults.set(useSystemFont, forKey: Keys.useSystemFont) }
    }

    @Published var textScale: Double {
        didSet { defaults.set(textScale, forKey: Keys.textScale) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedAccent = defaults.string(forKey: Keys.accent).flatMap(AppAccent.init(rawValue:)) ?? .cyan
        accent = savedAccent
        glassEnabled = defaults.object(forKey: Keys.glassEnabled) as? Bool ?? true
        glassStrength = defaults.object(forKey: Keys.glassStrength) as? Double ?? 1.0
        motionEnabled = defaults.object(forKey: Keys.motionEnabled) as? Bool ?? true
        hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
        useSystemFont = defaults.object(forKey: Keys.useSystemFont) as? Bool ?? true
        textScale = defaults.object(forKey: Keys.textScale) as? Double ?? 1.0
    }

    var palette: ThemePalette { AppTheme.palette(for: accent) }

    /// Rounded system font, or the plain system font when the user picks it.
    var fontDesign: Font.Design { useSystemFont ? .default : .rounded }

    /// A scaled app font. Sizes are multiplied by the saved text scale.
    func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: max(9, size * textScale), weight: weight, design: fontDesign)
    }

    /// Returns the animation only when motion is allowed by settings and by iOS.
    func animation(_ animation: Animation, reduceMotion: Bool = false) -> Animation? {
        (motionEnabled && !reduceMotion) ? animation : nil
    }

    /// Small feedback helper that respects the haptics setting.
    func tapFeedback() {
        if hapticsEnabled { Haptics.light() }
    }

    func successFeedback() {
        if hapticsEnabled { Haptics.success() }
    }

    static func palette(for accent: AppAccent) -> ThemePalette {
        let hex = accent.hex
        let background = Color.black
        if accent == .white {
            return ThemePalette(
                accent: Color(hex: hex),
                onAccent: accent.onAccent,
                background: background,
                surface: Color(hex: 0x101011),
                raised: Color(hex: 0x1D1D20),
                floating: Color(hex: 0x262629),
                textPrimary: Color(hex: 0xF8F8FA),
                textSecondary: Color(hex: 0xC2C2CA),
                textMuted: Color(hex: 0x9C9CA6),
                divider: Color(hex: 0x39393E),
                selection: Color(hex: 0x2A2A2E),
                destructive: Color(hex: 0xFF9C9C),
                warning: Color(hex: 0xE6BE73),
                success: Color(hex: 0x87CAA9)
            )
        }
        return ThemePalette(
            accent: Color(hex: hex),
            onAccent: accent.onAccent,
            background: background,
            surface: Color.blend(0x101216, hex, 0.07),
            raised: Color.blend(0x1B2027, hex, 0.10),
            floating: Color.blend(0x242A32, hex, 0x0D),
            textPrimary: Color(hex: 0xF5F7FA),
            textSecondary: Color(hex: 0xB8C0CC),
            textMuted: Color(hex: 0x929DAC),
            divider: Color.blend(0x293039, hex, 0.16),
            selection: Color.blend(0x101216, hex, 0.30),
            destructive: Color(hex: 0xFF9C9C),
            warning: Color(hex: 0xE6BE73),
            success: Color(hex: 0x87CAA9)
        )
    }
}

enum Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
