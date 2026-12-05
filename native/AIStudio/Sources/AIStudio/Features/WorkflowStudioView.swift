import AppKit
import SwiftUI

/// Workflow Studio — a catalogue of reusable AI workflow cards.
///
/// Each card describes a stage in an AI pipeline, the stages it depends on and
/// what it produces. Cards are declarative: nothing here is executed, queued or
/// measured, and every card carries an explicit "Not executed" state.
struct WorkflowStudioView: View {
    @State private var selection: WorkflowStage.ID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header

                SectionCard(
                    title: "Pipeline",
                    subtitle: "Five reusable stages. Select a card to inspect its contract."
                ) {
                    VStack(spacing: 10) {
                        ForEach(WorkflowStage.allCases) { stage in
                            WorkflowCard(
                                stage: stage,
                                isSelected: selection == stage.id
                            )
                            .onTapGesture { selection = stage.id }
                        }
                    }
                }

                if let stage = selectedStage {
                    SectionCard(title: "Contract", subtitle: stage.title) {
                        contract(for: stage)
                    }
                } else {
                    SectionCard(title: "Contract", subtitle: "No stage selected") {
                        Text("Select a workflow card above to read its inputs, outputs and dependencies.")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                Text("Workflow Studio documents a pipeline. It does not run any stage, and no card reports progress.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(Color.clear)
    }

    private var header: some View {
        VStack(spacing: 12) {
            WorkspaceHeroHeader(
                title: "Workflow Studio",
                subtitle: "Declarative multi-stage AI pipeline contracts from research to evaluation",
                symbol: "point.3.connected.trianglepath.dotted",
                colors: [Theme.vizGreen, Theme.vizBlue],
                badge: "5 stages"
            )
            VisualPipelineStrip(
                title: "End-to-End Stage Dependency Graph",
                nodes: WorkflowStage.allCases.map {
                    PipelineNodeItem(title: $0.title, subtitle: $0.produces, symbol: $0.symbol, color: $0.tint, active: selection == nil || selection == $0.id)
                }
            )
        }
    }

    @ViewBuilder private func contract(for stage: WorkflowStage) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            labeled("Inputs", stage.inputs.joined(separator: ", "))
            labeled("Outputs", stage.outputs.joined(separator: ", "))
            labeled("Produces", stage.produces)
            HStack(alignment: .top, spacing: 6) {
                Text("Depends on").font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 88, alignment: .leading)
                if stage.dependsOn.isEmpty {
                    Text("Nothing — this is the entry stage.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    HStack(spacing: 5) {
                        ForEach(stage.dependsOn, id: \.self) { dependency in
                            DependencyChip(title: dependency)
                        }
                    }
                }
            }
            HStack(alignment: .top, spacing: 6) {
                Text("State").font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 88, alignment: .leading)
                StatusPill(text: "Not executed", color: Theme.warning, symbol: "hand.raised")
            }
        }
    }

    private func labeled(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(label).font(.system(size: 10.5))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 88, alignment: .leading)
            Text(value).font(.system(size: 10.5))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var selectedStage: WorkflowStage? {
        WorkflowStage.allCases.first { $0.id == selection }
    }
}

// MARK: - Card

private struct WorkflowCard: View {
    let stage: WorkflowStage
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: stage.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(stage.tint)
                    .frame(width: 18)
                Text(stage.title).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                StatusPill(text: "Not executed", color: Theme.warning, symbol: "hand.raised")
            }

            Text(stage.summary)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 5) {
                Text("Depends on").font(.system(size: 9.5, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(Theme.textSecondary)
                if stage.dependsOn.isEmpty {
                    Text("—").font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ForEach(stage.dependsOn, id: \.self) { dependency in
                        DependencyChip(title: dependency)
                    }
                }
                Spacer()
                Text(stage.produces)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .background(
            (isSelected ? Theme.accentSoft : Theme.surface),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isSelected ? Theme.accent : Theme.separator, lineWidth: isSelected ? 1.2 : 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(stage.title), not executed")
        .accessibilityValue(stage.summary)
    }
}

// MARK: - Dependency chip

private struct DependencyChip: View {
    let title: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.turn.down.right").font(.system(size: 7.5, weight: .semibold))
            Text(title).font(.system(size: 9.5, weight: .medium)).lineLimit(1)
        }
        .padding(.horizontal, 6).padding(.vertical, 2.5)
        .foregroundStyle(Theme.textSecondary)
        .background(Theme.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 0.6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Depends on \(title)")
    }
}

// MARK: - Stage model

private enum WorkflowStage: String, CaseIterable, Identifiable, Hashable {
    case research
    case coding
    case dataset
    case training
    case evaluation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .research: return "Research"
        case .coding: return "Coding"
        case .dataset: return "Dataset"
        case .training: return "Training"
        case .evaluation: return "Evaluation"
        }
    }

    var symbol: String {
        switch self {
        case .research: return "magnifyingglass"
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .dataset: return "square.stack.3d.up"
        case .training: return "cpu"
        case .evaluation: return "checkmark.seal"
        }
    }

    var tint: Color {
        switch self {
        case .research: return Theme.vizBlue
        case .coding: return Theme.vizPurple
        case .dataset: return Theme.vizCyan
        case .training: return Theme.vizAmber
        case .evaluation: return Theme.vizGreen
        }
    }

    var summary: String {
        switch self {
        case .research:
            return "Gather sources and prior art; produce a written brief."
        case .coding:
            return "Turn the brief into a reproducible training or data script."
        case .dataset:
            return "Assemble, clean and hash the corpus the run will consume."
        case .training:
            return "Fine-tune a base model against the prepared dataset."
        case .evaluation:
            return "Score the resulting checkpoint against held-out data."
        }
    }

    var inputs: [String] {
        switch self {
        case .research: return ["question", "sources"]
        case .coding: return ["brief"]
        case .dataset: return ["brief", "raw files"]
        case .training: return ["dataset", "base model"]
        case .evaluation: return ["checkpoint", "eval split"]
        }
    }

    var outputs: [String] {
        switch self {
        case .research: return ["brief"]
        case .coding: return ["script", "config"]
        case .dataset: return ["dataset", "sha256"]
        case .training: return ["checkpoint", "adapter"]
        case .evaluation: return ["metrics", "report"]
        }
    }

    var produces: String {
        switch self {
        case .research: return "brief"
        case .coding: return "script"
        case .dataset: return "dataset"
        case .training: return "checkpoint"
        case .evaluation: return "metrics"
        }
    }

    var dependsOn: [String] {
        switch self {
        case .research: return []
        case .coding: return ["research"]
        case .dataset: return ["research"]
        case .training: return ["coding", "dataset"]
        case .evaluation: return ["training"]
        }
    }
}