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
            HStack(spacing: 0) {
                list
                    .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
                Divider()
                detailPane
                    .frame(minWidth: 280, idealWidth: 320, maxWidth: 420, maxHeight: .infinity)
                    .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.clear)
        .onChange(of: selected) { _, _ in Task { await loadDetail() } }
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                TextField("Search jobs by ID, capability, or model…", text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Theme.surfaceSunken.opacity(0.6))
            Divider()
            HStack(spacing: 8) {
                Text("JOB").frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                Text("CAPABILITY").frame(width: 78, alignment: .leading)
                Text("MODEL").frame(width: 108, alignment: .leading)
                Text("STATE").frame(width: 84, alignment: .trailing)
                Text("PEAK").frame(width: 52, alignment: .trailing)
            }
            .font(.system(size: 9.5, weight: .semibold)).tracking(0.5)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 14).padding(.vertical, 7)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filtered) { job in
                        let isSelected = (selected == job.id)
                        Button {
                            selected = job.id
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(job.id)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(job.createdAt ?? "")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                                Text(job.capability ?? "—").font(.system(size: 10.5))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                    .frame(width: 78, alignment: .leading)
                                Text(job.model ?? "—").font(.system(size: 10.5))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(width: 108, alignment: .leading)
                                Text(job.state ?? "")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Theme.stateColor(job.state))
                                    .lineLimit(1)
                                    .frame(width: 84, alignment: .trailing)
                                Text(job.peakMemoryMb.map { "\($0) MB" } ?? "—")
                                    .font(.system(size: 9.5)).monospacedDigit()
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                    .frame(width: 52, alignment: .trailing)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isSelected ? Theme.goldSoft : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().opacity(0.45)
                    }
                }
            }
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
