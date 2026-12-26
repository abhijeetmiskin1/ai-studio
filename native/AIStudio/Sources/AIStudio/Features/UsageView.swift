import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

struct UsageView: View {
    private static let internalClients: Set<String> = ["Self-Test", "Test Agent", "Gateway Acceptance", "Internal"]
    @EnvironmentObject private var state: AppState

    enum RangePreset: String, CaseIterable, Identifiable {
        case today, yesterday, last7, last30, thisMonth, lastMonth, last90, lifetime, custom
        var id: String { rawValue }
        var title: String {
            switch self {
            case .today: return "Today"
            case .yesterday: return "Yesterday"
            case .last7: return "Last 7 days"
            case .last30: return "Last 30 days"
            case .thisMonth: return "This month"
            case .lastMonth: return "Last month"
            case .last90: return "Last 90 days"
            case .lifetime: return "Lifetime"
            case .custom: return "Custom…"
            }
        }
    }
    enum BucketChoice: String, CaseIterable, Identifiable {
        case auto, hour, day, week, month
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }
    enum ChartMode: String, CaseIterable, Identifiable {
        case requests, tokens, latency, models
        var id: String { rawValue }
        var title: String {
            switch self {
            case .requests: return "Requests"
            case .tokens: return "Tokens"
            case .latency: return "Latency"
            case .models: return "By model"
            }
        }
    }

    @State private var range: RangePreset = .last7
    @State private var customStart = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var customEnd = Date()
    @State private var bucket: BucketChoice = .auto
    @State private var chartMode: ChartMode = .requests
    @State private var modelFilter = ""
    @State private var clientFilter = ""
    @State private var capabilityFilter = ""

    @State private var summary: UsageSummary?
    @State private var previous: UsageSummary?
    @State private var points: [UsagePoint] = []
    @State private var models: [UsageModelRow] = []
    @State private var capabilities: [UsageCapabilityRow] = []
    @State private var events: [UsageEventRow] = []
    @State private var coverage: UsageCoverage?
    @State private var clients: [APIClientInfo] = []
    @State private var allModelNames: [String] = []
    @State private var loading = false
    @State private var error: String?
    @State private var exportError: String?
    @State private var eventDisplayLimit = 50

    private let capabilityOptions = ["chat", "chat_gateway", "codegen", "vision", "image", "image_edit",
                                     "tts", "stt", "audio_op", "music", "rag_ingest", "rag_query",
                                     "rag_answer", "calc", "model_load"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                controls
                if let error { ErrorBanner(message: error) { Task { await load() } } }
                if let exportError { ErrorBanner(message: exportError, retry: nil) }
                metrics
                chartCard
                HStack(alignment: .top, spacing: 14) {
                    modelTable
                    capabilityCard.frame(width: 300)
                }
                eventsCard
                coverageNote
            }
            .padding(18)
        }
        .background(Color.clear)
        .task { await loadClients() }
        .task(id: reloadKey) { await load() }
        .onChange(of: state.usageModelFilter) { _, value in
            if let value { modelFilter = value; state.usageModelFilter = nil }
        }
        .onChange(of: state.usageClientFilter) { _, value in
            if let value { clientFilter = value; state.usageClientFilter = nil }
        }
    }

    // MARK: Header and controls

    private var header: some View {
        WorkspaceHeroHeader(
            title: "Usage Analytics",
            subtitle: "Persistent local ledger · token accounting, latency percentiles & per-client attribution",
            symbol: "chart.bar.xaxis",
            colors: [Theme.vizBlue, Theme.vizPurple],
            badge: "\(summary?.requests ?? 0) requests"
        ) {
            HStack(spacing: 8) {
                if loading { ProgressView().controlSize(.small) }
                Menu {
                    Button("Export CSV…") { exportCSV() }
                    Button("Export JSON…") { exportJSON() }
                } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .disabled(events.isEmpty && summary == nil)
                Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Picker("Range", selection: $range) {
                    ForEach(RangePreset.allCases) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 150)
                if range == .custom {
                    DatePicker("", selection: $customStart, displayedComponents: [.date])
                        .labelsHidden().frame(width: 105)
                    Text("to").font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                    DatePicker("", selection: $customEnd, displayedComponents: [.date])
                        .labelsHidden().frame(width: 105)
                }
                Picker("Bucket", selection: $bucket) {
                    ForEach(BucketChoice.allCases) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 100)
                Spacer()
                Text("\(UsageFormat.localDay(fromISO)) → \(UsageFormat.localDay(toISO))")
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            HStack(spacing: 8) {
                Picker("Model", selection: $modelFilter) {
                    Text("All models").tag("")
                    ForEach(modelNames, id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width: 200)
                Picker("Client", selection: $clientFilter) {
                    Text("All clients").tag("")
                    ForEach(clientNames, id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width: 165)
                Picker("Capability", selection: $capabilityFilter) {
                    Text("All capabilities").tag("")
                    ForEach(capabilityOptions, id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width: 150)
                if !modelFilter.isEmpty || !clientFilter.isEmpty || !capabilityFilter.isEmpty {
                    Button("Clear filters") {
                        modelFilter = ""; clientFilter = ""; capabilityFilter = ""
                    }.buttonStyle(.borderless).font(.system(size: 13, weight: .medium))
                }
                Spacer()
            }
        }
    }

    // MARK: Metrics

    private var metrics: some View {
        let s = summary ?? UsageSummary()
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 10)], spacing: 10) {
            Metric(label: "Requests", value: "\(s.requests ?? 0)",
                   detail: deltaText(s.requests, previous?.requests, lowerIsBetter: false))
            Metric(label: "Completed", value: "\(s.completed ?? 0)",
                   detail: successDetail(s))
            Metric(label: "Failed", value: "\(s.failed ?? 0)",
                   detail: "\(s.cancelled ?? 0) cancelled",
                   tint: (s.failed ?? 0) > 0 ? Theme.failure : Theme.textPrimary)
            Metric(label: "Total tokens", value: UsageFormat.tokens(s.totalTokens),
                   detail: "\(UsageFormat.tokens(s.inputTokens)) in · \(UsageFormat.tokens(s.outputTokens)) out")
            Metric(label: "Reasoning", value: UsageFormat.tokens(s.reasoningTokens),
                   detail: "reported separately")
            Metric(label: "P50 latency", value: UsageFormat.ms(s.p50Ms), detail: "inference only")
            Metric(label: "P95 latency", value: UsageFormat.ms(s.p95Ms),
                   detail: deltaText(s.p95Ms, previous?.p95Ms, lowerIsBetter: true))
            Metric(label: "Throughput", value: UsageFormat.tps(s.avgTps),
                   detail: "mean across measured requests")
            Metric(label: "Inference", value: UsageFormat.duration(s.inferMs),
                   detail: "queue \(UsageFormat.duration(s.queueMs))")
            Metric(label: "Top model", value: shortModel(s.topModel), detail: s.topClient ?? "no client yet")
        }
    }

    // MARK: Chart

    private var chartCard: some View {
        SectionCard(title: "Trend", subtitle: "\(bucketLabel) buckets · \(points.count) points") {
            HStack {
                Picker("Chart", selection: $chartMode) {
                    ForEach(ChartMode.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 360)
                Spacer()
            }
            if points.isEmpty {
                Text("No events in this range.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                switch chartMode {
                case .requests:
                    Chart(points) { p in
                        BarMark(x: .value("Bucket", UsageFormat.bucketLabel(p.bucket)),
                                y: .value("Requests", p.requests ?? 0))
                        .foregroundStyle(Theme.gold.gradient)
                        .cornerRadius(2)
                        if let failed = p.failed, failed > 0 {
                            BarMark(x: .value("Bucket", UsageFormat.bucketLabel(p.bucket)),
                                    y: .value("Failed", failed))
                            .foregroundStyle(Theme.failure)
                        }
                    }
                    .frame(height: 190)
                    .chartYAxis { AxisMarks(position: .leading) }
                case .tokens:
                    Chart {
                        ForEach(points) { p in
                            LineMark(x: .value("Bucket", UsageFormat.bucketLabel(p.bucket)),
                                     y: .value("Tokens", p.inputTokens ?? 0))
                            .foregroundStyle(by: .value("Series", "Input"))
                            LineMark(x: .value("Bucket", UsageFormat.bucketLabel(p.bucket)),
                                     y: .value("Tokens", p.outputTokens ?? 0))
                            .foregroundStyle(by: .value("Series", "Output"))
                        }
                    }
                    .chartForegroundStyleScale(["Input": Theme.gold, "Output": Color(red: 0.30, green: 0.58, blue: 0.94)])
                    .frame(height: 190)
                case .latency:
                    Chart(points) { p in
                        LineMark(x: .value("Bucket", UsageFormat.bucketLabel(p.bucket)),
                                 y: .value("Milliseconds", p.avgMs ?? 0))
                        .foregroundStyle(Theme.gold)
                        AreaMark(x: .value("Bucket", UsageFormat.bucketLabel(p.bucket)),
                                 y: .value("Milliseconds", p.avgMs ?? 0))
                        .foregroundStyle(Theme.gold.opacity(0.10))
                    }
                    .frame(height: 190)
                case .models:
                    Chart(models.prefix(8)) { row in
                        BarMark(x: .value("Requests", row.requests ?? 0),
                                y: .value("Model", shortModel(row.model)))
                        .foregroundStyle(Theme.capabilityColor(capabilityFor(row.model)).gradient)
                    }
                    .frame(height: 190)
                }
            }
        }
    }

    // MARK: Tables

    private var modelTable: some View {
        SectionCard(title: "By model", subtitle: "click a row to filter") {
            if models.isEmpty {
                Text("No model activity in this range.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("MODEL").frame(maxWidth: .infinity, alignment: .leading)
                        Text("REQ").frame(width: 44, alignment: .trailing)
                        Text("IN").frame(width: 58, alignment: .trailing)
                        Text("OUT").frame(width: 58, alignment: .trailing)
                        Text("AVG").frame(width: 66, alignment: .trailing)
                        Text("TOK/S").frame(width: 62, alignment: .trailing)
                        Text("OK").frame(width: 46, alignment: .trailing)
                    }
                    .font(.system(size: 10.5, weight: .semibold)).tracking(0.4)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.bottom, 5)
                    .overlay(alignment: .bottom) { Divider() }
                    ForEach(models) { row in
                        Button {
                            modelFilter = row.model
                        } label: {
                            HStack {
                                Text(shortModel(row.model)).font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(row.requests ?? 0)").frame(width: 44, alignment: .trailing)
                                Text(UsageFormat.tokens(row.inputTokens)).frame(width: 58, alignment: .trailing)
                                Text(UsageFormat.tokens(row.outputTokens)).frame(width: 58, alignment: .trailing)
                                Text(UsageFormat.ms(row.avgMs)).frame(width: 66, alignment: .trailing)
                                Text(row.avgTps.map { String(format: "%.1f", $0) } ?? "—").frame(width: 62, alignment: .trailing)
                                Text(UsageFormat.percent(row.successRate)).frame(width: 46, alignment: .trailing)
                                    .foregroundStyle((row.successRate ?? 1) < 0.9 ? Theme.warning : Theme.textSecondary)
                            }
                            .font(.system(size: 12)).monospacedDigit()
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if row.id != models.last?.id { Divider() }
                    }
                }
            }
        }
    }

    private var capabilityCard: some View {
        SectionCard(title: "By capability") {
            if capabilities.isEmpty {
                Text("No capability activity.").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else {
                VStack(spacing: 7) {
                    ForEach(capabilities) { row in
                        HStack(spacing: 6) {
                            Circle().fill(Theme.capabilityColor(row.capability)).frame(width: 7, height: 7)
                            Button(row.capability) { capabilityFilter = row.capability }
                                .buttonStyle(.plain).font(.system(size: 12))
                            Spacer()
                            Text("\(row.requests ?? 0)").font(.system(size: 12, weight: .medium)).monospacedDigit()
                            Text(UsageFormat.duration(row.inferMs)).font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
        }
    }

    private var eventsCard: some View {
        let visibleEvents = Array(events.prefix(eventDisplayLimit))
        return SectionCard(
            title: "Requests",
            subtitle: events.count > visibleEvents.count
                ? "showing \(visibleEvents.count) of \(events.count) events in range (full set included in export)"
                : "most recent \(events.count) events in range"
        ) {
            if events.isEmpty {
                Text("No requests recorded.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else {
                LazyVStack(spacing: 0) {
                    HStack {
                        Text("WHEN").frame(width: 116, alignment: .leading)
                        Text("STATUS").frame(width: 74, alignment: .leading)
                        Text("CAPABILITY").frame(width: 88, alignment: .leading)
                        Text("MODEL").frame(maxWidth: .infinity, alignment: .leading)
                        Text("CLIENT").frame(width: 120, alignment: .leading)
                        Text("TOKENS").frame(width: 58, alignment: .trailing)
                        Text("INFER").frame(width: 58, alignment: .trailing)
                        Text("SOURCE").frame(width: 62, alignment: .trailing)
                    }
                    .font(.system(size: 10.5, weight: .semibold)).tracking(0.4)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.bottom, 5)
                    .overlay(alignment: .bottom) { Divider() }
                    .accessibilityHidden(true)
                    ForEach(visibleEvents) { event in
                        HStack {
                            Text(UsageFormat.localTimestamp(event.startedAt))
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                                .frame(width: 116, alignment: .leading)
                            StatusPill(text: event.status ?? "—", color: Theme.stateColor(event.status))
                                .frame(width: 74, alignment: .leading)
                            Text(event.capability ?? "—").font(.system(size: 11))
                                .frame(width: 88, alignment: .leading)
                            Text(shortModel(event.model)).font(.system(size: 11))
                                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(event.client ?? "—").font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary).lineLimit(1)
                                .frame(width: 120, alignment: .leading)
                            Text(UsageFormat.tokens(event.totalTokens)).font(.system(size: 11)).monospacedDigit()
                                .frame(width: 58, alignment: .trailing)
                            Text(UsageFormat.ms(event.inferMs)).font(.system(size: 11)).monospacedDigit()
                                .frame(width: 58, alignment: .trailing)
                            Text(event.measurement ?? "—").font(.system(size: 10.5))
                                .foregroundStyle(Theme.textSecondary)
                                .frame(width: 62, alignment: .trailing)
                        }
                        .padding(.vertical, 3)
                        .accessibilityElement(children: .combine)
                        if event.id != visibleEvents.last?.id { Divider() }
                    }
                    if events.count > visibleEvents.count {
                        Button("Show 50 more (\(events.count - visibleEvents.count) remaining)") {
                            eventDisplayLimit += 50
                        }
                        .buttonStyle(QuietButtonStyle())
                        .padding(.top, 8)
                    }
                }
            }
        }
    }

    private var coverageNote: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Coverage").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            Text(coverageText).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
            Text("Port 1234 calls made directly to LM Studio are not seen by this ledger. Managed gateway and Studio requests are attributed by client. Token counts marked “partial” come from jobs that did not report runtime usage; they are never estimated.")
                .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
        }
    }

    // MARK: Derived

    private var modelNames: [String] {
        allModelNames
    }
    private var clientNames: [String] {
        clients.map(\.name).sorted()
    }

    private var bucketLabel: String {
        bucket == .auto ? "automatic" : bucket.rawValue
    }

    private var coverageText: String {
        guard let coverage, (coverage.events ?? 0) > 0 else {
            return "No usage events recorded yet. Tracking begins with the first routed request."
        }
        return "Tracking start: \(UsageFormat.localDay(coverage.firstAt)) · \(coverage.events ?? 0) events · latest \(UsageFormat.localTimestamp(coverage.lastAt)). History before the ledger was backfilled from the job registry where output JSON contained runtime usage."
    }

    private var reloadKey: String {
        "\(range.rawValue)|\(customStart.timeIntervalSince1970)|\(customEnd.timeIntervalSince1970)|\(bucket.rawValue)|\(modelFilter)|\(clientFilter)|\(capabilityFilter)"
    }

    private var effectiveBucket: String {
        if bucket != .auto { return bucket.rawValue }
        switch range {
        case .today, .yesterday: return "hour"
        case .last90: return "week"
        case .lifetime: return "month"
        default: return "day"
        }
    }

    // MARK: Loading

    private func loadClients() async {
        clients = (try? await state.api.clients()) ?? []
        coverage = try? await state.api.usageCoverage()
        let names = (try? await state.api.usageModels([:])) ?? []
        allModelNames = Array(Set(names.map(\.model))).sorted()
    }

    private func load() async {
        loading = true
        defer { loading = false }
        let bounds = dateBounds()
        var query: [String: String] = ["from": iso(bounds.start), "to": iso(bounds.end)]
        if !modelFilter.isEmpty { query["model"] = modelFilter }
        if !clientFilter.isEmpty { query["client"] = clientFilter }
        if !capabilityFilter.isEmpty { query["capability"] = capabilityFilter }
        var prevQuery: [String: String] = ["from": iso(bounds.previousStart), "to": iso(bounds.start)]
        if !modelFilter.isEmpty { prevQuery["model"] = modelFilter }
        if !clientFilter.isEmpty { prevQuery["client"] = clientFilter }
        if !capabilityFilter.isEmpty { prevQuery["capability"] = capabilityFilter }
        var seriesQuery = query
        seriesQuery["bucket"] = effectiveBucket
        do {
            async let summaryTask = state.api.usageSummary(query)
            async let previousTask = state.api.usageSummary(prevQuery)
            async let pointsTask = state.api.usageSeries(seriesQuery)
            async let modelsTask = state.api.usageModels(query)
            async let capabilitiesTask = state.api.usageCapabilities(query)
            async let eventsTask = state.api.usageEvents(query.merging(["limit": "500"]) { a, _ in a })
            summary = try await summaryTask
            previous = try await previousTask
            points = try await pointsTask
            models = try await modelsTask
            capabilities = try await capabilitiesTask
            events = (try await eventsTask).filter { !Self.internalClients.contains($0.client ?? "") }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func dateBounds() -> (start: Date, end: Date, previousStart: Date) {
        let cal = Calendar.current
        let now = Date()
        func startOfDay(_ date: Date) -> Date { cal.startOfDay(for: date) }
        switch range {
        case .today:
            let start = startOfDay(now)
            return (start, now, cal.date(byAdding: .day, value: -1, to: start) ?? start)
        case .yesterday:
            let start = cal.date(byAdding: .day, value: -1, to: startOfDay(now)) ?? now
            return (start, startOfDay(now), cal.date(byAdding: .day, value: -2, to: startOfDay(now)) ?? start)
        case .last7:
            let start = cal.date(byAdding: .day, value: -6, to: startOfDay(now)) ?? now
            return (start, now, cal.date(byAdding: .day, value: -7, to: start) ?? start)
        case .last30:
            let start = cal.date(byAdding: .day, value: -29, to: startOfDay(now)) ?? now
            return (start, now, cal.date(byAdding: .day, value: -30, to: start) ?? start)
        case .thisMonth:
            let start = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
            return (start, now, cal.date(byAdding: .month, value: -1, to: start) ?? start)
        case .lastMonth:
            let thisStart = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
            let start = cal.date(byAdding: .month, value: -1, to: thisStart) ?? now
            return (start, thisStart, cal.date(byAdding: .month, value: -2, to: thisStart) ?? start)
        case .last90:
            let start = cal.date(byAdding: .day, value: -89, to: startOfDay(now)) ?? now
            return (start, now, cal.date(byAdding: .day, value: -90, to: start) ?? start)
        case .lifetime:
            let start = Date(timeIntervalSince1970: 0)
            return (start, now, start)
        case .custom:
            let start = startOfDay(customStart)
            let end = cal.date(byAdding: .day, value: 1, to: startOfDay(customEnd)) ?? customEnd
            let span = end.timeIntervalSince(start)
            return (start, end, start.addingTimeInterval(-span))
        }
    }

    private static let utcISOFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let exportStampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmm"
        return f
    }()

    private func iso(_ date: Date) -> String {
        Self.utcISOFormatter.string(from: date)
    }

    private var toISO: String { iso(dateBounds().end) }
    private var fromISO: String { iso(dateBounds().start) }

    // MARK: Presentation helpers

    private func shortModel(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "—" }
        if id.count <= 26 { return id }
        return String(id.prefix(12)) + "…" + String(id.suffix(10))
    }

    private func capabilityFor(_ model: String) -> String {
        if model.lowercased().contains("whisper") { return "stt" }
        if model.lowercased().contains("tts") || model.lowercased().contains("kokoro") { return "tts" }
        if model.lowercased().contains("ace-step") { return "music" }
        if model.lowercased().contains("z-image") || model.lowercased().contains("flux") { return "image" }
        return "chat"
    }

    private func successDetail(_ s: UsageSummary) -> String {
        let total = s.requests ?? 0
        guard total > 0 else { return "no requests" }
        let rate = Double(s.completed ?? 0) / Double(total)
        return String(format: "%.0f%% success", rate * 100)
    }

    private func deltaText(_ current: Int?, _ previousValue: Int?, lowerIsBetter: Bool) -> String {
        guard let current, let previousValue, previousValue > 0 else { return "no prior period" }
        let change = (Double(current) - Double(previousValue)) / Double(previousValue)
        if abs(change) < 0.01 { return "flat vs prior" }
        let pct = String(format: "%.0f%%", abs(change) * 100)
        let better = lowerIsBetter ? change < 0 : change > 0
        return "\(change > 0 ? "▲" : "▼") \(pct) \(better ? "better" : "worse") than prior"
    }

    // MARK: Export

    private struct ExportBundle: Codable {
        var exportedAt: String
        var range: String
        var from: String
        var to: String
        var filters: [String: String]
        var summary: UsageSummary?
        var models: [UsageModelRow]
        var capabilities: [UsageCapabilityRow]
        var events: [UsageEventRow]
        var coverage: UsageCoverage?
    }

    private func exportJSON() {
        let bundle = ExportBundle(exportedAt: iso(Date()), range: range.title, from: fromISO, to: toISO,
                                  filters: ["model": modelFilter, "client": clientFilter, "capability": capabilityFilter],
                                  summary: summary, models: models, capabilities: capabilities,
                                  events: events, coverage: coverage)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(bundle) else {
            exportError = "Could not encode usage export."; return
        }
        save(data: data, suggested: "ai-studio-usage-\(stamp()).json", type: .json)
    }

    private func exportCSV() {
        var lines = ["started_at,completed_at,capability,model,client,source,status,input_tokens,output_tokens,reasoning_tokens,total_tokens,ttft_ms,queue_ms,infer_ms,e2e_ms,tps,measurement,job_id"]
        for event in events {
            var fields: [String] = []
            fields.append(event.startedAt ?? "")
            fields.append(event.completedAt ?? "")
            fields.append(event.capability ?? "")
            fields.append(event.model ?? "")
            fields.append(event.client ?? "")
            fields.append(event.source ?? "")
            fields.append(event.status ?? "")
            fields.append(event.inputTokens.map(String.init) ?? "")
            fields.append(event.outputTokens.map(String.init) ?? "")
            fields.append(event.reasoningTokens.map(String.init) ?? "")
            fields.append(event.totalTokens.map(String.init) ?? "")
            fields.append(event.ttftMs.map(String.init) ?? "")
            fields.append(event.queueMs.map(String.init) ?? "")
            fields.append(event.inferMs.map(String.init) ?? "")
            fields.append(event.e2eMs.map(String.init) ?? "")
            if let tps = event.tps { fields.append(String(tps)) } else { fields.append("") }
            fields.append(event.measurement ?? "")
            fields.append(event.jobId ?? "")
            lines.append(fields.map(csvEscape).joined(separator: ","))
        }
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        save(data: data, suggested: "ai-studio-usage-\(stamp()).csv", type: .commaSeparatedText)
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func stamp() -> String {
        Self.exportStampFormatter.string(from: Date())
    }

    private func save(data: Data, suggested: String, type: UTType) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = suggested
        panel.canCreateDirectories = true
        panel.title = "Export usage"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            state.toast = "Exported \(url.lastPathComponent)"
            exportError = nil
        } catch {
            exportError = "Export failed: \(error.localizedDescription)"
        }
    }
}
