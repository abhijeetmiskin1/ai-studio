import AppKit
import SwiftUI

// MARK: - Hex

extension Color {
    /// Concrete sRGB colour from a 0xRRGGBB literal. Palette values are
    /// resolved explicitly by `Theme` instead of relying on NSAppearance, so a
    /// forced light appearance is honoured even on a dark Mac.
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    /// Appearance-aware colour for ad-hoc cases outside the token set.
    static func dyn(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        })
    }
}

// MARK: - Tokens

/// Semantic tokens resolved through the selected ThemePreset and the effective
/// appearance. `Theme.isDark` is set by ThemeState before the view tree is
/// rebuilt, so every workspace receives the same resolved values.
enum Theme {
    /// Written by ThemeState on the main actor before publishing a change.
    nonisolated(unsafe) static var isDark = false

    private static var palette: ThemePalette { ThemePreset.current.palette }
    private static var values: PaletteValues { palette.values(dark: isDark) }

    // Surfaces
    static var background: Color { values.background }
    static var content: Color { values.content }
    static var surface: Color { values.surface }
    static var surfaceRaised: Color { values.surfaceRaised }
    static var surfaceSunken: Color { values.surfaceSunken }
    static var secondarySurface: Color { values.surfaceRaised }
    static var sidebar: Color { values.sidebar }
    static var sidebarSelection: Color { values.sidebarSelection }
    static var selection: Color { values.sidebarSelection }
    static var composer: Color { values.composer }
    static var inspector: Color { values.inspector }
    static var history: Color { values.history }
    /// The canvas existing workspaces paint behind their content.
    static var workspace: Color { values.background }

    // Text
    static var textPrimary: Color { values.textPrimary }
    static var textSecondary: Color { values.textSecondary }
    static var secondaryText: Color { values.textSecondary }
    static var textTertiary: Color { values.textTertiary }
    static var separator: Color { values.separator }

    // Accent — gold is selection and primary emphasis in every theme.
    static var accent: Color { values.accent }
    static var accentHover: Color { values.accentHover }
    static var accentSoft: Color { values.accentSoft }
    static var onAccent: Color { values.onAccent }
    static var decorative: Color { values.decorative }
    static var decorativeGold: Color { values.decorative }
    static var goldDecorative: Color { values.decorative }
    static var gold: Color { values.accent }
    static var goldAccent: Color { values.accent }
    static var goldSoft: Color { values.accentSoft }
    static var focusRing: Color { values.focusRing }

    // Status
    static var success: Color { values.success }
    static var warning: Color { values.warning }
    static var failure: Color { values.failure }
    static var info: Color { values.info }
    static var successColor: Color { values.success }
    static var warningColor: Color { values.warning }
    static var failureColor: Color { values.failure }

    // Categorical data colours (never used for status semantics)
    static var vizBlue: Color { values.vizBlue }
    static var vizPurple: Color { values.vizPurple }
    static var vizCyan: Color { values.vizCyan }
    static var vizGreen: Color { values.vizGreen }
    static var vizAmber: Color { values.vizAmber }
    static var vizRose: Color { values.vizRose }

    // Ambient + elevation (premium surfaces)
    static var ambientTop: Color { values.accentSoft.opacity(isDark ? 0.22 : 0.16) }
    static var ambientBottom: Color { values.vizBlue.opacity(isDark ? 0.16 : 0.10) }
    static var cardShadow: Color { isDark ? .black.opacity(0.45) : .black.opacity(0.10) }
    static var cardHighlight: Color { isDark ? .white.opacity(0.06) : .white.opacity(0.55) }

    /// Subtle two-step accent used by the brand mark and premium emphasis.
    static var brandGradient: LinearGradient {
        LinearGradient(
            colors: [values.accent, values.accentHover],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Capability colour is categorical (charts and badges), distinct from
    /// status colour which keeps its red/amber/green meaning.
    static func capabilityColor(_ capability: String?) -> Color {
        switch (capability ?? "").lowercased() {
        case "chat", "chat_gateway": return accent
        case "codegen": return vizPurple
        case "image", "image_edit": return vizBlue
        case "tts", "stt", "audio_op": return vizCyan
        case "music": return vizRose
        case "rag_ingest", "rag_query", "rag_answer": return vizGreen
        case "vision": return vizAmber
        case "calc", "calc_verified": return info
        default: return textSecondary
        }
    }

    static func stateColor(_ state: String?) -> Color {
        switch state?.uppercased() ?? "" {
        case "COMPLETED", "LOADED", "IDLE": return success
        case "RUNNING", "LOADING", "CANCELLING": return accent
        case "QUEUED", "WAITING_FOR_MEMORY", "WAITING_FOR_LEASE": return warning
        case "FAILED", "INTERRUPTED", "CANCELLED": return failure
        default: return textSecondary
        }
    }
}

// MARK: - Typography Scale

/// Unified typographic hierarchy using SF Pro Rounded for display/headings/numbers,
/// SF Pro Text for crisp body readability, and SF Mono for technical identifiers.
enum ThemeFont {
    static let heroTitle     = Font.system(size: 24, weight: .bold, design: .rounded)
    static let pageTitle     = Font.system(size: 22, weight: .bold, design: .rounded)
    static let cardTitle     = Font.system(size: 15, weight: .semibold, design: .rounded)
    static let cardSubtitle  = Font.system(size: 12.5, weight: .regular)
    static let body          = Font.system(size: 13.5, weight: .regular)
    static let bodyMedium    = Font.system(size: 13.5, weight: .medium)
    static let caption       = Font.system(size: 12, weight: .regular)
    static let micro         = Font.system(size: 11, weight: .medium)
    static let metricLabel   = Font.system(size: 10.5, weight: .semibold)
    static let metricValue   = Font.system(size: 23, weight: .bold, design: .rounded)
    static let metricDetail  = Font.system(size: 12, weight: .regular)
    static let mono          = Font.system(size: 11.5, weight: .regular, design: .monospaced)
    static let monoSmall     = Font.system(size: 10.5, weight: .medium, design: .monospaced)
}

// MARK: - Shared components

struct SectionCard<Content: View>: View {
    var title: String? = nil
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let title {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(ThemeFont.cardTitle)
                        .foregroundStyle(Theme.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .font(ThemeFont.cardSubtitle)
                            .lineSpacing(2)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Theme.cardHighlight, Theme.separator],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.9
                )
        )
        .shadow(color: Theme.cardShadow.opacity(0.16), radius: 4, y: 1.5)
    }
}

struct StatusPill: View {
    var text: String
    var color: Color
    var symbol: String? = nil

    /// Small coloured text sits on a 12% tint of the same hue, which lowers
    /// contrast. In light appearance the label is darkened slightly so every
    /// pill keeps >= 4.5:1 against its own tint.
    private var labelColor: Color {
        guard !Theme.isDark else { return color }
        guard let base = NSColor(color).usingColorSpace(.sRGB) else { return color }
        let factor = 0.82
        return Color(
            .sRGB,
            red: Double(base.redComponent) * factor,
            green: Double(base.greenComponent) * factor,
            blue: Double(base.blueComponent) * factor,
            opacity: 1
        )
    }

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .padding(.horizontal, 8.5).padding(.vertical, 3)
        .foregroundStyle(labelColor)
        .background(color.opacity(0.13), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.24), lineWidth: 0.6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

struct Metric: View {
    var label: String
    var value: String
    var detail: String?
    var tint: Color = Theme.textPrimary

    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(ThemeFont.metricLabel)
                .tracking(0.6)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(value)
                .font(ThemeFont.metricValue)
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .contentTransition(.numericText())
            if let detail {
                Text(detail)
                    .font(ThemeFont.metricDetail)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(hovering ? Theme.surfaceRaised : Theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [hovering ? Theme.accent.opacity(0.45) : Theme.cardHighlight, Theme.separator],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.9
                )
        )
        .shadow(color: Theme.cardShadow.opacity(hovering ? 0.22 : 0.12), radius: hovering ? 6 : 3, y: hovering ? 2.5 : 1)
        .offset(y: hovering ? -1 : 0)
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: hovering)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(detail.map { "\(value), \($0)" } ?? value)
    }
}

struct EmptyState: View {
    var symbol: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.textSecondary)
            Text(title).font(.system(size: 14.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Text(message).font(.system(size: 12.5)).multilineTextAlignment(.center)
                .foregroundStyle(Theme.textSecondary).frame(maxWidth: 380)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
        .accessibilityElement(children: .combine)
    }
}

struct ErrorBanner: View {
    var message: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.failure)
            Text(message).font(.system(size: 12.5)).foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let retry {
                Button("Retry", action: retry).buttonStyle(.borderless)
                    .font(.system(size: 13, weight: .semibold))
                    .help("Try the operation again")
            }
        }
        .padding(12)
        .background(Theme.failure.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.failure.opacity(0.28)))
        .accessibilityElement(children: .combine)
    }
}

/// Universal snappy spring press-and-hover style for custom cards, pills, and tiles.
struct StudioPressButtonStyle: ButtonStyle {
    var pressScale: CGFloat = 0.965
    var hoverScale: CGFloat = 1.015

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, pressScale: pressScale, hoverScale: hoverScale)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let pressScale: CGFloat
        let hoverScale: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? pressScale : (hovering ? hoverScale : 1.0))
                .brightness(configuration.isPressed ? -0.03 : (hovering ? 0.03 : 0))
                .animation(.spring(response: 0.20, dampingFraction: 0.68), value: configuration.isPressed)
                .animation(.spring(response: 0.22, dampingFraction: 0.76), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

struct GoldButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GoldButtonBody(configuration: configuration)
    }

    private struct GoldButtonBody: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .padding(.horizontal, 16).padding(.vertical, 8)
                .foregroundStyle(Theme.onAccent)
                .background(
                    LinearGradient(
                        colors: configuration.isPressed
                            ? [Theme.accentHover, Theme.accent]
                            : (hovering ? [Theme.accentHover, Theme.accent] : [Theme.accent, Theme.accentHover.opacity(0.92)]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(hovering ? 0.34 : 0.16), lineWidth: 0.8)
                )
                .scaleEffect(configuration.isPressed ? 0.955 : (hovering ? 1.02 : 1.0))
                .shadow(color: Theme.accent.opacity(hovering ? 0.36 : 0.16), radius: hovering ? 6 : 3, y: hovering ? 2.5 : 1)
                .animation(.spring(response: 0.20, dampingFraction: 0.65), value: configuration.isPressed)
                .animation(.spring(response: 0.22, dampingFraction: 0.72), value: hovering)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onHover { hovering = $0 }
        }
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietButtonBody(configuration: configuration)
    }

    private struct QuietButtonBody: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .padding(.horizontal, 13).padding(.vertical, 7)
                .foregroundStyle(Theme.textPrimary)
                .background(
                    configuration.isPressed ? Theme.surfaceSunken : (hovering ? Theme.surfaceRaised : Theme.surface),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(hovering ? Theme.accent.opacity(0.55) : Theme.separator, lineWidth: 0.85))
                .scaleEffect(configuration.isPressed ? 0.96 : (hovering ? 1.012 : 1.0))
                .shadow(color: Theme.cardShadow.opacity(hovering ? 0.16 : 0.0), radius: 4, y: 1.5)
                .animation(.spring(response: 0.20, dampingFraction: 0.70), value: configuration.isPressed)
                .animation(.spring(response: 0.22, dampingFraction: 0.76), value: hovering)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onHover { hovering = $0 }
        }
    }
}

/// Switchable ambient background supporting Galaxy, Aurora, Cosmic Nebula,
/// Deep Starfield, Cyber Grid, and Plain modes. Purely decorative; content
/// stays fully legible.
struct PremiumBackground: View {
    @StateObject private var theme = ThemeState.shared

    var body: some View {
        StudioAmbientBackground(style: theme.backgroundStyle)
    }
}

/// Interactive floating multi-bot companion dock.
struct FloatingAssistant: View {
    var body: some View {
        FloatingBotHub()
    }
}
