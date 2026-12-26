import SwiftUI

// MARK: - Unified Animated Workspace Hero Header

/// Signature animated hero header used across every AI Studio workspace tab.
/// Automatically pauses its Canvas wave animation when unfocused or when
/// macOS Reduce Motion is enabled.
struct WorkspaceHeroHeader<Trailing: View>: View {
    var title: String
    var subtitle: String
    var symbol: String
    var colors: [Color]
    var badge: String? = nil
    @ViewBuilder var trailing: Trailing

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    init(
        title: String,
        subtitle: String,
        symbol: String,
        colors: [Color],
        badge: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.colors = colors
        self.badge = badge
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 15) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: colors.count >= 2 ? [colors[0], colors[1]] : [colors.first ?? Theme.accent, (colors.first ?? Theme.accent).opacity(0.78)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 46, height: 46)
                    .shadow(color: (colors.first ?? Theme.accent).opacity(0.26), radius: 6, y: 2)

                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 9) {
                    Text(title)
                        .font(ThemeFont.pageTitle)
                        .foregroundStyle(Theme.textPrimary)
                    if let badge, !badge.isEmpty {
                        StatusPill(text: badge, color: colors.first ?? Theme.accent)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 13))
                    .lineSpacing(2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            trailing
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 0.8)
        )
        .shadow(color: Theme.cardShadow.opacity(0.18), radius: 8, y: 2)
    }
}

extension WorkspaceHeroHeader where Trailing == EmptyView {
    init(
        title: String,
        subtitle: String,
        symbol: String,
        colors: [Color],
        badge: String? = nil
    ) {
        self.init(title: title, subtitle: subtitle, symbol: symbol, colors: colors, badge: badge) {
            EmptyView()
        }
    }
}

// MARK: - Animated Visual Pipeline Strip Diagram

struct PipelineNodeItem: Identifiable {
    var id: String { title }
    let title: String
    let subtitle: String
    let symbol: String
    let color: Color
    var active: Bool = true
}

/// Horizontal animated pipeline diagram showing connected stages with live glowing chevrons.
struct VisualPipelineStrip: View {
    var title: String? = nil
    var nodes: [PipelineNodeItem]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title.uppercased())
                    .font(.system(size: 11.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 8) {
                ForEach(Array(nodes.enumerated()), id: \.element.id) { index, item in
                    stageBox(item)
                    if index < nodes.count - 1 {
                        animatedArrow(color: item.color, active: item.active)
                    }
                }
            }
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 0.8)
        )
    }

    private func stageBox(_ item: PipelineNodeItem) -> some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(item.color.opacity(item.active ? 0.14 : 0.07))
                    .frame(width: 28, height: 28)
                Image(systemName: item.symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(item.active ? item.color : Theme.textTertiary)
            }
            VStack(alignment: .leading, spacing: 1.5) {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(item.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(item.active ? item.color.opacity(0.28) : Theme.separator, lineWidth: 0.75)
        )
    }

    private func animatedArrow(color: Color, active: Bool) -> some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 11.5, weight: .bold))
            .foregroundStyle(active ? color.opacity(0.75) : Theme.textTertiary.opacity(0.5))
    }
}

// MARK: - Animated Audio Waveform Banner (Voice / Music / Transcription / Audio)

struct AnimatedWaveformStrip: View {
    var colors: [Color]
    var isActive: Bool = true
    var label: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        HStack(spacing: 12) {
            barsCanvas(time: 0)
                .frame(height: 28)

            Text(label)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder((colors.first ?? Theme.vizCyan).opacity(0.28), lineWidth: 0.8)
        )
    }

    private func barsCanvas(time: TimeInterval) -> some View {
        Canvas { ctx, size in
            let barCount = 36
            let gap: CGFloat = 3
            let barWidth = max(2, (size.width - gap * CGFloat(barCount - 1)) / CGFloat(barCount))
            let midY = size.height / 2
            for i in 0..<barCount {
                let norm = Double(i) / Double(barCount)
                let speed = isActive ? 3.2 : 0.8
                let raw = abs(sin(time * speed + norm * 7.5)) * 0.65 + abs(cos(time * (speed * 0.6) - norm * 4.2)) * 0.35
                let h = max(4, CGFloat(raw) * size.height * (isActive ? 0.92 : 0.38))
                let x = CGFloat(i) * (barWidth + gap)
                let rect = CGRect(x: x, y: midY - h / 2, width: barWidth, height: h)
                let color = i % 2 == 0 ? (colors.first ?? Theme.vizCyan) : (colors.last ?? Theme.vizPurple)
                ctx.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(color.opacity(0.85)))
            }
        }
    }
}

// MARK: - Memory & Model Allocation Bar Diagram

struct MemoryAllocationBar: View {
    var freePct: Int
    var admissionMb: Int
    var loadedCount: Int
    var totalCount: Int

    var body: some View {
        let freeFrac = max(0.05, min(1.0, Double(freePct) / 100.0))
        let usedFrac = max(0.05, 1.0 - freeFrac)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("RUNTIME MEMORY & MODEL DISTRIBUTION")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("\(loadedCount)/\(totalCount) resident · \(admissionMb) MB admission")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
            }
            GeometryReader { geo in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Theme.vizPurple)
                        .frame(width: max(12, geo.size.width * usedFrac))
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Theme.success)
                        .frame(width: max(12, geo.size.width * freeFrac))
                }
            }
            .frame(height: 10)
            HStack(spacing: 14) {
                legendDot("Active / Wired RAM (\(100 - freePct)%)", Theme.vizPurple)
                legendDot("Available Headroom (\(freePct)%)", Theme.success)
            }
        }
        .padding(13)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Theme.cardHighlight, lineWidth: 0.75)
        )
    }

    private func legendDot(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
        }
    }
}
