import SwiftUI

// MARK: - Animated Ambient Background

/// GPU-composited animated aurora background with drifting luminous orbs,
/// subtle neural grid, and soft depth vignette. Automatically freezes motion
/// when macOS Reduce Motion is enabled.
struct AuroraAnimatedBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if reduceMotion {
                staticBackdrop
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !appearsActive)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in
                        drawOrbs(ctx: &ctx, size: size, time: t)
                        drawGrid(ctx: &ctx, size: size)
                    }
                }
                .drawingGroup()
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(false)
    }

    private var staticBackdrop: some View {
        Canvas { ctx, size in
            drawOrbs(ctx: &ctx, size: size, time: 0)
            drawGrid(ctx: &ctx, size: size)
        }
        .drawingGroup()
        .ignoresSafeArea()
    }

    private func drawOrbs(ctx: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let w = max(size.width, 1)
        let h = max(size.height, 1)
        let alphaScale: Double = Theme.isDark ? 0.22 : 0.13

        let orbs: [(cx: Double, cy: Double, r: Double, color: Color)] = [
            (0.18 + 0.06 * sin(time * 0.23), 0.16 + 0.05 * cos(time * 0.19),
             min(w, h) * 0.55, Theme.accent.opacity(alphaScale)),
            (0.84 + 0.05 * cos(time * 0.17), 0.24 + 0.06 * sin(time * 0.21),
             min(w, h) * 0.48, Theme.vizPurple.opacity(alphaScale * 0.9)),
            (0.76 + 0.06 * sin(time * 0.15 + 1.2), 0.85 + 0.05 * cos(time * 0.18),
             min(w, h) * 0.52, Theme.vizCyan.opacity(alphaScale * 0.85)),
            (0.24 + 0.05 * cos(time * 0.2 + 2.1), 0.82 + 0.04 * sin(time * 0.16),
             min(w, h) * 0.42, Theme.vizBlue.opacity(alphaScale * 0.75))
        ]

        for orb in orbs {
            let center = CGPoint(x: w * orb.cx, y: h * orb.cy)
            let rect = CGRect(x: center.x - orb.r, y: center.y - orb.r, width: orb.r * 2, height: orb.r * 2)
            let grad = Gradient(colors: [orb.color, orb.color.opacity(0.0)])
            ctx.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(grad, center: center, startRadius: 8, endRadius: orb.r)
            )
        }
    }

    private func drawGrid(ctx: inout GraphicsContext, size: CGSize) {
        let step: CGFloat = 32
        var path = Path()
        var x: CGFloat = 0
        while x < size.width {
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: size.height))
            x += step
        }
        var y: CGFloat = 0
        while y < size.height {
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            y += step
        }
        ctx.stroke(path, with: .color(Theme.textPrimary.opacity(Theme.isDark ? 0.032 : 0.028)), lineWidth: 0.5)
    }
}

// MARK: - Hero Neural Wave Banner

/// Sleek animated neural-wave hero banner for the Overview workspace.
struct HeroNeuralWaveBanner: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive
    @State private var pulse = false

    private var connectionColor: Color {
        switch state.connection {
        case .ready: return Theme.success
        case .connecting: return Theme.warning
        case .offline: return Theme.failure
        }
    }

    private var connectionText: String {
        switch state.connection {
        case .ready: return "Engine Online · Loopback Verified"
        case .connecting: return "Connecting to Local Runtime…"
        case .offline: return "Backend Offline"
        }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            // Animated wave canvas backdrop
            if reduceMotion {
                waveCanvas(time: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !appearsActive)) { tl in
                    waveCanvas(time: tl.date.timeIntervalSinceReferenceDate)
                }
                .drawingGroup()
            }

            HStack(alignment: .center, spacing: 18) {
                // Glowing geometric emblem
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Theme.accent.opacity(0.32), Theme.vizPurple.opacity(0.14), .clear],
                                center: .center, startRadius: 6, endRadius: 38
                            )
                        )
                        .frame(width: 72, height: 72)
                        .scaleEffect(pulse ? 1.08 : 0.96)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 2.6).repeatForever(autoreverses: true), value: pulse)

                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Theme.accent, Theme.vizPurple, Theme.vizCyan],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 50, height: 50)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                        )
                        .shadow(color: Theme.accent.opacity(0.45), radius: 12, y: 4)

                    Image(systemName: "sparkles")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("AI Studio")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        StatusPill(
                            text: "v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.5.20")",
                            color: Theme.vizPurple,
                            symbol: "cpu"
                        )
                        StatusPill(
                            text: (state.status?.mode ?? "balanced").capitalized,
                            color: Theme.accent,
                            symbol: "gauge.with.dots.needle.33percent"
                        )
                    }

                    Text("Private, loopback-isolated local inference, creative studios, training & hybrid compute fabric.")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)

                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(connectionColor.opacity(0.35))
                                    .frame(width: 14, height: 14)
                                    .scaleEffect(pulse ? 1.35 : 0.85)
                                    .opacity(pulse ? 0.15 : 0.65)
                                    .animation(reduceMotion ? nil : .easeOut(duration: 1.8).repeatForever(autoreverses: false), value: pulse)
                                Circle()
                                    .fill(connectionColor)
                                    .frame(width: 7, height: 7)
                            }
                            Text(connectionText)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(connectionColor)
                        }

                        if let top = state.loadedModels.first {
                            StatusPill(text: top.id, color: Theme.vizCyan, symbol: "bolt.fill")
                        }
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 12)

                VStack(alignment: .trailing, spacing: 8) {
                    Button {
                        state.workspace = .chat
                    } label: {
                        Label("Start Chat", systemImage: "bubble.left.and.sparkles.fill")
                    }
                    .buttonStyle(GoldButtonStyle())

                    Button {
                        state.workspace = .compute
                    } label: {
                        Label("Compute Fabric", systemImage: "cpu.fill")
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
            .padding(20)
        }
        .background(
            LinearGradient(
                colors: [
                    Theme.surfaceRaised,
                    Theme.surface.opacity(0.95),
                    Theme.accentSoft.opacity(Theme.isDark ? 0.25 : 0.35)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Theme.accent.opacity(0.45), Theme.vizPurple.opacity(0.28), Theme.vizCyan.opacity(0.32)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.1
                )
        )
        .shadow(color: Theme.cardShadow, radius: 16, y: 6)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onAppear { pulse = true }
    }

    private func waveCanvas(time: TimeInterval) -> some View {
        Canvas { ctx, size in
            let waves: [(amp: CGFloat, freq: CGFloat, speed: Double, yFrac: CGFloat, color: Color)] = [
                (14, 0.012, 0.8, 0.72, Theme.accent.opacity(Theme.isDark ? 0.18 : 0.14)),
                (10, 0.018, -0.6, 0.78, Theme.vizPurple.opacity(Theme.isDark ? 0.16 : 0.12)),
                (8, 0.022, 1.1, 0.84, Theme.vizCyan.opacity(Theme.isDark ? 0.16 : 0.12))
            ]
            for w in waves {
                var p = Path()
                let baseY = size.height * w.yFrac
                p.move(to: CGPoint(x: 0, y: baseY))
                var x: CGFloat = 0
                while x <= size.width {
                    let y = baseY + sin(x * w.freq + CGFloat(time * w.speed)) * w.amp
                    p.addLine(to: CGPoint(x: x, y: y))
                    x += 8
                }
                ctx.stroke(p, with: .color(w.color), lineWidth: 1.8)
            }
        }
    }
}

// MARK: - Animated Radial Gauge Card

/// Circular progress ring metric with spring animation and gradient arc.
struct RadialGaugeCard: View {
    var title: String
    var valueText: String
    var subtitle: String
    var progress: Double // 0...1
    var colors: [Color]
    var symbol: String

    @State private var animatedProgress: Double = 0

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(Theme.separator.opacity(0.55), lineWidth: 6.5)
                    .frame(width: 54, height: 54)

                Circle()
                    .trim(from: 0, to: max(0.03, min(1.0, animatedProgress)))
                    .stroke(
                        AngularGradient(colors: colors + [colors.first ?? Theme.accent], center: .center),
                        style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 54, height: 54)

                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(colors.first ?? Theme.accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.55)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(valueText)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [Theme.surfaceRaised, Theme.surface],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.cardHighlight, lineWidth: 0.75)
        )
        .shadow(color: Theme.cardShadow, radius: 8, y: 3)
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.82)) {
                animatedProgress = progress
            }
        }
        .onChange(of: progress) { _, newValue in
            withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                animatedProgress = newValue
            }
        }
    }
}

// MARK: - Live System Architecture & Dataflow Diagram

/// Interactive live topology diagram showing the local loopback architecture
/// with animated signal packets flowing between active services.
struct ArchitectureDiagramView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    private var apiUp: Bool { state.connection.isReady }
    private var gwUp: Bool { state.gatewayOn }
    private var workerUp: Bool { state.status?.worker == true }
    private var musicUp: Bool { state.musicOn }
    private var loadedCount: Int { state.loadedModels.count }

    var body: some View {
        SectionCard(
            title: "Live System Architecture & Dataflow",
            subtitle: "Loopback-isolated topology — animated pulses show active pipelines"
        ) {
            ZStack {
                // Animated signal lines
                if reduceMotion {
                    flowCanvas(time: 0)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !appearsActive)) { tl in
                        flowCanvas(time: tl.date.timeIntervalSinceReferenceDate)
                    }
                    .drawingGroup()
                }

                // 3-column node topology
                HStack(spacing: 16) {
                    // Column 1: Client Layer
                    VStack(spacing: 12) {
                        nodePill(
                            title: "Native SwiftUI",
                            subtitle: "\(Workspace.allCases.count) Workspaces",
                            symbol: "macwindow",
                            color: Theme.accent,
                            active: true
                        ) { state.workspace = .overview }

                        nodePill(
                            title: "MCP & Scoped API",
                            subtitle: "0600 Token Auth",
                            symbol: "key.fill",
                            color: Theme.vizPurple,
                            active: apiUp
                        ) { state.workspace = .apiServer }
                    }

                    Spacer(minLength: 8)

                    // Column 2: Control Plane
                    VStack(spacing: 12) {
                        nodePill(
                            title: "Studio API",
                            subtitle: "127.0.0.1:17802",
                            symbol: "server.rack",
                            color: apiUp ? Theme.success : Theme.failure,
                            active: apiUp
                        ) { state.workspace = .jobs }

                        nodePill(
                            title: "Managed Gateway",
                            subtitle: "127.0.0.1:17817",
                            symbol: "network",
                            color: gwUp ? Theme.vizCyan : Theme.textTertiary,
                            active: gwUp
                        ) { state.workspace = .apiServer }

                        nodePill(
                            title: "Dual-Lane Worker",
                            subtitle: workerUp ? "Control + Main" : "Idle",
                            symbol: "gearshape.2.fill",
                            color: workerUp ? Theme.vizBlue : Theme.warning,
                            active: workerUp
                        ) { state.workspace = .jobs }
                    }

                    Spacer(minLength: 8)

                    // Column 3: Execution Runtimes
                    VStack(spacing: 12) {
                        nodePill(
                            title: "Local MLX / GGUF",
                            subtitle: "\(loadedCount) Loaded · :1234",
                            symbol: "cpu.fill",
                            color: loadedCount > 0 ? Theme.success : Theme.vizAmber,
                            active: loadedCount > 0
                        ) { state.workspace = .liveModels }

                        nodePill(
                            title: "Creative & Audio",
                            subtitle: musicUp ? "MFlux + ACE-Step" : "MFlux + Whisper",
                            symbol: "wand.and.stars",
                            color: Theme.vizRose,
                            active: apiUp
                        ) { state.workspace = .images }

                        nodePill(
                            title: "Compute Fabric",
                            subtitle: "Kaggle · Colab · :17810",
                            symbol: "cloud.fill",
                            color: Theme.vizGreen,
                            active: true
                        ) { state.workspace = .compute }
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(minHeight: 196)
        }
    }

    private func nodePill(
        title: String,
        subtitle: String,
        symbol: String,
        color: Color,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color.opacity(active ? 0.18 : 0.08))
                        .frame(width: 30, height: 30)
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(active ? color : Theme.textTertiary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(subtitle)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 4)

                Circle()
                    .fill(active ? color : Theme.textTertiary.opacity(0.4))
                    .frame(width: 6.5, height: 6.5)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(minWidth: 196, maxWidth: 245)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(active ? color.opacity(0.35) : Theme.separator, lineWidth: 0.9)
            )
            .shadow(color: active ? color.opacity(0.12) : .clear, radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    private func flowCanvas(time: TimeInterval) -> some View {
        Canvas { ctx, size in
            let leftX = size.width * 0.24
            let midX = size.width * 0.50
            let rightX = size.width * 0.76

            let links: [(CGPoint, CGPoint, Color, Bool)] = [
                (CGPoint(x: leftX, y: size.height * 0.32), CGPoint(x: midX, y: size.height * 0.20), Theme.accent, apiUp),
                (CGPoint(x: leftX, y: size.height * 0.32), CGPoint(x: midX, y: size.height * 0.50), Theme.vizCyan, gwUp),
                (CGPoint(x: leftX, y: size.height * 0.68), CGPoint(x: midX, y: size.height * 0.20), Theme.vizPurple, apiUp),
                (CGPoint(x: midX, y: size.height * 0.20), CGPoint(x: rightX, y: size.height * 0.20), Theme.success, workerUp),
                (CGPoint(x: midX, y: size.height * 0.50), CGPoint(x: rightX, y: size.height * 0.20), Theme.vizCyan, gwUp),
                (CGPoint(x: midX, y: size.height * 0.80), CGPoint(x: rightX, y: size.height * 0.50), Theme.vizRose, workerUp),
                (CGPoint(x: midX, y: size.height * 0.80), CGPoint(x: rightX, y: size.height * 0.82), Theme.vizGreen, true)
            ]

            for (idx, link) in links.enumerated() {
                let (p1, p2, color, active) = link
                var path = Path()
                path.move(to: p1)
                let ctrl1 = CGPoint(x: (p1.x + p2.x) * 0.5, y: p1.y)
                let ctrl2 = CGPoint(x: (p1.x + p2.x) * 0.5, y: p2.y)
                path.addCurve(to: p2, control1: ctrl1, control2: ctrl2)

                ctx.stroke(
                    path,
                    with: .color(color.opacity(active ? 0.35 : 0.12)),
                    style: StrokeStyle(lineWidth: active ? 1.5 : 1.0, dash: active ? [] : [4, 4])
                )

                if active {
                    let phase = (time * 0.55 + Double(idx) * 0.19).truncatingRemainder(dividingBy: 1.0)
                    let t = CGFloat(phase)
                    let pt = cubicPoint(p0: p1, p1: ctrl1, p2: ctrl2, p3: p2, t: t)
                    let dotRect = CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(color))
                }
            }
        }
    }

    private func cubicPoint(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint, t: CGFloat) -> CGPoint {
        let u = 1 - t
        let tt = t * t
        let uu = u * u
        let uuu = uu * u
        let ttt = tt * t
        let x = uuu * p0.x + 3 * uu * t * p1.x + 3 * u * tt * p2.x + ttt * p3.x
        let y = uuu * p0.y + 3 * uu * t * p1.y + 3 * u * tt * p2.y + ttt * p3.y
        return CGPoint(x: x, y: y)
    }
}

// MARK: - Interactive Floating Bots Hub

private enum StudioBotPersona: String, CaseIterable, Identifiable {
    case nova, pulse, spark, arch

    var id: String { rawValue }

    var name: String {
        switch self {
        case .nova: return "Nova"
        case .pulse: return "Pulse"
        case .spark: return "Spark"
        case .arch: return "Arch"
        }
    }

    var role: String {
        switch self {
        case .nova: return "Studio Copilot"
        case .pulse: return "Memory Sentinel"
        case .spark: return "Creative Launcher"
        case .arch: return "Diagnostics Radar"
        }
    }

    var symbol: String {
        switch self {
        case .nova: return "sparkles"
        case .pulse: return "waveform.path.ecg"
        case .spark: return "wand.and.stars"
        case .arch: return "shield.lefthalf.filled"
        }
    }

    var gradient: [Color] {
        switch self {
        case .nova: return [Theme.accent, Theme.vizPurple]
        case .pulse: return [Theme.vizCyan, Theme.vizGreen]
        case .spark: return [Theme.vizRose, Theme.vizAmber]
        case .arch: return [Theme.vizBlue, Theme.vizCyan]
        }
    }
}

/// Expressive animated floating AI Studio bot orb + expandable multi-bot dock.
struct FloatingBotHub: View {
    @EnvironmentObject private var state: AppState
    @AppStorage("ai.studio.assistant.hidden") private var hidden = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var expanded = false
    @State private var activeBot: StudioBotPersona = .nova
    @State private var hovering = false
    @State private var floatOffset: CGFloat = 0
    @State private var blink = false

    var body: some View {
        if !hidden {
            VStack(alignment: .trailing, spacing: 10) {
                if expanded {
                    botPanel
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity),
                            removal: .scale(scale: 0.92, anchor: .bottomTrailing).combined(with: .opacity)
                        ))
                }

                // Floating animated bot orb
                HStack(spacing: 8) {
                    if !expanded && hovering {
                        Text("\(activeBot.name) · \(activeBot.role)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.surfaceRaised, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.cardHighlight, lineWidth: 0.75))
                            .shadow(color: Theme.cardShadow, radius: 8, y: 3)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82)) {
                            expanded.toggle()
                        }
                    } label: {
                        botOrb
                    }
                    .buttonStyle(.plain)
                    .onHover { over in
                        withAnimation(.easeOut(duration: 0.18)) { hovering = over }
                    }
                    .accessibilityLabel("AI Studio Floating Bot Hub")
                }
            }
            .padding(.trailing, 20)
            .padding(.bottom, 38)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                    floatOffset = -5
                }
            }
            .task {
                guard !reduceMotion else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 3_600_000_000)
                    withAnimation(.easeInOut(duration: 0.1)) { blink = true }
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    withAnimation(.easeInOut(duration: 0.12)) { blink = false }
                }
            }
        }
    }

    private var botOrb: some View {
        ZStack {
            // Outer breathing halo
            Circle()
                .stroke(
                    LinearGradient(colors: activeBot.gradient, startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 2
                )
                .frame(width: 52, height: 52)
                .opacity(hovering || expanded ? 0.85 : 0.35)
                .scaleEffect(hovering ? 1.09 : 1.0)

            // Main orb body
            Circle()
                .fill(
                    LinearGradient(
                        colors: activeBot.gradient,
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .frame(width: 44, height: 44)
                .overlay(
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: (activeBot.gradient.first ?? Theme.accent).opacity(0.45), radius: 12, y: 4)

            if expanded {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                // Expressive robot face
                VStack(spacing: 3) {
                    HStack(spacing: 6) {
                        Capsule()
                            .fill(.white)
                            .frame(width: 5.5, height: blink ? 1.5 : 7.5)
                        Capsule()
                            .fill(.white)
                            .frame(width: 5.5, height: blink ? 1.5 : 7.5)
                    }
                    Capsule()
                        .fill(.white.opacity(0.85))
                        .frame(width: 10, height: 2)
                }
            }

            // Live status indicator dot
            Circle()
                .fill(state.connection.isReady ? Theme.success : Theme.warning)
                .frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 1.8))
                .offset(x: 16, y: -16)
        }
        .offset(y: reduceMotion ? 0 : floatOffset)
    }

    private var botPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Bot selector tabs
            HStack(spacing: 6) {
                ForEach(StudioBotPersona.allCases) { bot in
                    let selected = activeBot == bot
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85)) {
                            activeBot = bot
                        }
                    } label: {
                        botTabLabel(bot: bot, selected: selected)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            Divider()

            // Bot content
            switch activeBot {
            case .nova:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nova · Studio Copilot")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Jump directly to your active workflows or launch a local model session.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        botAction("Chat", "bubble.left.fill", Theme.accent) { state.workspace = .chat; expanded = false }
                        botAction("Models", "cpu.fill", Theme.vizBlue) { state.workspace = .liveModels; expanded = false }
                        botAction("Compute", "cloud.fill", Theme.vizGreen) { state.workspace = .compute; expanded = false }
                        botAction("Training", "slider.horizontal.3", Theme.vizPurple) { state.workspace = .training; expanded = false }
                    }
                }

            case .pulse:
                let mem = state.status?.memory
                VStack(alignment: .leading, spacing: 8) {
                    Text("Pulse · System Sentinel")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 10) {
                        miniStat("Headroom", "\(mem?.freePct ?? 0)%", Theme.vizCyan)
                        miniStat("Loaded", "\(state.loadedModels.count)", Theme.success)
                        miniStat("Active", "\(state.activeJobs.count)", Theme.vizAmber)
                    }
                    HStack(spacing: 7) {
                        Button("Refresh") { Task { await state.refresh(full: true) } }
                            .buttonStyle(QuietButtonStyle())
                        Button("Unload Idle") { Task { await state.unloadAll() } }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(state.loadedModels.isEmpty)
                    }
                }

            case .spark:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Spark · Creative Studio")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Launch on-device image, speech, music, code, or knowledge studios.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        botAction("Images", "photo.artframe", Theme.vizBlue) { state.workspace = .images; expanded = false }
                        botAction("Voice", "waveform", Theme.vizCyan) { state.workspace = .voice; expanded = false }
                        botAction("Music", "music.note", Theme.vizRose) { state.workspace = .music; expanded = false }
                        botAction("Developer", "chevron.left.forwardslash.chevron.right", Theme.vizPurple) { state.workspace = .developer; expanded = false }
                    }
                }

            case .arch:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Arch · Diagnostics Radar")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 6) {
                        StatusPill(text: "API :17802", color: state.connection.isReady ? Theme.success : Theme.failure)
                        StatusPill(text: "GW :17817", color: state.gatewayOn ? Theme.vizCyan : Theme.textTertiary)
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        botAction("Performance", "speedometer", Theme.vizBlue) { state.workspace = .performance; expanded = false }
                        botAction("Security", "lock.shield.fill", Theme.vizGreen) { state.workspace = .security; expanded = false }
                    }
                }
            }

            Divider()

            HStack {
                Text("Loopback · Private")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Button("Hide bot") {
                    hidden = true
                    expanded = false
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .frame(width: 286)
        .background(
            LinearGradient(
                colors: [Theme.surfaceRaised, Theme.surface],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: activeBot.gradient.map { $0.opacity(0.45) },
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
        .shadow(color: Theme.cardShadow, radius: 18, y: 8)
    }

    @ViewBuilder
    private func botTabLabel(bot: StudioBotPersona, selected: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: bot.symbol)
                .font(.system(size: 10.5, weight: .semibold))
            Text(bot.name)
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .foregroundStyle(selected ? Color.white : Theme.textSecondary)
        .background {
            if selected {
                Capsule().fill(LinearGradient(colors: bot.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                Capsule().fill(Theme.surfaceSunken)
            }
        }
    }

    private func botAction(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(color.opacity(0.22), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
    }

    private func miniStat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Dual-Lane Job Pipeline Diagram

/// Compact visual pipeline banner for JobsView showing the Control Lane vs Main Lane.
struct DualLanePipelineDiagram: View {
    @EnvironmentObject private var state: AppState

    private var controlCount: Int {
        state.jobs.filter { ["model_load", "model_unload", "mode_set"].contains($0.capability ?? "") && !$0.isTerminal }.count
    }
    private var mainCount: Int {
        state.jobs.filter { !["model_load", "model_unload", "mode_set"].contains($0.capability ?? "") && !$0.isTerminal }.count
    }
    private var completedCount: Int {
        state.jobs.filter { $0.state == "COMPLETED" }.count
    }

    var body: some View {
        HStack(spacing: 12) {
            laneCard(
                title: "Control Lane",
                detail: "Load · Unload · Mode",
                badge: "\(controlCount) active",
                symbol: "bolt.shield.fill",
                color: Theme.vizCyan
            )
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
            laneCard(
                title: "Main Execution Lane",
                detail: "Chat · Image · Audio · RAG · Train",
                badge: "\(mainCount) active",
                symbol: "cpu.fill",
                color: Theme.vizPurple
            )
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
            laneCard(
                title: "SQLite Ledger & Receipts",
                detail: "Atomic transitions · 0600 artifacts",
                badge: "\(completedCount) done",
                symbol: "checkmark.seal.fill",
                color: Theme.success
            )
        }
    }

    private func laneCard(title: String, detail: String, badge: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.16))
                    .frame(width: 30, height: 30)
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(detail)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            StatusPill(text: badge, color: color)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(color.opacity(0.28), lineWidth: 0.8)
        )
    }
}
