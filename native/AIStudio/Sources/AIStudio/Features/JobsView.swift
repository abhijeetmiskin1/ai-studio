import AppKit
import SwiftUI

struct JobsView: View {
    @EnvironmentObject private var state: AppState
    @State private var filter: String = "All"
    @State private var search = ""
    @State private var selected: Job.ID?
    @State private var detail: JobDetailEnvelope?
    @State private var confirmCancel = false

    private let states = ["All", "Active", "COMPLETED", "FAILED", "CANCELLED", "QUEUED",
                          "WAITING_FOR_MEMORY", "WAITING_FOR_LEASE", "INTERRUPTED"]

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceHeroHeader(
                title: "Jobs & Scheduler Queue",
                subtitle: "Real-time dual-lane execution, admission waits, cancellations & receipts",
                symbol: "list.bullet.rectangle.portrait.fill",
                colors: [Theme.vizAmber, Theme.vizPurple],
                badge: "\(filtered.count) jobs"
            ) {
                HStack(spacing: 8) {
                    Picker("", selection: $filter) {
                        ForEach(states, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(width: 160)
                    Button { Task { await state.refresh(full: true) } } label: {
                        Image(systemName: "arrow.clockwise")
                    }.buttonStyle(QuietButtonStyle())
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            DualLanePipelineDiagram()
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 6)
            Divider()
            HSplitView {
                list.frame(minWidth: 520)
                detailPane.frame(minWidth: 280, idealWidth: 340)
            }
        }
        .background(Color.clear)
        .searchable(text: $search, placement: .toolbar, prompt: "Search jobs")
        .onChange(of: selected) { _, _ in Task { await loadDetail() } }
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("JOB").frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
                Text("CAPABILITY").frame(width: 84, alignment: .leading)
                Text("MODEL").frame(width: 120, alignment: .leading)
                Text("STATE").frame(width: 96, alignment: .trailing)
                Text("PEAK").frame(width: 56, alignment: .trailing)
            }
            .font(.system(size: 9.5, weight: .semibold)).tracking(0.5)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 14).padding(.vertical, 7)
            Divider()
            List(selection: $selected) {
                ForEach(filtered) { job in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(job.id)
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(job.createdAt ?? "")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
                        Text(job.capability ?? "—").font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .frame(width: 84, alignment: .leading)
                        Text(job.model ?? "—").font(.system(size: 10.5))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(width: 120, alignment: .leading)
                        Text(job.state ?? "")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.stateColor(job.state))
                            .lineLimit(1)
                            .frame(width: 96, alignment: .trailing)
                        Text(job.peakMemoryMb.map { "\($0) MB" } ?? "—")
                            .font(.system(size: 9.5)).monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .frame(width: 56, alignment: .trailing)
                    }
                    .tag(job.id)
                }
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder private var detailPane: some View {
        if let job = detail?.job {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(job.id).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    HStack(spacing: 6) {
                        StatusPill(text: job.state ?? "—", color: Theme.stateColor(job.state))
                        if let attempts = job.attempts, attempts > 0 {
                            StatusPill(text: "attempts \(attempts)", color: Theme.textSecondary)
                        }
                    }
                    SectionCard(title: "Detail") {
                        row("Capability", job.capability ?? "—")
                        row("Model", job.model ?? "—")
                        row("Created", job.createdAt ?? "—")
                        row("Updated", job.updatedAt ?? "—")
                        row("Estimate", job.estMemoryMb.map { "\($0) MB" } ?? "—")
                        row("Peak", job.peakMemoryMb.map { "\($0) MB" } ?? "—")
                        if let reason = job.waitReason, !reason.isEmpty { row("Waiting", reason) }
                        if let next = job.nextAttemptAt { row("Next retry", next) }
                        if let err = job.error, !err.isEmpty { row("Error", err) }
                        if let out = job.outputPath, !out.isEmpty { row("Output", out) }
                    }
                    if let events = detail?.events, !events.isEmpty {
                        SectionCard(title: "Events") {
                            ForEach(events) { event in
                                HStack(alignment: .top, spacing: 6) {
                                    Text(event.at ?? "").font(.system(size: 9.5)).monospacedDigit()
                                        .foregroundStyle(Theme.textSecondary).frame(width: 130, alignment: .leading)
                                    Text(event.kind ?? "").font(.system(size: 10, weight: .medium))
                                        .frame(width: 110, alignment: .leading)
                                    Text(event.detail ?? "").font(.system(size: 10))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        if !job.isTerminal {
                            Button("Cancel Job") { confirmCancel = true }
                                .buttonStyle(QuietButtonStyle())
                        }
                        if let out = job.outputPath, !out.isEmpty {
                            Button("Reveal Output") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: out)])
                            }.buttonStyle(QuietButtonStyle())
                        }
                        Button("Copy Diagnostics") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(diagnostics(job), forType: .string)
                        }.buttonStyle(QuietButtonStyle())
                    }
                }
                .padding(16)
            }
            .background(Theme.surface)
            .confirmationDialog("Cancel \(job.id)?", isPresented: $confirmCancel) {
                Button("Cancel job", role: .destructive) { Task { await state.cancel(job) } }
                Button("Keep running", role: .cancel) {}
            } message: { Text("The worker stops its own child process and releases the lease.") }
        } else {
            EmptyState(symbol: "list.bullet.rectangle", title: "Select a job",
                       message: "Inspect state transitions, events, diagnostics and receipts.")
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                .frame(width: 88, alignment: .leading)
            Text(value).font(.system(size: 10.5)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func diagnostics(_ job: Job) -> String {
        """
        job: \(job.id)
        capability: \(job.capability ?? "—")
        model: \(job.model ?? "—")
        state: \(job.state ?? "—")
        created: \(job.createdAt ?? "—")
        error: \(job.error ?? "—")
        wait: \(job.waitReason ?? "—")
        output: \(job.outputPath ?? "—")
        """
    }

    private var filtered: [Job] {
        var items = state.jobs
        if filter == "Active" {
            items = items.filter { !$0.isTerminal }
        } else if filter != "All" {
            items = items.filter { $0.state == filter }
        }
        if !search.isEmpty {
            items = items.filter {
                ($0.id + " " + ($0.capability ?? "") + " " + ($0.model ?? ""))
                    .localizedCaseInsensitiveContains(search)
            }
        }
        return items
    }

    private func loadDetail() async {
        guard let selected else { detail = nil; return }
        detail = try? await APIClient.shared.job(selected)
    }
}
