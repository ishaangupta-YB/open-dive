import Foundation

/// The app's colours: the theme "T3 Chat" of tweakcn, value for value. The original is Resources/Theme/t3-chat.json, and
/// a test compares every number with it. Nothing in the app may use a colour that does not come from here, apart from
/// the six colours of marks that a person can name ("circle it in red").
public enum Theme {
    public enum Mode: String, Sendable, Hashable, CaseIterable { case light, dark }

    /// Lightness, chroma and hue, as the theme is written.
    public struct OKLCH: Sendable, Hashable {
        public var l: Double, c: Double, h: Double
        public init(_ l: Double, _ c: Double, _ h: Double) { (self.l, self.c, self.h) = (l, c, h) }

        /// In sRGB. All of the theme lies inside it.
        public var rgb: Paint.RGB {
            let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
            func cube(_ v: Double) -> Double { v * v * v }
            let x = cube(l + 0.3963377774 * a + 0.2158037573 * b), y = cube(l - 0.1055613458 * a - 0.0638541728 * b), z = cube(l - 0.0894841775 * a - 1.2914855480 * b)
            func encode(_ v: Double) -> Double { let v = min(1, max(0, v)); return v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
            return Paint.RGB(r: encode(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z),
                             g: encode(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z),
                             b: encode(-0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z))
        }
    }

    /// The names are those of the theme.
    public enum Token: String, Sendable, Hashable, CaseIterable {
        case background
        case foreground
        case card
        case cardForeground = "card-foreground"
        case popover
        case popoverForeground = "popover-foreground"
        case primary
        case primaryForeground = "primary-foreground"
        case secondary
        case secondaryForeground = "secondary-foreground"
        case muted
        case mutedForeground = "muted-foreground"
        case accent
        case accentForeground = "accent-foreground"
        case destructive
        case destructiveForeground = "destructive-foreground"
        case border
        case input
        case ring
        case chart1 = "chart-1"
        case chart2 = "chart-2"
        case chart3 = "chart-3"
        case chart4 = "chart-4"
        case chart5 = "chart-5"
        case sidebar
        case sidebarForeground = "sidebar-foreground"
        case sidebarPrimary = "sidebar-primary"
        case sidebarPrimaryForeground = "sidebar-primary-foreground"
        case sidebarAccent = "sidebar-accent"
        case sidebarAccentForeground = "sidebar-accent-foreground"
        case sidebarBorder = "sidebar-border"
        case sidebarRing = "sidebar-ring"
    }

    public static func color(_ token: Token, _ mode: Mode) -> Paint.RGB { value(token, mode).rgb }
    public static func value(_ token: Token, _ mode: Mode) -> OKLCH { let pair = values[token]!; return mode == .light ? pair.light : pair.dark }

    /// What a colour is for, where the theme's own name would mislead. In the dark its `primary` and `destructive` are
    /// grounds for light words: as words or signs on a window they reach 2.1 and 1.1 to 1 and would not be seen.
    public enum Role: Sendable, Hashable, CaseIterable {
        /// Links and small signs on a window or on the bar.
        case link
        /// The agent's pointer. The same in both modes: it lies over other apps and not over our windows.
        case agent
        /// Grounds of the signs of a state, and the ink on them.
        case done, doneInk, listening, listeningInk, paused, pausedInk, review, reviewInk, failed, failedInk

        public func token(_ mode: Mode) -> Token {
            let isLight = mode == .light
            return switch self {
            case .link: isLight ? .primary : .primaryForeground
            case .agent: .ring
            case .done: .primary
            case .doneInk: .primaryForeground
            case .listening: .chart1
            case .paused: isLight ? .chart5 : .chart3
            case .pausedInk: isLight ? .foreground : .background
            case .review: .chart2
            case .failed: isLight ? .destructive : .chart5
            case .listeningInk, .reviewInk, .failedInk: .destructiveForeground
            }
        }
    }
    public static func color(_ role: Role, _ mode: Mode) -> Paint.RGB { color(role.token(mode), mode) }

    /// `--radius` is 0.5 rem. The steps are shadcn's.
    public enum Radius { public static let small = 4.0, medium = 6.0, large = 8.0, extraLarge = 12.0 }

    private static let values: [Token: (light: OKLCH, dark: OKLCH)] = [
        .background: (.init(0.9754, 0.0084, 325.6414), .init(0.2409, 0.0201, 307.5346)),
        .foreground: (.init(0.3257, 0.1161, 325.0372), .init(0.8398, 0.0387, 309.5391)),
        .card: (.init(0.9754, 0.0084, 325.6414), .init(0.2803, 0.0232, 307.5413)),
        .cardForeground: (.init(0.3257, 0.1161, 325.0372), .init(0.8456, 0.0302, 341.4597)),
        .popover: (.init(1.0, 0.0, 0.0), .init(0.1548, 0.0132, 338.9015)),
        .popoverForeground: (.init(0.3257, 0.1161, 325.0372), .init(0.9647, 0.0091, 341.8035)),
        .primary: (.init(0.5316, 0.1409, 355.1999), .init(0.4607, 0.1853, 4.0994)),
        .primaryForeground: (.init(1.0, 0.0, 0.0), .init(0.856, 0.0618, 346.3684)),
        .secondary: (.init(0.8696, 0.0675, 334.8991), .init(0.3137, 0.0306, 310.061)),
        .secondaryForeground: (.init(0.4448, 0.1341, 324.7991), .init(0.8483, 0.0382, 307.9613)),
        .muted: (.init(0.9395, 0.026, 331.5454), .init(0.2634, 0.0219, 309.4748)),
        .mutedForeground: (.init(0.4924, 0.1244, 324.4523), .init(0.794, 0.0372, 307.1032)),
        .accent: (.init(0.8696, 0.0675, 334.8991), .init(0.3649, 0.0508, 308.4911)),
        .accentForeground: (.init(0.4448, 0.1341, 324.7991), .init(0.9647, 0.0091, 341.8035)),
        .destructive: (.init(0.5248, 0.1368, 20.8317), .init(0.2258, 0.0524, 12.6119)),
        .destructiveForeground: (.init(1.0, 0.0, 0.0), .init(1.0, 0.0, 0.0)),
        .border: (.init(0.8568, 0.0829, 328.911), .init(0.3286, 0.0154, 343.4461)),
        .input: (.init(0.8517, 0.0558, 336.6002), .init(0.3387, 0.0195, 332.8347)),
        .ring: (.init(0.5916, 0.218, 0.5844), .init(0.5916, 0.218, 0.5844)),
        .chart1: (.init(0.6038, 0.2363, 344.4657), .init(0.5316, 0.1409, 355.1999)),
        .chart2: (.init(0.4445, 0.2251, 300.6246), .init(0.5633, 0.1912, 306.8561)),
        .chart3: (.init(0.379, 0.0438, 226.1538), .init(0.7227, 0.1502, 60.5799)),
        .chart4: (.init(0.833, 0.1185, 88.3461), .init(0.6193, 0.2029, 312.7422)),
        .chart5: (.init(0.7843, 0.1256, 58.9964), .init(0.6118, 0.2093, 6.1387)),
        .sidebar: (.init(0.936, 0.0288, 320.5788), .init(0.1893, 0.0163, 331.0475)),
        .sidebarForeground: (.init(0.4948, 0.1909, 354.5435), .init(0.8607, 0.0293, 343.6612)),
        .sidebarPrimary: (.init(0.3963, 0.0251, 285.1962), .init(0.4882, 0.2172, 264.3763)),
        .sidebarPrimaryForeground: (.init(0.9668, 0.0124, 337.5228), .init(1.0, 0.0, 0.0)),
        .sidebarAccent: (.init(0.9789, 0.0013, 106.4235), .init(0.2337, 0.0261, 338.1961)),
        .sidebarAccentForeground: (.init(0.3963, 0.0251, 285.1962), .init(0.9674, 0.0013, 286.3752)),
        .sidebarBorder: (.init(0.9383, 0.0026, 48.7178), .init(0.0, 0.0, 0.0)),
        .sidebarRing: (.init(0.5916, 0.218, 0.5844), .init(0.5916, 0.218, 0.5844)),
    ]
}
