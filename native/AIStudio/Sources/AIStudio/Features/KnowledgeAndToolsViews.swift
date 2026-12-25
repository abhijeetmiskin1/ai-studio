import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct KnowledgeView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var ingestRunner = JobRunner()
    @StateObject private var queryRunner = JobRunner()
    @State private var collection = "studio"
    @State private var filePath = ""
    @State private var query = ""
    @State private var k = 5
    @State private var selectedModel = ""
    @State private var answer: String?
    @State private var citations: [(String, Int, String)] = []

    private var availableModels: [String] {
        var list: [String] = []
        for m in state.loadedModels where !list.contains(m.id) { list.append(m.id) }
        for m in state.magnitudeModels where !list.contains(m) { list.append(m) }
        for m in state.models where (m.type == nil || m.type == "llm") && !list.contains(m.id) { list.append(m.id) }
        return list.isEmpty ? ["qwen3.8-9b-distill"] : list
    }

    private var activeModel: String {
        if !selectedModel.isEmpty && availableModels.contains(selectedModel) {
            return selectedModel
        }
        if let loaded = state.loadedModels.first?.id, availableModels.contains(loaded) {
            return loaded
        }
        if let opt = state.magnitudeModels.first, availableModels.contains(opt) {
            return opt
        }
        for preferred in ["lfm3-1.7b", "qwen3.8-9b-distill"] where availableModels.contains(preferred) {
            return preferred
        }
        return availableModels.first ?? "qwen3.8-9b-distill"
    }

    private func submitQuery() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !queryRunner.isRunning else { return }
        let payload = RAGPayload(query: trimmed, path: nil, collection: collection, k: k, model: activeModel)
        Task {
            answer = nil; citations = []
            await queryRunner.submit(capability: "rag_answer", payload: payload)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Knowledge & Local RAG",
                    subtitle: "Hybrid FTS5 + binary float32 semantic retrieval with grounded citations",
                    symbol: "books.vertical.fill",
                    colors: [Theme.vizGreen, Theme.vizCyan],
                    badge: "Collection: \(collection)"
                )
                VisualPipelineStrip(
                    title: "Hybrid Retrieval Pipeline",
                    nodes: [
                        PipelineNodeItem(title: "Local Docs", subtitle: "PDF / MD / Code", symbol: "doc.text.fill", color: Theme.vizBlue),
                        PipelineNodeItem(title: "F32 Embed", subtitle: "Batched 32x Nomic", symbol: "square.grid.3x3.fill", color: Theme.vizCyan),
                        PipelineNodeItem(title: "Hybrid Rank", subtitle: "FTS5 + Cosine", symbol: "sparkle.magnifyingglass", color: Theme.vizGreen),
                        PipelineNodeItem(title: "Cited Answer", subtitle: "Grounded [n]", symbol: "checkmark.seal.fill", color: Theme.accent)
                    ]
                )

                SectionCard(title: "Add document", subtitle: "PDF, Markdown, text or source code under your home folder") {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Text("Collection")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                            TextField("studio", text: $collection)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 120)
                        }
                        Text(filePath.isEmpty ? "No file selected" : filePath.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                            .lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Choose file…") { chooseFile() }.buttonStyle(QuietButtonStyle())
                        Button("Index") {
                            let payload = RAGPayload(query: nil, path: filePath, collection: collection, k: nil, model: nil)
                            Task { await ingestRunner.submit(capability: "rag_ingest", payload: payload) }
                        }.buttonStyle(GoldButtonStyle())
                        .disabled(filePath.isEmpty || ingestRunner.isRunning)
                    }
                    JobStatusLine(runner: ingestRunner) { ingestRunner.cancel() }
                    Text("Credentials, keys and .env files are refused by the backend.")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }

                SectionCard(title: "Ask", subtitle: "Grounded answer with citations; reports when no source matches") {
                    HStack(spacing: 10) {
                        TextField("Ask a question about your indexed documents…", text: $query)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { submitQuery() }
                        Picker("", selection: Binding(get: { activeModel }, set: { selectedModel = $0 })) {
                            ForEach(availableModels, id: \.self) { Text($0).tag($0) }
                        }.labelsHidden().frame(maxWidth: 190)
                        Stepper("Sources \(k)", value: $k, in: 1...10).frame(width: 118)
                        Button("Ask") { submitQuery() }
                            .buttonStyle(GoldButtonStyle())
                            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || queryRunner.isRunning)
                    }
                    JobStatusLine(runner: queryRunner) { queryRunner.cancel() }
                    if let answer {
                        Text(answer).font(.system(size: 12)).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                        ForEach(Array(citations.enumerated()), id: \.offset) { _, cite in
                            HStack(alignment: .top, spacing: 6) {
                                Text("[\(cite.1)]").font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.gold)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(cite.0).font(.system(size: 10)).lineLimit(1)
                                    Text(cite.2).font(.system(size: 9.5))
                                        .foregroundStyle(Theme.textSecondary).lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
        .onChange(of: queryRunner.job?.state) { _, value in
            guard value == "COMPLETED", let text = queryRunner.outputText,
                  let data = text.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            answer = obj["answer"] as? String
            if let list = obj["citations"] as? [[String: Any]] {
                citations = list.compactMap { item in
                    guard let path = item["path"] as? String,
                          let ordinal = item["ordinal"] as? Int else { return nil }
                    return (path, ordinal, item["snippet"] as? String ?? "")
                }
            }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .plainText, .sourceCode, .text, .json]
        panel.directoryURL = StudioPaths.dataRoot
        if panel.runModal() == .OK { filePath = panel.url?.path ?? "" }
    }
}

struct CalculatorView: View {
    @State private var op = "eval"
    @State private var expr = "17*23+9"
    @State private var extra = ""
    @State private var result = ""
    @State private var history: [(String, String)] = []
    @State private var working = false

    private let ops = ["eval", "convert", "base", "stats", "symbolic", "solve", "matrix", "verify"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Deterministic Calculator",
                    subtitle: "Exact symbolic, matrix, unit conversion & fraction engine on 127.0.0.1:17809",
                    symbol: "function",
                    colors: [Theme.vizAmber, Theme.accent],
                    badge: op.uppercased()
                )

                SectionCard {
                    HStack(spacing: 10) {
                        Picker("", selection: $op) {
                            ForEach(ops, id: \.self) { Text($0).tag($0) }
                        }.labelsHidden().frame(width: 130)
                        TextField(placeholder, text: $expr)
                            .textFieldStyle(.roundedBorder).font(.system(size: 13, design: .monospaced))
                            .onSubmit { if !working { compute() } }
                        Button("Compute") { compute() }
                            .buttonStyle(GoldButtonStyle()).disabled(working)
                    }
                    TextField("Extra JSON (optional), e.g. {\"to\":\"miles\"}", text: $extra)
                        .textFieldStyle(.roundedBorder).font(.system(size: 11))
                        .onSubmit { if !working { compute() } }
                    if !result.isEmpty {
                        Text(result).font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                    }
                    Text("Examples: 17*23+9 · 20% of 50 · 1/3+1/6 · 5 km to miles · 72 F to C")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }

                if !history.isEmpty {
                    SectionCard(title: "History") {
                        ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                            HStack {
                                Text(entry.0).font(.system(size: 10.5, design: .monospaced))
                                Spacer()
                                Text(entry.1).font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(Theme.gold)
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(entry.1, forType: .string)
                                } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color.clear)
    }

    private var placeholder: String {
        switch op {
        case "convert": return "5 km to miles"
        case "base": return "48879"
        case "stats": return "1,2,3,4"
        case "symbolic": return "sin(x)**2+cos(x)**2"
        case "solve": return "2*x+3=7"
        case "matrix": return "[[1,2],[3,4]]"
        case "verify": return "17*23+9=400"
        default: return "17*23+9"
        }
    }

    private func compute() {
        working = true
        Task {
            defer { working = false }
            var request = CalcRequest(op: op, expr: expr)
            if op == "stats" {
                request.values = expr.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            }
            if op == "base" {
                request.value = expr
                request.from_base = 10
                request.to_base = 16
            }
            if op == "verify" {
                let parts = expr.split(separator: "=", maxSplits: 1).map(String.init)
                request.expr = parts.first
                request.claimed = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            }
            if op == "matrix" {
                if let data = expr.data(using: .utf8),
                   let rows = try? JSONDecoder().decode([[Double]].self, from: data) {
                    request.a = rows
                    request.expr = nil
                }
                if !extra.isEmpty, let data = extra.data(using: .utf8),
                   let rows = try? JSONDecoder().decode([[Double]].self, from: data) {
                    request.b = rows
                }
            }
            if !extra.isEmpty, let data = extra.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let to = obj["to"] as? String { request.to = to }
                if let from = obj["from"] as? String { request.from = from }
                if let symbol = obj["symbol"] as? String { request.symbol = symbol }
                if let action = obj["action"] as? String { request.action = action }
                if let rate = obj["to_base"] as? Int { request.to_base = rate }
            }
            do {
                let response = try await {
                    do {
                        return try await APIClient.shared.calc(request)
                    } catch {
                        let msg = error.localizedDescription.lowercased()
                        if msg.contains("calc service unavailable") || msg.contains("503") {
                            result = "Starting calculator service…"
                            if await ServiceManager.shared.startCalc() {
                                return try await APIClient.shared.calc(request)
                            }
                        }
                        throw error
                    }
                }()
                if let error = response.error {
                    result = "Error: \(error)"
                } else if let value = response.result {
                    let text = calcText(value)
                    result = text
                    history.insert((expr, text), at: 0)
                    if history.count > 20 { history.removeLast() }
                } else if let match = response.match {
                    result = match ? "verified: \(response.computed ?? "")" : "mismatch"
                } else {
                    result = "No result"
                }
            } catch {
                result = error.localizedDescription
            }
        }
    }

    private func calcText(_ value: JSONValue) -> String {
        switch value {
        case .string(let s): return s
        case .number(let n):
            return n.rounded() == n ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        case .null: return "—"
        case .array, .object:
            if let data = try? JSONEncoder().encode(value),
               let text = String(data: data, encoding: .utf8) { return text }
            return "—"
        }
    }
}

struct DeveloperView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var runner = JobRunner()
    @State private var task = "Implement an LRUCache class in Python with O(1) get and put. Standard library only."
    @State private var model = "qwen3.8-9b-distill"
    @State private var tests = StudioPaths.testsRoot.appendingPathComponent("codegen_lru_tests.py").path
    @State private var rounds = 2
    @State private var report: [String: Any]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                WorkspaceHeroHeader(
                    title: "Developer & Verified Codegen",
                    subtitle: "Generate → AST static review → restricted sandbox execution → targeted repair",
                    symbol: "chevron.left.forwardslash.chevron.right",
                    colors: [Theme.vizPurple, Theme.vizBlue],
                    badge: "\(rounds) rounds"
                )
                VisualPipelineStrip(
                    title: "Code Verification Loop",
                    nodes: [
                        PipelineNodeItem(title: "Generate", subtitle: model, symbol: "sparkles", color: Theme.vizPurple),
                        PipelineNodeItem(title: "Static AST", subtitle: "Import & O(1) audit", symbol: "checkmark.shield.fill", color: Theme.vizBlue),
                        PipelineNodeItem(title: "Sandbox Run", subtitle: "No net / no home", symbol: "lock.laptopcomputer", color: Theme.vizCyan),
                        PipelineNodeItem(title: "Auto-Repair", subtitle: "Up to \(rounds)x", symbol: "wrench.and.screwdriver.fill", color: Theme.success)
                    ]
                )

                SectionModelDownloadCard(category: .coding) {
                    Task { await state.refresh(full: true) }
                }

                SectionCard {
                    TextEditor(text: $task).font(.system(size: 12)).frame(height: 70)
                        .scrollContentBackground(.hidden).padding(7)
                        .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.separator))
                    HStack(spacing: 12) {
                        let llmIDs: [String] = {
                            let ids = state.models.filter { $0.type == nil || $0.type == "llm" }.map(\.id)
                            return ids.contains(model) ? ids : [model] + ids
                        }()
                        Picker("Model", selection: $model) {
                            ForEach(llmIDs, id: \.self) { id in
                                Text(id).tag(id)
                            }
                        }.frame(maxWidth: 240)
                        Stepper("Rounds \(rounds)", value: $rounds, in: 1...3)
                        Button("Choose tests…") { chooseTests() }.buttonStyle(QuietButtonStyle())
                        Spacer()
                        Button("Run") {
                            let payload = CodegenPayload(task: task, tests: tests, rounds: rounds)
                            Task { await runner.submit(capability: "codegen", model: model, payload: payload) }
                        }.buttonStyle(GoldButtonStyle()).disabled(runner.isRunning)
                    }
                    Text(tests.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    JobStatusLine(runner: runner) { runner.cancel() }
                }

                if runner.job != nil {
                    SectionCard(title: "Stages") {
                        ForEach(["Generating", "Static review", "Restricted execution", "Verification", "Repair"], id: \.self) { stage in
                            HStack(spacing: 7) {
                                Circle().fill(Theme.stateColor(runner.job?.state)).frame(width: 5, height: 5)
                                Text(stage).font(.system(size: 10.5))
                                Spacer()
                            }
                        }
                        Text("Actual state: \(runner.job?.state ?? "—")")
                            .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                    }
                }
                if let report {
                    SectionCard(title: "Result") {
                        Text("passed: \(String(describing: report["passed"] ?? "—"))")
                            .font(.system(size: 11, weight: .medium))
                        if let staticInfo = report["static"] as? [String: Any],
                           let findings = staticInfo["findings"] as? [String] {
                            Text(findings.isEmpty ? "Static: no findings" : "Static: \(findings.joined(separator: "; "))")
                                .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                        }
                        if let runtime = report["runtime"] as? [String: Any] {
                            Text("Runtime: \(runtime["passed"] as? Bool == true ? "tests passed" : "tests failed")")
                                .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary)
                        }
                        if let code = report["code"] as? String {
                            Text(code).font(.system(size: 10, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.background, in: RoundedRectangle(cornerRadius: 7))
                            HStack {
                                Button("Copy code") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(code, forType: .string)
                                }.buttonStyle(QuietButtonStyle())
                                Button("Export…") { export(code) }.buttonStyle(QuietButtonStyle())
                                Spacer()
                            }
                        }
                    }
                }
                if let error = runner.error { ErrorBanner(message: error) }
            }
            .padding(20)
        }
        .background(Color.clear)
        .onAppear {
            if let loaded = state.loadedModels.first?.id ?? state.magnitudeModels.first,
               !state.loadedModels.contains(where: { $0.id == model }) {
                model = loaded
            }
        }
        .onChange(of: runner.job?.state) { _, _ in parseReport() }
        .onChange(of: runner.outputText) { _, _ in parseReport() }
    }

    private func parseReport() {
        guard runner.job?.state == "COMPLETED", let text = runner.outputText,
              let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        report = obj
    }

    private func chooseTests() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pythonScript, .plainText]
        panel.directoryURL = StudioPaths.testsRoot
        if panel.runModal() == .OK, let url = panel.url {
            if (url.path.hasPrefix(StudioPaths.dataRoot.path + "/") || url.path.hasPrefix(StudioPaths.resourcesRoot.path + "/")) { tests = url.path }
        }
    }

    private func export(_ code: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "generated.py"
        if panel.runModal() == .OK, let url = panel.url {
            try? code.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
