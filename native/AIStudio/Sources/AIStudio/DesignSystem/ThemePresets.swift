import AppKit
import SwiftUI

// MARK: - Appearance

/// Appearance is deliberately independent of the visual theme. A user can run
/// Classic Gold on a light Mac, Silver in dark chrome, or hand chrome back to
/// macOS with Follow System.
enum ThemeAppearance: String, CaseIterable, Identifiable {
    case light, dark, system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .system: return "Follow System"
        }
    }

    /// Short label used in the compact status bar / toolbar.
    var shortTitle: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .system: return "System"
        }
    }

    var subtitle: String {
        switch self {
        case .light: return "Force light chrome"
        case .dark: return "Force dark chrome"
        case .system: return "Use the macOS setting"
        }
    }

    var symbol: String {
        switch self {
        case .light: return "sun.max"
        case .dark: return "moon"
        case .system: return "circle.lefthalf.filled"
        }
    }

    /// nil means "inherit from macOS", which is what Follow System needs.
    var colorScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        case .system: return nil
        }
    }
}

// MARK: - Background visual styles

/// Ambient backdrop rendered behind every workspace canvas. Independent of
/// color theme and light/dark appearance so users can pair any palette with
/// rich cosmic visuals (Galaxy, Nebula, Starfield, Aurora, Cyber Grid) or a
/// clean Plain surface.
enum BackgroundVisualStyle: String, CaseIterable, Identifiable {
    case galaxy
    case aurora
    case nebula
    case starfield
    case cyberGrid
    case plain

    var id: String { rawValue }

    var title: String {
        switch self {
        case .galaxy: return "Galaxy"
        case .aurora: return "Aurora"
        case .nebula: return "Cosmic Nebula"
        case .starfield: return "Deep Starfield"
        case .cyberGrid: return "Cyber Grid"
        case .plain: return "Plain"
        }
    }

    var subtitle: String {
        switch self {
        case .galaxy: return "Spiral galaxy core, nebula arms & stars"
        case .aurora: return "Drifting luminous orbs & soft grid"
        case .nebula: return "Layered violet, cyan & rose dust clouds"
        case .starfield: return "Calm parallax stars & constellations"
        case .cyberGrid: return "Perspective horizon grid & soft glow"
        case .plain: return "Clean solid canvas, zero ambient motion"
        }
    }

    var symbol: String {
        switch self {
        case .galaxy: return "sparkles"
        case .aurora: return "aqi.medium"
        case .nebula: return "cloud.moon.fill"
        case .starfield: return "star.fill"
        case .cyberGrid: return "grid"
        case .plain: return "square.fill"
        }
    }

    nonisolated(unsafe) static var current: BackgroundVisualStyle = .plain
}

// MARK: - Palette values

/// Every semantic surface the app may use. Values are concrete sRGB colours
/// resolved by `Theme` for the effective appearance, so forcing light chrome
/// works even when macOS is dark.
struct PaletteValues {
    var background: Color
    var content: Color
    var surface: Color
    var surfaceRaised: Color
    var surfaceSunken: Color
    var sidebar: Color
    var sidebarSelection: Color
    var composer: Color
    var inspector: Color
    var history: Color
    var textPrimary: Color
    var textSecondary: Color
    var textTertiary: Color
    var separator: Color
    var accent: Color
    var accentHover: Color
    var accentSoft: Color
    var onAccent: Color
    var decorative: Color
    var success: Color
    var warning: Color
    var failure: Color
    var info: Color
    var vizBlue: Color
    var vizPurple: Color
    var vizCyan: Color
    var vizGreen: Color
    var vizAmber: Color
    var vizRose: Color
    var focusRing: Color
}

extension PaletteValues {
    /// Compact hex factory. Focus defaults to the accent when omitted.
    static func make(
        background: UInt32, content: UInt32, surface: UInt32, raised: UInt32, sunken: UInt32,
        sidebar: UInt32, selection: UInt32, composer: UInt32, inspector: UInt32, history: UInt32,
        primary: UInt32, secondary: UInt32, tertiary: UInt32, separator: UInt32,
        accent: UInt32, accentHover: UInt32, accentSoft: UInt32, onAccent: UInt32,
        decorative: UInt32,
        success: UInt32, warning: UInt32, failure: UInt32, info: UInt32,
        vizBlue: UInt32, vizPurple: UInt32, vizCyan: UInt32,
        vizGreen: UInt32, vizAmber: UInt32, vizRose: UInt32,
        focus: UInt32? = nil
    ) -> PaletteValues {
        PaletteValues(
            background: Color(hex: background),
            content: Color(hex: content),
            surface: Color(hex: surface),
            surfaceRaised: Color(hex: raised),
            surfaceSunken: Color(hex: sunken),
            sidebar: Color(hex: sidebar),
            sidebarSelection: Color(hex: selection),
            composer: Color(hex: composer),
            inspector: Color(hex: inspector),
            history: Color(hex: history),
            textPrimary: Color(hex: primary),
            textSecondary: Color(hex: secondary),
            textTertiary: Color(hex: tertiary),
            separator: Color(hex: separator),
            accent: Color(hex: accent),
            accentHover: Color(hex: accentHover),
            accentSoft: Color(hex: accentSoft),
            onAccent: Color(hex: onAccent),
            decorative: Color(hex: decorative),
            success: Color(hex: success),
            warning: Color(hex: warning),
            failure: Color(hex: failure),
            info: Color(hex: info),
            vizBlue: Color(hex: vizBlue),
            vizPurple: Color(hex: vizPurple),
            vizCyan: Color(hex: vizCyan),
            vizGreen: Color(hex: vizGreen),
            vizAmber: Color(hex: vizAmber),
            vizRose: Color(hex: vizRose),
            focusRing: Color(hex: focus ?? accent)
        )
    }
}

struct ThemePalette {
    var light: PaletteValues
    var dark: PaletteValues

    /// Identity swatches used by previews and the brand mark. Never used as a
    /// background in the RGB theme.
    var spectrum: [Color]

    func values(dark: Bool) -> PaletteValues { dark ? self.dark : light }
}

// MARK: - Presets

/// Three production themes. Classic Gold is the default identity. Silver
/// Professional is cool graphite. RGB Intelligence uses neutral surfaces with
/// restrained semantic accents; gold is reserved for selection and premium
/// emphasis.
enum ThemePreset: String, CaseIterable, Identifiable {
    case classicGold, silverProfessional, rgbIntelligence, auroraStudio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classicGold: return "Classic Gold"
        case .silverProfessional: return "Silver Professional"
        case .rgbIntelligence: return "RGB Intelligence"
        case .auroraStudio: return "Aurora Studio"
        }
    }

    var subtitle: String {
        switch self {
        case .classicGold: return "Warm white, antique gold"
        case .silverProfessional: return "Cool white, platinum graphite"
        case .rgbIntelligence: return "Neutral surfaces, spectrum accents"
        case .auroraStudio: return "Cosmic indigo, electric violet & cyan"
        }
    }

    /// Set by ThemeState before the view tree is rebuilt. Read by Theme's
    /// computed tokens so views need no environment plumbing.
    nonisolated(unsafe) static var current: ThemePreset = .classicGold

    var palette: ThemePalette {
        switch self {
        case .classicGold: return .classicGold
        case .silverProfessional: return .silverProfessional
        case .rgbIntelligence: return .rgbIntelligence
        case .auroraStudio: return .auroraStudio
        }
    }
}

extension ThemePalette {
    // MARK: Classic Gold
    //
    // Light: background #FAFAF8, content #FFFFFF, sidebar #F0F1F3, secondary
    // surface #F5F4F0, decorative gold #B79543. The action gold is darkened to
    // #8A6A1F so 12 pt semibold label text reaches >= 4.5:1.
    // Dark: layered graphite with champagne accents; sidebar, workspace,
    // composer, inspector and history each get a distinct near-black step.

    static let classicGold = ThemePalette(
        light: .make(
            background: 0xFAFAF8, content: 0xFFFFFF, surface: 0xFFFFFF,
            raised: 0xF5F4F0, sunken: 0xF2F1EC,
            sidebar: 0xF0F1F3, selection: 0xE7E4D8,
            composer: 0xFFFFFF, inspector: 0xF7F6F2, history: 0xFBFAF7,
            primary: 0x1B1A17, secondary: 0x5E5B54, tertiary: 0x6E6A61,
            separator: 0xE2E0D9,
            accent: 0x86661D, accentHover: 0x6F5417, accentSoft: 0xF4EEDC,
            onAccent: 0xFFFFFF, decorative: 0xB79543,
            success: 0x1E7A4A, warning: 0x8A5A0B, failure: 0xA3332B, info: 0x2C5FA8,
            vizBlue: 0x2A5FA8, vizPurple: 0x5B45A8, vizCyan: 0x0E6F78,
            vizGreen: 0x1E7A4A, vizAmber: 0x8A5A0B, vizRose: 0xA33B63
        ),
        dark: .make(
            background: 0x101113, content: 0x191B1F, surface: 0x21242A,
            raised: 0x292D34, sunken: 0x151619,
            sidebar: 0x15171B, selection: 0x2E2A20,
            composer: 0x1D2025, inspector: 0x17191D, history: 0x1B1D22,
            primary: 0xEDEAE2, secondary: 0xACA79C, tertiary: 0x9C978D,
            separator: 0x33373F,
            accent: 0xD8BA79, accentHover: 0xE5CB90, accentSoft: 0x2E291D,
            onAccent: 0x191305, decorative: 0xB79543,
            success: 0x5CC28D, warning: 0xE4B45C, failure: 0xEC7A70, info: 0x7FB2F2,
            vizBlue: 0x7FB2F2, vizPurple: 0xBB9DF7, vizCyan: 0x62D6DA,
            vizGreen: 0x5CC28D, vizAmber: 0xE4B45C, vizRose: 0xF092B4
        ),
        spectrum: [Color(hex: 0xB79543), Color(hex: 0xD8BA79), Color(hex: 0x8A6A1F)]
    )

    // MARK: Silver Professional
    //
    // White / platinum / cool silver / graphite. Accent is graphite so the
    // chrome stays neutral; platinum is decorative.

    static let silverProfessional = ThemePalette(
        light: .make(
            background: 0xF7F8FA, content: 0xFFFFFF, surface: 0xFFFFFF,
            raised: 0xEDF0F4, sunken: 0xF1F3F6,
            sidebar: 0xE9EDF1, selection: 0xDDE4EC,
            composer: 0xFFFFFF, inspector: 0xF5F7F9, history: 0xFAFBFC,
            primary: 0x191C21, secondary: 0x575F6A, tertiary: 0x636C77,
            separator: 0xD9DEE5,
            accent: 0x46515F, accentHover: 0x39424E, accentSoft: 0xE8ECF1,
            onAccent: 0xFFFFFF, decorative: 0x9AA6B4,
            success: 0x1E7A4A, warning: 0x8A5A0B, failure: 0xA3332B, info: 0x2C5FA8,
            vizBlue: 0x2A5FA8, vizPurple: 0x5B45A8, vizCyan: 0x0E6F78,
            vizGreen: 0x1E7A4A, vizAmber: 0x8A5A0B, vizRose: 0xA33B63
        ),
        dark: .make(
            background: 0x0F1216, content: 0x181C21, surface: 0x1E232A,
            raised: 0x262C34, sunken: 0x14181C,
            sidebar: 0x14171C, selection: 0x2A323C,
            composer: 0x1C2128, inspector: 0x161A1F, history: 0x1A1E24,
            primary: 0xE8EBEF, secondary: 0xA5AEBA, tertiary: 0x8C96A2,
            separator: 0x313841,
            accent: 0xC6CFD9, accentHover: 0xD8E0E8, accentSoft: 0x293039,
            onAccent: 0x12161A, decorative: 0x9AA6B4,
            success: 0x5CC28D, warning: 0xE4B45C, failure: 0xEC7A70, info: 0x7FB2F2,
            vizBlue: 0x7FB2F2, vizPurple: 0xBB9DF7, vizCyan: 0x62D6DA,
            vizGreen: 0x5CC28D, vizAmber: 0xE4B45C, vizRose: 0xF092B4
        ),
        spectrum: [Color(hex: 0x9AA6B4), Color(hex: 0xC6CFD9), Color(hex: 0x6E7A88)]
    )

    // MARK: RGB Intelligence
    //
    // Neutral surfaces in both appearances. Blue / purple / cyan / green /
    // amber / red are semantic accents only; gold is primary selection and
    // premium emphasis. No rainbow backgrounds, no animated borders.

    static let rgbIntelligence = ThemePalette(
        light: .make(
            background: 0xF7F8FA, content: 0xFFFFFF, surface: 0xFFFFFF,
            raised: 0xF1F3F6, sunken: 0xF3F4F7,
            sidebar: 0xEDF0F4, selection: 0xF0E9D8,
            composer: 0xFFFFFF, inspector: 0xF6F7F9, history: 0xFAFBFC,
            primary: 0x15171B, secondary: 0x59616C, tertiary: 0x646C77,
            separator: 0xDCE1E7,
            accent: 0x86661D, accentHover: 0x6F5417, accentSoft: 0xF4EEDC,
            onAccent: 0xFFFFFF, decorative: 0xB79543,
            success: 0x1E7A4A, warning: 0x8A5A0B, failure: 0xA3332B, info: 0x2563A8,
            vizBlue: 0x2A5FA8, vizPurple: 0x5B45A8, vizCyan: 0x0E6F78,
            vizGreen: 0x1E7A4A, vizAmber: 0x8A5A0B, vizRose: 0xA33B63
        ),
        dark: .make(
            background: 0x0A0C0F, content: 0x14181D, surface: 0x1B2026,
            raised: 0x232930, sunken: 0x111419,
            sidebar: 0x101419, selection: 0x2C2820,
            composer: 0x191D23, inspector: 0x13171C, history: 0x171B20,
            primary: 0xE9EDF2, secondary: 0xA2ABB7, tertiary: 0x8A94A0,
            separator: 0x2E353E,
            accent: 0xD8BA79, accentHover: 0xE5CB90, accentSoft: 0x2C271C,
            onAccent: 0x181204, decorative: 0xB79543,
            success: 0x5CC28D, warning: 0xE4B45C, failure: 0xEC7A70, info: 0x6FA8E8,
            vizBlue: 0x6FA8E8, vizPurple: 0xB39AF5, vizCyan: 0x5FD3D8,
            vizGreen: 0x5CC28D, vizAmber: 0xE4B45C, vizRose: 0xF08BB0,
            focus: 0x6FA8E8
        ),
        spectrum: [
            Color(hex: 0x3B82F6), Color(hex: 0x8B5CF6), Color(hex: 0x06B6D4),
            Color(hex: 0x22C55E), Color(hex: 0xF59E0B), Color(hex: 0xEF4444),
        ]
    )

    // MARK: Aurora Studio
    //
    // Vibrant cosmic indigo + electric violet, luminous cyan, emerald & warm amber.
    static let auroraStudio = ThemePalette(
        light: .make(
            background: 0xF5F6FC, content: 0xFFFFFF, surface: 0xFFFFFF,
            raised: 0xEEF1FA, sunken: 0xEAEFF9,
            sidebar: 0xE9ECF7, selection: 0xDFE3F8,
            composer: 0xFFFFFF, inspector: 0xF4F6FC, history: 0xF9FAFE,
            primary: 0x131629, secondary: 0x4E5672, tertiary: 0x67708E,
            separator: 0xD6DCF0,
            accent: 0x5B3DF5, accentHover: 0x482BD8, accentSoft: 0xEBE7FF,
            onAccent: 0xFFFFFF, decorative: 0x8B5CF6,
            success: 0x0E8A5C, warning: 0xB86A08, failure: 0xC82D45, info: 0x1F6CE5,
            vizBlue: 0x2563EB, vizPurple: 0x7C3AED, vizCyan: 0x0891B2,
            vizGreen: 0x059669, vizAmber: 0xD97706, vizRose: 0xDB2777,
            focus: 0x5B3DF5
        ),
        dark: .make(
            background: 0x090B14, content: 0x101322, surface: 0x161B2E,
            raised: 0x1D233B, sunken: 0x0C0F1B,
            sidebar: 0x0D101D, selection: 0x242A4A,
            composer: 0x151A2C, inspector: 0x111525, history: 0x141829,
            primary: 0xF1F4FF, secondary: 0xA6B0CF, tertiary: 0x808BA9,
            separator: 0x293152,
            accent: 0x8B72FF, accentHover: 0xA38FFF, accentSoft: 0x26204A,
            onAccent: 0x0B081A, decorative: 0x67E8F9,
            success: 0x34D399, warning: 0xFBBF24, failure: 0xFB7185, info: 0x60A5FA,
            vizBlue: 0x60A5FA, vizPurple: 0xA78BFA, vizCyan: 0x22D3EE,
            vizGreen: 0x34D399, vizAmber: 0xFBBF24, vizRose: 0xF472B6,
            focus: 0x22D3EE
        ),
        spectrum: [
            Color(hex: 0x8B5CF6), Color(hex: 0x22D3EE), Color(hex: 0x34D399),
            Color(hex: 0xF472B6), Color(hex: 0xFBBF24)
        ]
    )
}

// MARK: - Persisted state

/// Owns theme + appearance, persists both to
/// `Application Support/AIStudio/theme.json`, and applies the resolved
/// appearance to AppKit so system chrome (lists, fields, menus) matches the
/// chosen mode even when it disagrees with the current macOS setting.
@MainActor
final class ThemeState: ObservableObject {
    static let shared = ThemeState()

    @Published var preset: ThemePreset {
        didSet { synchronize() }
    }

    @Published var appearance: ThemeAppearance {
        didSet { synchronize() }
    }

    @Published var backgroundStyle: BackgroundVisualStyle {
        didSet { synchronize() }
    }

    @Published private(set) var systemIsDark: Bool

    /// Bumped on every theme/appearance change so the root view can rebuild
    /// with the new static tokens (see ContentView.id(theme.rebuildKey)).
    @Published private(set) var revision: Int = 0

    private var systemObservers: [NSObjectProtocol] = []

    private init() {
        let loaded = Self.load()
        preset = loaded.preset
        appearance = loaded.appearance
        backgroundStyle = loaded.backgroundStyle
        systemIsDark = Self.systemReportsDark()
        synchronize(save: false)
        startObservingSystemAppearance()
    }

    // MARK: Derived state

    var effectiveIsDark: Bool {
        switch appearance {
        case .light: return false
        case .dark: return true
        case .system: return systemIsDark
        }
    }

    var colorScheme: ColorScheme? { appearance.colorScheme }

    var effectiveDescription: String {
        let mode = effectiveIsDark ? "Dark" : "Light"
        switch appearance {
        case .system: return "Effective: \(mode) · follows macOS"
        case .light, .dark: return "Effective: \(mode) · forced"
        }
    }

    /// Any change to this value rebuilds the root view so the static Theme
    /// tokens are re-read. Background style changes update reactively without
    /// tearing down the entire NavigationSplitView.
    var rebuildKey: String {
        "\(preset.rawValue)|\(appearance.rawValue)|\(effectiveIsDark ? "dark" : "light")"
    }

    // MARK: Mutation

    private func synchronize(save: Bool = true) {
        // Follow System must resolve from the real OS setting, not from a
        // previously forced NSApp.appearance. Refresh it before computing the
        // effective palette.
        if appearance == .system {
            let dark = Self.systemReportsDark()
            if dark != systemIsDark { systemIsDark = dark }
        }
        ThemePreset.current = preset
        BackgroundVisualStyle.current = backgroundStyle
        Theme.isDark = effectiveIsDark
        NSApplication.shared.appearance = appearance.nsAppearance
        revision &+= 1
        if save { persist() }
    }

    private func startObservingSystemAppearance() {
        // AppleInterfaceThemeChangedNotification is the supported signal for a
        // macOS appearance change. Re-checking on activation covers the cases
        // where the distributed notification is missed (for example while the
        // app is suspended).
        let distributed = DistributedNotificationCenter.default()
        systemObservers.append(
            distributed.addObserver(
                forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.systemAppearanceMayHaveChanged()
                }
            }
        )
        systemObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.systemAppearanceMayHaveChanged()
                }
            }
        )
    }

    private func systemAppearanceMayHaveChanged() {
        // While a forced appearance is active, NSApp.effectiveAppearance
        // reflects our own override, not macOS. Only Follow System tracks the
        // real system setting.
        guard appearance == .system else { return }
        let dark = Self.systemReportsDark()
        guard dark != systemIsDark else { return }
        systemIsDark = dark
        synchronize()
    }

    private static func systemReportsDark() -> Bool {
        // Prefer the global preference: it is authoritative even while
        // NSApp.appearance is forcibly overridden. A missing key means light.
        if let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") {
            return style.lowercased() == "dark"
        }
        // Effective appearance is only trustworthy when the app is not forcing
        // its own appearance yet.
        if NSApplication.shared.appearance == nil {
            return NSApplication.shared.effectiveAppearance
                .bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
        return false
    }

    // MARK: Persistence

    private struct StoredTheme: Codable {
        var preset: String?
        var appearance: String?
        var backgroundStyle: String?
    }

    private static var storeURL: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIStudio", isDirectory: true)
            .appendingPathComponent("theme.json")
    }

    private static func load() -> (preset: ThemePreset, appearance: ThemeAppearance, backgroundStyle: BackgroundVisualStyle) {
        guard let data = try? Data(contentsOf: storeURL),
              let stored = try? JSONDecoder().decode(StoredTheme.self, from: data) else {
            return (.classicGold, .system, .plain)
        }
        let preset = stored.preset.flatMap(ThemePreset.init(rawValue:)) ?? .classicGold
        let appearance = stored.appearance.flatMap(ThemeAppearance.init(rawValue:)) ?? .system
        let bg = stored.backgroundStyle.flatMap(BackgroundVisualStyle.init(rawValue:)) ?? .plain
        return (preset, appearance, bg)
    }

    private func persist() {
        let url = Self.storeURL
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            // Merge into the existing document so unknown keys written by other
            // components are preserved. Older files only contain "preset"; the
            // missing "appearance" defaults to Follow System on next load.
            var object: [String: Any] = [:]
            if let data = try? Data(contentsOf: url),
               let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                object = existing
            }
            object["preset"] = preset.rawValue
            object["appearance"] = appearance.rawValue
            object["backgroundStyle"] = backgroundStyle.rawValue
            let data = try JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .sortedKeys]
            )
            try data.write(to: url, options: .atomic)
        } catch {
            // Persistence failures must never break the running UI.
        }
    }
}
