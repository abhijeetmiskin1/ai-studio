import AppKit
import SwiftUI

// MARK: - Provider state

/// Accurate, derived state for a single provider. The value is computed only
/// from registry facts (kind, verification, base URL, credential reference),
/// quota records, real test outcomes and completed jobs. It is never live
/// telemetry and never fabricates a connection.
enum ComputeProviderState: String, Hashable {
    case notConfigured
    case credentialsRequired
    case readyToTest
    case connecting
    case connected
    case manuallyLinked
    case verifiedRemoteExecution
    case disconnected
    case quotaExhausted
    case unsupportedConnection
    case error

    var label: String {
        switch self {
        case .notConfigured: return "Not configured"
        case .credentialsRequired: return "Credentials required"
        case .readyToTest: return "Ready to test"
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        case .manuallyLinked: return "Manually linked"
        case .verifiedRemoteExecution: return "Verified remote execution"
        case .disconnected: return "Disconnected"
        case .quotaExhausted: return "Quota exhausted"
        case .unsupportedConnection: return "Unsupported connection"
        case .error: return "Error"
        }
    }

    var symbol: String {
        switch self {
        case .notConfigured: return "minus.circle"
        case .credentialsRequired: return "key"
        case .readyToTest: return "bolt"
        case .connecting: return "arrow.triangle.2.circlepath"
        case .connected: return "checkmark.circle.fill"
        case .manuallyLinked: return "link"
        case .verifiedRemoteExecution: return "checkmark.seal.fill"
        case .disconnected: return "xmark.circle"
        case .quotaExhausted: return "gauge"
        case .unsupportedConnection: return "slash.circle"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .notConfigured, .unsupportedConnection: return Theme.textSecondary
        case .credentialsRequired, .quotaExhausted: return Theme.warning
        case .readyToTest: return Theme.info
        case .connecting: return Theme.accent
        case .connected, .verifiedRemoteExecution: return Theme.success
        case .manuallyLinked: return Theme.vizBlue
        case .disconnected, .error: return Theme.failure
        }
    }

    var allowsTest: Bool {
        switch self {
        case .notConfigured, .connecting: return false
        default: return true
        }
    }

    var allowsConfigure: Bool {
        switch self {
        case .notConfigured, .credentialsRequired, .readyToTest,
             .disconnected, .unsupportedConnection: return true
        default: return false
        }
    }

    var allowsExport: Bool {
        switch self {
        case .manuallyLinked, .connected, .verifiedRemoteExecution, .readyToTest: return true
        default: return false
        }
    }

    var allowsImport: Bool {
        switch self {
        case .manuallyLinked, .readyToTest, .disconnected: return true
        default: return false
        }
    }

    var allowsDisconnect: Bool {
        switch self {
        case .connected, .verifiedRemoteExecution, .readyToTest: return true
        default: return false
        }
    }

    /// Start/stop and SSH style connections are not driven by this candidate;
    /// those providers must be managed in the provider console.
    var prefersDashboard: Bool {
        switch self {
        case .manuallyLinked, .unsupportedConnection: return true
        default: return false
        }
    }

    static func resolve(provider: ComputeProvider,
                        nodes: [ComputeNode],
                        quota: ComputeQuota?,
                        testOK: Bool?,
                        isTesting: Bool,
                        hasCompletedRemoteJob: Bool,
                        hasTransportError: Bool) -> ComputeProviderState {
        if isTesting { return .connecting }
        if hasTransportError { return .error }

        if let q = quota, q.gpuHoursTotal > 0, q.gpuHoursUsed >= q.gpuHoursTotal {
            return .quotaExhausted
        }

        switch provider.kind.lowercased() {
        case "local":
            let available = nodes.contains { $0.status == "available" }
            if provider.verification == "verified" && available { return .connected }
            if provider.verification == "verified" { return .connected }
            return .notConfigured
        case "notebook":
            return .manuallyLinked
        case "ssh":
            return .unsupportedConnection
        case "hosted_api":
            guard let base = provider.baseURL, !base.isEmpty else { return .notConfigured }
            guard provider.credentialRef != nil else { return .credentialsRequired }
            if let testOK {
                if testOK { return hasCompletedRemoteJob ? .verifiedRemoteExecution : .connected }
                return .disconnected
            }
            return hasCompletedRemoteJob ? .verifiedRemoteExecution : .readyToTest
        default:
            return .error
        }
    }
}

// MARK: - View

/// Native Compute Fabric workspace. It is a client of the loopback compute
/// service: providers, admission, reservations, quota and artifacts stay owned
/// by the service. No remote shell or arbitrary model output is executed here.
struct ComputeFabricView: View {
    @State private var providers: [ComputeProvider] = []
    @State private var nodes: [ComputeNode] = []
    @State private var jobs: [ComputeJob] = []
    @State private var quota: [ComputeQuota] = []
    @State private var usage: [ComputeUsage] = []
    @State private var remoteInventory = ComputeInventory(nodes: [])

    @State private var selectedProvider = "local-mac"
    @State private var selectedNode = "local-mac-node"
    @State private var capability = "dataset"
    @State private var policy = "local_only"
    @State private var privacy = "local"
    @State private var payloadText = "{\"text\":\"AI Studio compute fabric\",\"operation\":\"wordcount\"}"

    @State private var busy = false
    @State private var testingProvider: String?
    @State private var error: String?
    @State private var note: String?
    @State private var testResults: [String: String] = [:]
    @State private var testOK: [String: Bool] = [:]
    @State private var transportError = false
    @State private var jobFilter: String?

    @State private var importTarget: String?
    @State private var importJobID = ""
    @State private var importState = "COMPLETED"
    @State private var importResultText = "{}"
    @State private var importError: String?
    @State private var showConnectionWizard = false
    @State private var showHostedChat = false
    @State private var showAddProvider = false
    @State private var showRemoteWizard = false
    @State private var showKaggle = false
    @State private var showColab = false
    @State private var simpleText = "AI Studio remote CPU test"
    @State private var simpleOperation = "wordcount"

    private let capabilities = ["dataset", "evaluation", "analysis", "resource_discovery"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let error {
                    ErrorBanner(message: error) { Task { await reload() } }
                }
                if note != nil {
                    noteBanner
                }
                metrics
                providersSection
                snapshotSection
                modelsSection
                HStack(alignment: .top, spacing: 14) {
                    composer
                    nodesSection
                }
                jobsSection
                HStack(alignment: .top, spacing: 14) {
                    quotaSection
                    usageSection
                }
                importSection
                Text("Provider state is derived from registry facts, quota records and real test outcomes only. Remote GPU/CPU notebooks are not connected in this candidate; a hosted job requires explicit external-data approval and no paid resource is started automatically.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(20)
        }
        .background(Color.clear)
        .task { await reload() }
        .sheet(isPresented: $showConnectionWizard) {
            ComputeConnectionWizard(probe: { request in
                try await ComputeClient.shared.modelscopeTest(request)
            })
        }
        .sheet(isPresented: $showHostedChat) { HostedChatView() }
        .sheet(isPresented: $showAddProvider) { AddProviderView() }
        .sheet(isPresented: $showRemoteWizard) { RemoteConnectionWizard() }
        .sheet(isPresented: $showKaggle) { KaggleComputeView() }
        .sheet(isPresented: $showColab) { ColabComputeView() }
    }

    private var header: some View {
        VStack(spacing: 12) {
            WorkspaceHeroHeader(
                title: "Compute Fabric",
                subtitle: "Local & authorized remote execution through one loopback service (:17810)",
                symbol: "cloud.fill",
                colors: [Theme.vizGreen, Theme.vizCyan],
                badge: "\(providers.count) providers"
            ) {
                HStack(spacing: 6) {
                    Button("Add Provider") { showAddProvider = true }.buttonStyle(QuietButtonStyle()).fixedSize(horizontal: true, vertical: false)
                    Button("Connect") { showRemoteWizard = true }.buttonStyle(QuietButtonStyle()).fixedSize(horizontal: true, vertical: false)
                    Button("Kaggle") { showKaggle = true }.buttonStyle(QuietButtonStyle()).fixedSize(horizontal: true, vertical: false)
                    Button("Colab") { showColab = true }.buttonStyle(GoldButtonStyle()).fixedSize(horizontal: true, vertical: false)
                    Button(busy ? "…" : "Refresh") { Task { await reload() } }
                        .buttonStyle(QuietButtonStyle())
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(busy)
                }
            }
            VisualPipelineStrip(
                title: "Hybrid Compute Routing Topology",
                nodes: [
                    PipelineNodeItem(title: "Local Mac", subtitle: "MLX & GGUF", symbol: "desktopcomputer", color: Theme.accent),
                    PipelineNodeItem(title: "Scheduler v4", subtitle: "Dry-run & Quota", symbol: "arrow.triangle.branch", color: Theme.vizCyan),
                    PipelineNodeItem(title: "Kaggle Batch", subtitle: "CPU / 2× T4", symbol: "server.rack", color: Theme.vizGreen),
                    PipelineNodeItem(title: "Colab CLI / MCP", subtitle: "Browser & VM", symbol: "bolt.horizontal.circle", color: Theme.vizPurple)
                ]
            )
        }
    }

    private var noteBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(Theme.info)
            Text(note ?? "")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Dismiss") { note = nil }
                .buttonStyle(.borderless)
                .font(.system(size: 12, weight: .medium))
        }
        .padding(9)
        .background(Theme.info.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.info.opacity(0.24)))
    }

    private var metrics: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            Metric(label: "Providers", value: "\(providers.count)",
                   detail: "\(providers.filter { $0.verification == "verified" }.count) verified")
            Metric(label: "Nodes", value: "\(nodes.count)",
                   detail: "\(nodes.filter { $0.status == "available" }.count) available")
            Metric(label: "Active jobs", value: "\(jobs.filter { !$0.isTerminal }.count)",
                   detail: "\(jobs.count) total")
            Metric(label: "GPU quota", value: quota.first.map { String(format: "%.1f h", $0.gpuHoursTotal - $0.gpuHoursUsed) } ?? "—",
                   detail: "Default estimate (unverified)")
        }
    }

    private var providersSection: some View {
        SectionCard(title: "Providers", subtitle: "One derived state per provider; credentials come from the environment or Keychain, never from prompts") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                ForEach(providers) { provider in
                    providerCard(provider)
                }
            }
        }
    }

    private func formatProviderKind(_ raw: String) -> String {
        switch raw.lowercased() {
        case "hosted_api": return "Hosted API"
        case "ssh": return "SSH"
        case "local": return "Local"
        case "notebook": return "Notebook"
        default: return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    @ViewBuilder private func providerCard(_ provider: ComputeProvider) -> some View {
        let resolvedState = state(for: provider)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(provider.displayName)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                StatusPill(text: resolvedState.label, color: resolvedState.tint, symbol: resolvedState.symbol)
            }
            Text(formatProviderKind(provider.kind))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            if let notes = provider.notes, !notes.isEmpty {
                Text(notes).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let result = testResults[provider.id] {
                Text(result).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            providerActions(provider, state: resolvedState)
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator))
    }

    @ViewBuilder private func providerActions(_ provider: ComputeProvider, state: ComputeProviderState) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
            if provider.baseURL != nil {
                Button { open(provider.baseURL) } label: { Text("Open Provider").frame(maxWidth: .infinity) }
                    .buttonStyle(QuietButtonStyle())
            }
            if state.allowsConfigure {
                Button { configure(provider) } label: { Text("Configure").frame(maxWidth: .infinity) }
                    .buttonStyle(QuietButtonStyle())
            }
            if state.allowsTest {
                Button { Task { await test(provider) } } label: {
                    Text(testingProvider == provider.id ? "Testing…" : "Test Connection").frame(maxWidth: .infinity)
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(testingProvider != nil)
            }
            if provider.kind == "hosted_api" {
                Button { showHostedChat = true } label: { Text("Hosted Chat").frame(maxWidth: .infinity) }
                    .buttonStyle(QuietButtonStyle())
            }
            if state.allowsExport {
                Button { Task { await exportNotebook(provider) } } label: { Text("Export Notebook").frame(maxWidth: .infinity) }
                    .buttonStyle(QuietButtonStyle())
            }
            if state.allowsImport {
                Button {
                    importTarget = provider.id
                    importJobID = ""
                    importResultText = "{}"
                    importError = nil
                } label: { Text("Import Results").frame(maxWidth: .infinity) }
                .buttonStyle(QuietButtonStyle())
            }
            Button { jobFilter = provider.id } label: { Text("View Jobs").frame(maxWidth: .infinity) }
                .buttonStyle(QuietButtonStyle())
            if hasActiveJob(provider) {
                Button { Task { await cancelLatest(provider) } } label: { Text("Cancel").frame(maxWidth: .infinity) }
                    .buttonStyle(QuietButtonStyle())
            }
            if state.allowsDisconnect {
                Button { disconnect(provider) } label: { Text("Disconnect").frame(maxWidth: .infinity) }
                    .buttonStyle(QuietButtonStyle())
            }
            if state.prefersDashboard || state == .unsupportedConnection {
                Button { open(provider.baseURL) } label: { Text("Provider Dashboard").frame(maxWidth: .infinity) }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    private var snapshotSection: some View {
        SectionCard(title: "Resource snapshot", subtitle: "Only imported or last-heartbeat measurements, with timestamp and stale status; nothing here is live") {
            if nodes.isEmpty {
                Text("No node measurements imported.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(nodes) { node in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(node.displayName).font(.system(size: 12.5, weight: .medium))
                            if isManual(node) {
                                StatusPill(text: "manually linked", color: Theme.vizBlue, symbol: "link")
                            }
                            Spacer()
                            heartbeatBadge(node)
                        }
                        measurementsLine(node)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    @ViewBuilder private func heartbeatBadge(_ node: ComputeNode) -> some View {
        if let hb = node.lastHeartbeat, let date = Self.parseISO(hb) {
            if node.verification == "owner_imported" {
            StatusPill(text: "imported snapshot \(Self.shortTime(date))",
                       color: Theme.vizBlue, symbol: "square.and.arrow.down")
        } else {
            let stale = Date().timeIntervalSince(date) > 90
            StatusPill(text: stale ? "stale · \(Self.shortTime(date))" : "heartbeat \(Self.shortTime(date))",
                       color: stale ? Theme.warning : Theme.success,
                       symbol: stale ? "clock.badge.exclamationmark" : "clock")
        }
        } else {
            StatusPill(text: "no heartbeat", color: Theme.textSecondary, symbol: "clock")
        }
    }

    private func measurementsLine(_ node: ComputeNode) -> some View {
        var parts: [String] = []
        if let os = node.os { parts.append(os) }
        if let arch = node.cpuArch { parts.append(arch) }
        if let count = node.cpuCount { parts.append("\(count) CPU") }
        if let ram = node.systemRamMb { parts.append(String(format: "%.1f GB RAM", Double(ram) / 1024)) }
        if let gpu = node.gpuName { parts.append(gpu) }
        if let vram = node.vramMb { parts.append("\(vram) MB VRAM") }
        if let storage = node.persistentStorage { parts.append(storage) }
        return Text(parts.isEmpty ? "No imported measurements" : parts.joined(separator: " · "))
            .font(.system(size: 11))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(2)
    }

    @ViewBuilder private var composer: some View {
        SectionCard(title: "Submit typed job", subtitle: "The service validates capability, node, policy and payload") {
            VStack(alignment: .leading, spacing: 9) {
                Picker("Provider", selection: $selectedProvider) {
                    ForEach(providers, id: \.id) { Text($0.displayName).tag($0.id) }
                }
                Picker("Node", selection: $selectedNode) {
                    ForEach(nodes.filter { $0.providerId == selectedProvider }, id: \.id) { node in
                        Text(node.displayName).tag(node.id)
                    }
                }
                Picker("Capability", selection: $capability) {
                    ForEach(capabilities, id: \.self) { Text($0).tag($0) }
                }
                Picker("Execution policy", selection: $policy) {
                    ForEach(["local_only", "prefer_local", "remote_gpu", "remote_cpu", "hosted_api", "auto"], id: \.self) {
                        Text($0.replacingOccurrences(of: "_", with: " ")).tag($0)
                    }
                }
                Picker("Privacy", selection: $privacy) {
                    ForEach(["local", "external-approved"], id: \.self) { Text($0).tag($0) }
                }
                if capability == "dataset" {
                    TextField("Input text", text: $simpleText)
                    Picker("Operation", selection: $simpleOperation) {
                        Text("wordcount").tag("wordcount")
                        Text("upper").tag("upper")
                        Text("reverse").tag("reverse")
                    }
                } else if capability == "evaluation" {
                    TextField("Expected JSON value", text: $simpleText)
                }
                DisclosureGroup("Advanced JSON payload") {
                    TextEditor(text: $payloadText)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 92)
                        .padding(6)
                        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 6))
                }
                .font(.system(size: 12))
                HStack(spacing: 8) {
                    Button(busy ? "Submitting…" : "Run") { Task { await submitSimple() } }
                        .buttonStyle(GoldButtonStyle())
                        .disabled(busy || providers.isEmpty || selectedNode.isEmpty)
                    Button("Advanced Submit") { Task { await submit() } }
                        .buttonStyle(QuietButtonStyle())
                        .disabled(busy || providers.isEmpty)
                    Button("Copy example") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(payloadText, forType: .string)
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
        }
    }

    private var nodesSection: some View {
        SectionCard(title: "Nodes", subtitle: "Only nodes registered by the service are shown") {
            if nodes.isEmpty {
                Text("No nodes registered.").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(nodes) { node in
                    HStack(spacing: 8) {
                        Circle().fill(node.status == "available" ? Theme.success : Theme.warning)
                            .frame(width: 6, height: 6)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(node.displayName).font(.system(size: 12.5, weight: .medium))
                            Text(node.gpuName.map { "\($0) · \(node.vramMb.map { "\($0) MB" } ?? "—")" }
                                     ?? (node.id.contains("gpu") ? "GPU requested · hardware unverified"
                                         : node.providerId.contains("hosted") ? "Hosted API service · no physical node"
                                         : "CPU node"))
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            if let version = node.workerVersion, !version.isEmpty {
                                Text("worker \(version) · \(node.instanceID ?? "identity unknown")")
                                    .font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
                            }
                        }
                        Spacer()
                        Text(node.verification).font(.system(size: 11))
                            .foregroundStyle(node.verification == "verified" ? Theme.success : Theme.warning)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private var modelsSection: some View {
        SectionCard(title: "Remote models", subtitle: "Inventory only. Nothing here is loaded, downloaded or claimed reachable.") {
            if remoteInventory.nodes.allSatisfy({ $0.models.isEmpty }) {
                Text("No remote models registered. Imported notebooks can report their model inventory later.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(remoteInventory.nodes, id: \.nodeId) { node in
                    if !node.models.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(node.nodeId) · \(node.runtime) · \(node.memoryClass)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                            ForEach(node.models) { model in
                                HStack(spacing: 6) {
                                    Text(model.id).font(.system(size: 12.5))
                                    Text(model.revision).font(.system(size: 11))
                                        .foregroundStyle(Theme.textSecondary)
                                    Spacer()
                                    StatusPill(text: "unverified", color: Theme.warning)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var jobsSection: some View {
        SectionCard(title: "Jobs", subtitle: "Reservation and cancellation are service-owned") {
            if let jobFilter {
                HStack(spacing: 6) {
                    StatusPill(text: "filtered: \(jobFilter)", color: Theme.info, symbol: "line.horizontal.3.decrease.circle")
                    Button("Show all") { self.jobFilter = nil }
                        .buttonStyle(.borderless)
                        .font(.system(size: 12, weight: .medium))
                }
            }
            if filteredJobs.isEmpty {
                Text("No compute jobs yet.").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(filteredJobs.prefix(20)) { job in
                    HStack(spacing: 8) {
                        Circle().fill(Theme.stateColor(job.state)).frame(width: 6, height: 6)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(job.id).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                            Text("\(job.capability) · \(job.providerId)")
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Text(job.state).font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.stateColor(job.state))
                        if !job.isTerminal {
                            Button("Cancel") { Task { await cancel(job) } }
                                .buttonStyle(QuietButtonStyle())
                        }
                        Button("Package") { Task { await copyPackage(job) } }
                            .buttonStyle(QuietButtonStyle())
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private var quotaSection: some View {
        SectionCard(title: "Quota", subtitle: "Manual values are unverified and never start paid resources") {
            if quota.isEmpty {
                Text("No quota record.").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(quota) { q in
                    HStack(spacing: 8) {
                        Text(q.providerId).font(.system(size: 12))
                        Spacer()
                        Text(String(format: "%.1f / %.1f h", q.gpuHoursUsed, q.gpuHoursTotal))
                            .font(.system(size: 12)).monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
    }

    private var usageSection: some View {
        SectionCard(title: "Usage", subtitle: "Completed and interrupted remote jobs") {
            if usage.isEmpty {
                Text("No remote usage recorded.").font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(usage.prefix(12)) { u in
                    HStack(spacing: 8) {
                        Text(u.capability).font(.system(size: 12))
                        Spacer()
                        Text(u.state).font(.system(size: 11))
                            .foregroundStyle(Theme.stateColor(u.state))
                    }
                }
            }
        }
    }

    @ViewBuilder private var importSection: some View {
        if importTarget != nil,
           let provider = providers.first(where: { $0.id == importTarget }) {
            SectionCard(title: "Import results", subtitle: "Record a result produced in \(provider.displayName); nothing is executed or started here") {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Job id", text: $importJobID)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                    Picker("State", selection: $importState) {
                        ForEach(["COMPLETED", "FAILED", "INCOMPLETE", "INTERRUPTED"], id: \.self) { Text($0).tag($0) }
                    }
                    Text("Result JSON").font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    TextEditor(text: $importResultText)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 70)
                        .padding(6)
                        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 6))
                    HStack(spacing: 8) {
                        Button("Import") { Task { await importResult() } }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(importJobID.isEmpty)
                        Button("Cancel") {
                            importTarget = nil
                            importJobID = ""
                            importResultText = "{}"
                            importError = nil
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                    if let importError {
                        Text(importError).font(.system(size: 11)).foregroundStyle(Theme.failure)
                    }
                }
            }
        }
    }

    // MARK: - Derived helpers

    private var filteredJobs: [ComputeJob] {
        guard let jobFilter else { return jobs }
        return jobs.filter { $0.providerId == jobFilter }
    }

    private func nodes(for providerID: String) -> [ComputeNode] {
        nodes.filter { $0.providerId == providerID }
    }

    private func quota(for providerID: String) -> ComputeQuota? {
        quota.first { $0.providerId == providerID }
    }

    private func hasActiveJob(_ provider: ComputeProvider) -> Bool {
        jobs.contains { $0.providerId == provider.id && !$0.isTerminal }
    }

    private func hasCompletedRemoteExecution(_ provider: ComputeProvider) -> Bool {
        guard provider.kind.lowercased() != "local" else { return false }
        return jobs.contains { $0.providerId == provider.id && $0.state == "COMPLETED" && $0.trust != "owner-imported" }
    }

    private func isManual(_ node: ComputeNode) -> Bool {
        guard let provider = providers.first(where: { $0.id == node.providerId }) else { return false }
        let kind = provider.kind.lowercased()
        return kind == "notebook" || kind == "ssh"
    }

    private func state(for provider: ComputeProvider) -> ComputeProviderState {
        ComputeProviderState.resolve(
            provider: provider,
            nodes: nodes(for: provider.id),
            quota: quota(for: provider.id),
            testOK: testOK[provider.id],
            isTesting: testingProvider == provider.id,
            hasCompletedRemoteJob: hasCompletedRemoteExecution(provider),
            hasTransportError: transportError)
    }

    // MARK: - Actions

    private func open(_ urlString: String?) {
        guard let urlString, let url = URL(string: urlString), url.scheme == "https" else {
            note = "No provider dashboard URL is configured. Open the provider console manually."
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func configure(_ provider: ComputeProvider) {
        if provider.kind == "hosted_api" && provider.baseURL != nil {
            showConnectionWizard = true
        } else if provider.baseURL != nil {
            open(provider.baseURL)
        } else {
            note = "Configure credentials in the provider console. Credentials are read from the environment or Keychain, never from prompts."
        }
    }

    private func disconnect(_ provider: ComputeProvider) {
        testOK[provider.id] = nil
        testResults[provider.id] = nil
        note = "Local test state cleared. Revoke or stop the remote resource in the provider dashboard; no remote action is performed here."
        if provider.kind.lowercased() != "local" {
            open(provider.baseURL)
        }
    }

    private func exportNotebook(_ provider: ComputeProvider) async {
        do {
            guard let job = jobs.first(where: { $0.providerId == provider.id }) else {
                note = "No job package to export for \(provider.displayName)."
                return
            }
            let package = try await ComputeClient.shared.package(job.id)
            let data = try JSONEncoder().encode(package)
            let dir = StudioPaths.outputsRoot.appendingPathComponent("compute")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("\(provider.id)-notebook.json")
            try data.write(to: file)
            if let text = String(data: data, encoding: .utf8) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            note = "Notebook package exported to \(file.path) and copied to the clipboard."
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func cancelLatest(_ provider: ComputeProvider) async {
        guard let job = jobs.first(where: { $0.providerId == provider.id && !$0.isTerminal }) else {
            note = "No active job to cancel for \(provider.displayName)."
            return
        }
        await cancel(job)
    }

    // MARK: - Networking

    @MainActor private func reload() async {
        busy = true
        defer { busy = false }
        do {
            async let p = ComputeClient.shared.providers()
            async let n = ComputeClient.shared.nodes()
            async let j = ComputeClient.shared.jobs()
            async let q = ComputeClient.shared.quota()
            async let u = ComputeClient.shared.usage()
            async let inv = ComputeClient.shared.remoteInventory()
            providers = try await p
            nodes = try await n
            jobs = try await j
            quota = try await q
            usage = try await u
            remoteInventory = try await inv
            transportError = false
            if !providers.contains(where: { $0.id == selectedProvider }), let first = providers.first {
                selectedProvider = first.id
            }
            let available = nodes.filter { $0.providerId == selectedProvider }
            if !available.contains(where: { $0.id == selectedNode }), let first = available.first {
                selectedNode = first.id
            }
            error = nil
        } catch {
            transportError = true
            self.error = error.localizedDescription
        }
    }

    @MainActor private func test(_ provider: ComputeProvider) async {
        testingProvider = provider.id
        defer { testingProvider = nil }
        do {
            let result = try await ComputeClient.shared.testProvider(provider.id)
            if result.ok {
                testOK[provider.id] = true
                testResults[provider.id] = result.status ?? "connected"
            } else {
                testOK[provider.id] = false
                testResults[provider.id] = result.error
                    ?? result.http.map { "HTTP \($0)" }
                    ?? "failed"
            }
        } catch {
            testOK[provider.id] = false
            testResults[provider.id] = "failed"
        }
    }

    @MainActor private func submitSimple() async {
        busy = true
        defer { busy = false }
        let payload: [String: JSONValue]
        switch capability {
        case "dataset":
            payload = ["text": .string(simpleText), "operation": .string(simpleOperation)]
        case "evaluation":
            payload = ["expected": .string(simpleText), "actual": .string(simpleText)]
        default:
            guard let data = payloadText.data(using: .utf8),
                  let parsed = try? JSONDecoder().decode([String: JSONValue].self, from: data) else {
                error = "Payload must be a JSON object."; return
            }
            payload = parsed
        }
        do {
            _ = try await ComputeClient.shared.submit(
                provider: selectedProvider, node: selectedNode,
                capability: capability, policy: policy, privacy: privacy,
                payload: payload)
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor private func submit() async {
        busy = true
        defer { busy = false }
        do {
            guard let data = payloadText.data(using: .utf8),
                  let payload = try? JSONDecoder().decode([String: JSONValue].self, from: data) else {
                error = "Payload must be a JSON object."
                return
            }
            _ = try await ComputeClient.shared.submit(
                provider: selectedProvider,
                node: selectedNode,
                capability: capability,
                policy: policy,
                privacy: privacy,
                payload: payload)
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor private func importResult() async {
        guard importTarget != nil else { return }
        do {
            let result: JSONValue? = {
                guard let data = importResultText.data(using: .utf8) else { return nil }
                return try? JSONDecoder().decode(JSONValue.self, from: data)
            }()
            let response = try await ComputeClient.shared.importResult(
                importJobID, state: importState, result: result)
            if response.ok {
                importTarget = nil
                importJobID = ""
                importResultText = "{}"
                importError = nil
                await reload()
            } else {
                importError = response.error ?? "Import failed."
            }
        } catch {
            importError = error.localizedDescription
        }
    }

    @MainActor private func cancel(_ job: ComputeJob) async {
        do {
            try await ComputeClient.shared.cancel(job.id)
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor private func copyPackage(_ job: ComputeJob) async {
        do {
            let package = try await ComputeClient.shared.package(job.id)
            let data = try JSONEncoder().encode(package)
            guard let text = String(data: data, encoding: .utf8) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Formatting

    @MainActor private static let isoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    @MainActor private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    @MainActor private static let mediumTime: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .medium
        return f
    }()

    @MainActor private static func parseISO(_ string: String) -> Date? {
        isoFraction.date(from: string) ?? isoPlain.date(from: string)
    }

    @MainActor private static func shortTime(_ date: Date) -> String {
        mediumTime.string(from: date)
    }
}

private extension ComputeJob {
    var isTerminal: Bool {
        ["COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"].contains(state)
    }
}