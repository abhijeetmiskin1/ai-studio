import SwiftUI

// MARK: - Switchable Ambient Background Engine

/// GPU-composited switchable background supporting Galaxy, Aurora, Cosmic
/// Nebula, Deep Starfield, Cyber Grid, and Plain modes. Automatically freezes
/// motion when macOS Reduce Motion is enabled and pauses when inactive.
struct StudioAmbientBackground: View {
    var style: BackgroundVisualStyle

    var body: some View {
        Theme.background
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }

    private func canvasLayer(time: TimeInterval) -> some View {
        Canvas { ctx, size in
            switch style {
            case .galaxy:
                drawGalaxy(ctx: &ctx, size: size, time: time)
            case .aurora:
                drawAuroraOrbs(ctx: &ctx, size: size, time: time)
                drawGrid(ctx: &ctx, size: size)
            case .nebula:
                drawCosmicNebula(ctx: &ctx, size: size, time: time)
            case .starfield:
                drawDeepStarfield(ctx: &ctx, size: size, time: time)
            case .cyberGrid:
                drawCyberGrid(ctx: &ctx, size: size, time: time)
            case .plain:
                break
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Galaxy (Spiral Core + Nebula Arms + Twinkling Starfield)

    private func drawGalaxy(ctx: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let w = max(size.width, 1)
        let h = max(size.height, 1)
        let minDim = min(w, h)
        let dark = Theme.isDark
        let intensity: Double = dark ? 1.0 : 0.42

        // Deep space cosmic wash
        let baseGrad = Gradient(colors: [
            Color(hex: dark ? 0x090818 : 0xECEEFB).opacity(0.65 * intensity),
            Color(hex: dark ? 0x0D0A22 : 0xF3EFFB).opacity(0.42 * intensity),
            Theme.background.opacity(0.0)
        ])
        ctx.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(baseGrad, startPoint: .zero, endPoint: CGPoint(x: w, y: h))
        )

        // Galactic core positioned slightly upper-right for visual balance
        let core = CGPoint(x: w * 0.68, y: h * 0.34)
        let coreRadius = minDim * 0.62
        let coreGrad = Gradient(colors: [
            Color(hex: 0xFFE8B0).opacity(0.24 * intensity),
            Color(hex: 0x8B5CF6).opacity(0.20 * intensity),
            Color(hex: 0x3B82F6).opacity(0.11 * intensity),
            Color.clear
        ])
        ctx.fill(
            Path(ellipseIn: CGRect(x: core.x - coreRadius, y: core.y - coreRadius,
                                   width: coreRadius * 2, height: coreRadius * 2)),
            with: .radialGradient(coreGrad, center: core, startRadius: 4, endRadius: coreRadius)
        )

        // Two rotating logarithmic spiral arms made of soft nebula knots
        let baseRot = time * 0.035
        let armColors: [Color] = [
            Color(hex: 0xA78BFA),
            Color(hex: 0x38BDF8),
            Color(hex: 0xF472B6),
            Theme.accent
        ]
        for arm in 0..<2 {
            let armOffset = Double(arm) * Double.pi
            for step in 0..<26 {
                let frac = Double(step) / 25.0
                let angle = baseRot + armOffset + frac * 3.85
                let dist = minDim * (0.04 + 0.54 * pow(frac, 1.12))
                let sx = core.x + CGFloat(cos(angle) * dist * 1.18)
                let sy = core.y + CGFloat(sin(angle) * dist * 0.68)
                let blobR = CGFloat(minDim * (0.11 * (1.0 - frac * 0.55)))
                let color = armColors[(step + arm * 2) % armColors.count]
                    .opacity((0.12 - frac * 0.06) * intensity)
                let rect = CGRect(x: sx - blobR, y: sy - blobR, width: blobR * 2, height: blobR * 2)
                ctx.fill(
                    Path(ellipseIn: rect),
                    with: .radialGradient(
                        Gradient(colors: [color, color.opacity(0)]),
                        center: CGPoint(x: sx, y: sy),
                        startRadius: 1,
                        endRadius: blobR
                    )
                )
            }
        }

        // Secondary distant cyan/rose nebula cloud lower-left
        let cloudCenter = CGPoint(x: w * 0.20, y: h * 0.78)
        let cloudR = minDim * 0.48
        ctx.fill(
            Path(ellipseIn: CGRect(x: cloudCenter.x - cloudR, y: cloudCenter.y - cloudR,
                                   width: cloudR * 2, height: cloudR * 2)),
            with: .radialGradient(
                Gradient(colors: [
                    Color(hex: 0x06B6D4).opacity(0.16 * intensity),
                    Color(hex: 0xEC4899).opacity(0.08 * intensity),
                    Color.clear
                ]),
                center: cloudCenter,
                startRadius: 6,
                endRadius: cloudR
            )
        )

        // Deterministic twinkling starfield (110 stars)
        drawStars(ctx: &ctx, size: size, time: time, count: 110, driftSpeed: 1.4, intensity: intensity)
    }

    // MARK: Cosmic Nebula

    private func drawCosmicNebula(ctx: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let w = max(size.width, 1)
        let h = max(size.height, 1)
        let minDim = min(w, h)
        let intensity: Double = Theme.isDark ? 1.0 : 0.45

        let clouds: [(Double, Double, Double, Color)] = [
            (0.22 + 0.05 * sin(time * 0.14), 0.25 + 0.04 * cos(time * 0.11), 0.58, Color(hex: 0x7C3AED).opacity(0.24 * intensity)),
            (0.78 + 0.04 * cos(time * 0.12), 0.30 + 0.05 * sin(time * 0.15), 0.54, Color(hex: 0xEC4899).opacity(0.18 * intensity)),
            (0.55 + 0.06 * sin(time * 0.10 + 1.4), 0.74 + 0.05 * cos(time * 0.13), 0.62, Color(hex: 0x06B6D4).opacity(0.20 * intensity)),
            (0.18 + 0.04 * cos(time * 0.16 + 2.2), 0.80 + 0.04 * sin(time * 0.12), 0.46, Theme.accent.opacity(0.18 * intensity))
        ]
        for c in clouds {
            let center = CGPoint(x: w * c.0, y: h * c.1)
            let r = minDim * c.2
            let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            ctx.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(Gradient(colors: [c.3, c.3.opacity(0)]), center: center, startRadius: 6, endRadius: r)
            )
        }
        drawStars(ctx: &ctx, size: size, time: time, count: 75, driftSpeed: 0.9, intensity: intensity * 0.85)
    }

    // MARK: Deep Starfield + Constellations

    private func drawDeepStarfield(ctx: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let w = max(size.width, 1)
        let h = max(size.height, 1)
        let intensity: Double = Theme.isDark ? 1.0 : 0.45

        // Soft midnight zenith glow
        ctx.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .radialGradient(
                Gradient(colors: [Theme.vizBlue.opacity(0.14 * intensity), Color.clear]),
                center: CGPoint(x: w * 0.5, y: h * 0.25),
                startRadius: 10,
                endRadius: max(w, h) * 0.75
            )
        )

        drawStars(ctx: &ctx, size: size, time: time, count: 140, driftSpeed: 2.2, intensity: intensity)

        // Subtle constellation lines among first 14 anchor stars
        var points: [CGPoint] = []
        for i in 0..<14 {
            let sx = hash01(i * 19 + 3) * w
            let sy = hash01(i * 37 + 11) * h
            points.append(CGPoint(x: sx, y: sy))
        }
        var lines = Path()
        for i in 0..<points.count {
            for j in (i + 1)..<points.count {
                let dx = points[i].x - points[j].x
                let dy = points[i].y - points[j].y
                if hypot(dx, dy) < min(w, h) * 0.24 {
                    lines.move(to: points[i])
                    lines.addLine(to: points[j])
                }
            }
        }
        ctx.stroke(lines, with: .color(Theme.textPrimary.opacity(0.06 * intensity)), lineWidth: 0.6)
    }

    // MARK: Cyber Grid

    private func drawCyberGrid(ctx: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let w = max(size.width, 1)
        let h = max(size.height, 1)
        let dark = Theme.isDark
        let intensity: Double = dark ? 1.0 : 0.5

        let horizonY = h * 0.56
        // Horizon ambient glow
        let glowCenter = CGPoint(x: w * 0.5, y: horizonY)
        let glowR = max(w, h) * 0.55
        ctx.fill(
            Path(ellipseIn: CGRect(x: glowCenter.x - glowR, y: glowCenter.y - glowR * 0.5,
                                   width: glowR * 2, height: glowR)),
            with: .radialGradient(
                Gradient(colors: [
                    Theme.accent.opacity(0.18 * intensity),
                    Theme.vizCyan.opacity(0.11 * intensity),
                    Color.clear
                ]),
                center: glowCenter,
                startRadius: 8,
                endRadius: glowR
            )
        )

        // Perspective grid below horizon
        var grid = Path()
        let vanish = CGPoint(x: w * 0.5, y: horizonY)
        for i in -12...12 {
            let bottomX = w * 0.5 + CGFloat(i) * (w / 10.0)
            grid.move(to: vanish)
            grid.addLine(to: CGPoint(x: bottomX, y: h))
        }
        let scroll = (time * 0.16).truncatingRemainder(dividingBy: 1.0)
        for row in 0..<12 {
            let t = (Double(row) + scroll) / 12.0
            let y = horizonY + CGFloat(pow(t, 1.85)) * (h - horizonY)
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: w, y: y))
        }
        ctx.stroke(grid, with: .color(Theme.vizCyan.opacity((dark ? 0.12 : 0.09) * intensity)), lineWidth: 0.7)
        drawStars(ctx: &ctx, size: CGSize(width: w, height: horizonY), time: time, count: 45, driftSpeed: 0.5, intensity: intensity * 0.75)
    }

    // MARK: Shared Starfield & Aurora Helpers

    private func drawStars(
        ctx: inout GraphicsContext,
        size: CGSize,
        time: TimeInterval,
        count: Int,
        driftSpeed: Double,
        intensity: Double
    ) {
        let w = max(size.width, 1)
        let h = max(size.height, 1)
        let starPalette: [Color] = [
            Color.white,
            Color(hex: 0xE0F2FE),
            Color(hex: 0xFDE68A),
            Color(hex: 0xDDD6FE),
            Color(hex: 0xFBCFE8)
        ]
        for i in 0..<count {
            let baseX = hash01(i * 13 + 7) * w
            let baseY = hash01(i * 29 + 17) * h
            let speed = (0.3 + hash01(i * 41 + 5) * 0.9) * driftSpeed
            let x = (baseX + CGFloat(time * speed)).truncatingRemainder(dividingBy: w)
            let y = baseY
            let radius = CGFloat(0.75 + hash01(i * 53 + 23) * 1.45)
            let twinkle = 0.45 + 0.55 * sin(time * (1.1 + hash01(i * 71 + 19) * 2.2) + Double(i))
            let tint = Theme.isDark
                ? starPalette[i % starPalette.count]
                : Theme.vizPurple
            let alpha = (0.22 + 0.58 * twinkle) * intensity
            let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            ctx.fill(Path(ellipseIn: rect), with: .color(tint.opacity(alpha)))
        }
    }

    private func hash01(_ n: Int) -> Double {
        let v = sin(Double(n) * 12.9898 + 78.233) * 43758.5453
        return v - floor(v)
    }

    private func drawAuroraOrbs(ctx: inout GraphicsContext, size: CGSize, time: TimeInterval) {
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

/// Backwards-compatible alias for the Aurora ambient background.
struct AuroraAnimatedBackground: View {
    var body: some View {
        StudioAmbientBackground(style: .aurora)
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
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.brandGradient)
                    .frame(width: 44, height: 44)
                Image(systemName: "sparkles")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("AI Studio")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    StatusPill(
                        text: "v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0")",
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
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)

                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(connectionColor)
                            .frame(width: 7, height: 7)
                        Text(connectionText)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(connectionColor)
                    }

                    if let top = state.loadedModels.first {
                        StatusPill(text: top.id, color: Theme.vizCyan, symbol: "bolt.fill")
                    }
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Button {
                    state.workspace = .chat
                } label: {
                    Label("Start Chat", systemImage: "bubble.left.and.bubble.right.fill")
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
        .padding(18)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 0.8)
        )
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
                    .font(.system(size: 11.5, weight: .semibold))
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
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 0.8)
        )
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
                animatedProgress = progress
            }
        }
        .onChange(of: progress) { _, newValue in
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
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

    private var apiUp: Bool { state.connection.isReady }
    private var gwUp: Bool { state.gatewayOn }
    private var workerUp: Bool { state.status?.worker == true }
    private var musicUp: Bool { state.musicOn }
    private var loadedCount: Int { state.loadedModels.count }

    var body: some View {
        SectionCard(
            title: "Live System Architecture & Dataflow",
            subtitle: "Loopback-isolated topology"
        ) {
            ZStack {
                flowCanvas(time: 0)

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
                            title: state.optimizationEnabled ? "Native Optimized" : "Local MLX / GGUF",
                            subtitle: "\(loadedCount) Active · \(state.optimizationModeTitle)",
                            symbol: state.optimizationEnabled ? "square.stack.3d.up.fill" : "cpu.fill",
                            color: (state.optimizationEnabled && loadedCount > 0) ? Theme.vizAmber : (loadedCount > 0 ? Theme.success : Theme.textSecondary),
                            active: loadedCount > 0 || state.optimizationEnabled
                        ) { state.workspace = state.optimizationEnabled ? .optimizationEngine : .liveModels }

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
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(subtitle)
                        .font(.system(size: 11.5, design: .monospaced))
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

        }
        .buttonStyle(StudioPressButtonStyle(pressScale: 0.965, hoverScale: 1.018))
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
    @AppStorage("ai.studio.assistant.hidden") private var hidden = true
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
                }

                HStack(spacing: 8) {
                    Button {
                        expanded.toggle()
                    } label: {
                        botOrb
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("AI Studio Floating Bot Hub")
                }
            }
            .padding(.trailing, 20)
            .padding(.bottom, 38)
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
                        .font(.system(size: 12.5))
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
                        .font(.system(size: 12.5))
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
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Button("Hide bot") {
                    hidden = true
                    expanded = false
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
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
    }

    @ViewBuilder
    private func botTabLabel(bot: StudioBotPersona, selected: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: bot.symbol)
                .font(.system(size: 12, weight: .semibold))
            Text(bot.name)
                .font(.system(size: 12.5, weight: .semibold))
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
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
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
                .font(.system(size: 10.5, weight: .semibold))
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
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
            laneCard(
                title: "Main Execution Lane",
                detail: "Chat · Image · Audio · RAG · Train",
                badge: "\(mainCount) active",
                symbol: "cpu.fill",
                color: Theme.vizPurple
            )
            Image(systemName: "arrow.right")
                .font(.system(size: 12.5, weight: .bold))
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
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.16))
                    .frame(width: 28, height: 28)
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            StatusPill(text: badge, color: color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(color.opacity(0.28), lineWidth: 0.8)
        )
    }
}

/// Non-overlapping popover version of the AI Studio Quick Assistant docked in StatusBar.
struct BotHubPopoverContent: View {
    @EnvironmentObject private var state: AppState
    var dismiss: () -> Void
    @State private var activeBot: StudioBotPersona = .nova

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(StudioBotPersona.allCases) { bot in
                    let selected = activeBot == bot
                    Button {
                        activeBot = bot
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: bot.symbol).font(.system(size: 11.5, weight: .semibold))
                            Text(bot.name).font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .foregroundStyle(selected ? Color.white : Theme.textSecondary)
                        .background {
                            if selected {
                                Capsule().fill(LinearGradient(colors: bot.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                            } else {
                                Capsule().fill(Theme.surfaceSunken)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            Divider()
            switch activeBot {
            case .nova:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nova · Studio Copilot").font(.system(size: 13, weight: .semibold))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        actionTile("Chat", "bubble.left.fill", Theme.accent) { state.workspace = .chat; dismiss() }
                        actionTile("Models", "cpu.fill", Theme.vizBlue) { state.workspace = .liveModels; dismiss() }
                        actionTile("Compute", "cloud.fill", Theme.vizGreen) { state.workspace = .compute; dismiss() }
                        actionTile("Training", "slider.horizontal.3", Theme.vizPurple) { state.workspace = .training; dismiss() }
                    }
                }
            case .pulse:
                let mem = state.status?.memory
                VStack(alignment: .leading, spacing: 8) {
                    Text("Pulse · System Sentinel").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 8) {
                        statBox("Headroom", "\(mem?.freePct ?? 0)%", Theme.vizCyan)
                        statBox("Loaded", "\(state.loadedModels.count)", Theme.success)
                        statBox("Active", "\(state.activeJobs.count)", Theme.vizAmber)
                    }
                    HStack(spacing: 7) {
                        Button("Refresh") { Task { await state.refresh(full: true) } }.buttonStyle(QuietButtonStyle())
                        Button("Unload Idle") { Task { await state.unloadAll() } }.buttonStyle(QuietButtonStyle()).disabled(state.loadedModels.isEmpty)
                    }
                }
            case .spark:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Spark · Creative Studio").font(.system(size: 13, weight: .semibold))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        actionTile("Images", "photo.artframe", Theme.vizBlue) { state.workspace = .images; dismiss() }
                        actionTile("Voice", "waveform", Theme.vizCyan) { state.workspace = .voice; dismiss() }
                        actionTile("Music", "music.note", Theme.vizRose) { state.workspace = .music; dismiss() }
                        actionTile("Developer", "chevron.left.forwardslash.chevron.right", Theme.vizPurple) { state.workspace = .developer; dismiss() }
                    }
                }
            case .arch:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Arch · Diagnostics Radar").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 6) {
                        StatusPill(text: "API :17802", color: state.connection.isReady ? Theme.success : Theme.failure)
                        StatusPill(text: "GW :17817", color: state.gatewayOn ? Theme.vizCyan : Theme.textTertiary)
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        actionTile("Performance", "speedometer", Theme.vizBlue) { state.workspace = .performance; dismiss() }
                        actionTile("Security", "lock.shield.fill", Theme.vizGreen) { state.workspace = .security; dismiss() }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 296)
        .background(Theme.content)
    }

    private func actionTile(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(color)
                Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(color.opacity(0.22), lineWidth: 0.7))
        }
        .buttonStyle(StudioPressButtonStyle(pressScale: 0.96, hoverScale: 1.02))
    }

    private func statBox(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            Text(value).font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
