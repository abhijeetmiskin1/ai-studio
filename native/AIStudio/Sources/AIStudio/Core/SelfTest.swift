import AppKit
import Foundation

/// Headless verification used by `AIStudio --self-test`.
/// Prints one JSON object and exits; never launches UI or loads a model.
enum SelfTest {
    private struct Check: Encodable {
        let name: String
        let pass: Bool
        let detail: String
    }

    static func runAndExit() -> Never {
        if ProcessInfo.processInfo.arguments.contains("--smoke-chat") {
            smokeChat()
        }
        var checks: [Check] = []

        let token = TokenStore.token()
        checks.append(.init(name: "token_present", pass: (token?.isEmpty == false),
                            detail: token == nil ? "no token" : "token available"))

        let health = getJSON("http://127.0.0.1:17802/healthz", token: nil)
        checks.append(.init(name: "api_health", pass: health.status == 200,
                            detail: "http \(health.status)"))

        let status = getJSON("http://127.0.0.1:17802/api/status", token: token)
        var mode = "unknown"
        if let obj = status.json as? [String: Any],
           let st = obj["status"] as? [String: Any],
           let m = st["mode"] as? String { mode = m }
        checks.append(.init(name: "status_mode", pass: status.status == 200 && mode != "unknown",
                            detail: "mode=\(mode)"))

        let models = getJSON("http://127.0.0.1:17802/api/models", token: token)
        var modelCount = 0
        if let obj = models.json as? [String: Any],
           let list = obj["models"] as? [[String: Any]] { modelCount = list.count }
        checks.append(.init(name: "api_models", pass: modelCount >= 8,
                            detail: "\(modelCount) runtime models"))

        let registryURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio/reports/MODEL_REGISTRY.json")
        var registryCount = 0
        if let data = try? Data(contentsOf: registryURL),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = obj["models"] as? [[String: Any]] { registryCount = list.count }
        checks.append(.init(name: "registry_models", pass: registryCount >= 14,
                            detail: "\(registryCount) registry entries"))

        let computeTokenURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio/candidate/config/compute_token")
        let computeToken = (try? String(contentsOf: computeTokenURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let compute = getJSON("http://127.0.0.1:17810/api/compute/providers", token: computeToken)
        var computeCount = 0
        var computeDecodes = false
        if let object = compute.json,
           let data = try? JSONSerialization.data(withJSONObject: object),
           let envelope = try? JSONDecoder().decode(ComputeProvidersEnvelope.self, from: data) {
            computeCount = envelope.providers.count
            computeDecodes = !envelope.providers.isEmpty
        }
        checks.append(.init(name: "compute_provider_contract",
                            pass: compute.status == 200 && computeDecodes,
                            detail: "\(computeCount) providers decoded"))

        let profilesOK = ChatProfile.fast.model == "qwen3.8-9b-distill"
            && ChatProfile.freedom.model == "qwen3.5-9b-heretic"
            && ChatProfile.expert.model == "ternary-bonsai-2.5-27b"
            && ChatProfile.expert.contextLimit == 4096
            && ChatProfile.forModel(ChatProfile.freedom.model) == .freedom
        checks.append(.init(name: "chat_profiles", pass: profilesOK,
                            detail: "fast/freedom/expert model and context mapping"))
        checks.append(.init(name: "incomplete_phase",
                            pass: ChatPhase.incomplete.persistedStatus == "incomplete"
                                && !ChatPhase.incomplete.isActive,
                            detail: "truncated replies are non-active and persisted as incomplete"))

        let ordinary = ChatProfile.fast.outputBudget(text: "hi", planTokens: 1_000,
                                                     toolSchemaTokens: 0, modelContext: 8_192)
        let complex = ChatProfile.fast.outputBudget(text: "write " + String(repeating: "x", count: 600),
                                                     planTokens: 1_000, toolSchemaTokens: 0,
                                                     modelContext: 8_192)
        let constrained = ChatProfile.fast.outputBudget(text: "write a long answer",
                                                         planTokens: 7_900, toolSchemaTokens: 0,
                                                         modelContext: 8_192)
        let expert = ChatProfile.expert.outputBudget(text: "hello", planTokens: 1_000,
                                                      toolSchemaTokens: 0, modelContext: 4_096)
        let budgetsOK = ordinary == 512 && complex == 2_048 && expert == 1_024
            && constrained <= 256 && constrained >= 128
        checks.append(.init(name: "adaptive_budget", pass: budgetsOK,
                            detail: "ordinary=\(ordinary) complex=\(complex) constrained=\(constrained) expert=\(expert)"))

        let calc = postJSON("http://127.0.0.1:17802/api/calc",
                            body: ["op": "eval", "expr": "17*23+9"], token: token)
        var calcResult = ""
        if let obj = calc.json as? [String: Any], let r = obj["result"] as? String { calcResult = r }
        checks.append(.init(name: "calculator_exact", pass: calcResult == "400",
                            detail: "17*23+9=\(calcResult)"))

        let jobs = getJSON("http://127.0.0.1:17802/api/jobs", token: token)
        checks.append(.init(name: "jobs_reachable", pass: jobs.status == 200,
                            detail: "http \(jobs.status)"))

        let outputs = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("AppData/Ai studio/candidate/outputs")
        checks.append(.init(name: "outputs_directory", pass: FileManager.default.fileExists(atPath: outputs.path),
                            detail: outputs.path))

        let bundleID = Bundle.main.bundleIdentifier ?? "unbundled"
        checks.append(.init(name: "bundle_identifier", pass: bundleID == "com.abhijeet.aistudio.native",
                            detail: bundleID))

        let usage = getJSON("http://127.0.0.1:17802/api/usage/summary?from=1970-01-01T00:00:00Z&to=9999-12-31T23:59:59Z",
                            token: token)
        var usageRequests = 0
        var usageTokens = 0
        if let obj = usage.json as? [String: Any],
           let summary = obj["summary"] as? [String: Any] {
            usageRequests = summary["requests"] as? Int ?? 0
            usageTokens = summary["total_tokens"] as? Int ?? 0
        }
        checks.append(.init(name: "usage_ledger", pass: usage.status == 200,
                            detail: "\(usageRequests) events, \(usageTokens) runtime tokens"))

        let coverage = getJSON("http://127.0.0.1:17802/api/usage/coverage", token: token)
        var coverageEvents = 0
        var firstAt = ""
        if let obj = coverage.json as? [String: Any],
           let cov = obj["coverage"] as? [String: Any] {
            coverageEvents = cov["events"] as? Int ?? 0
            firstAt = cov["first_at"] as? String ?? ""
        }
        checks.append(.init(name: "usage_coverage", pass: coverage.status == 200,
                            detail: "\(coverageEvents) events since \(firstAt)"))

        let clients = getJSON("http://127.0.0.1:17802/api/clients", token: token)
        var clientCount = 0
        if let obj = clients.json as? [String: Any],
           let list = obj["clients"] as? [[String: Any]] { clientCount = list.count }
        checks.append(.init(name: "api_clients", pass: clients.status == 200,
                            detail: "\(clientCount) named clients"))

        checks.append(.init(name: "themes", pass: ThemePreset.allCases.count >= 4,
                            detail: "classic, silver, rgb, aurora"))

        let unknownTool = ChatToolRegistry.validate(callName: "run_shell", rawArguments: "{}",
                                                    allowed: ["calculator"])
        var unknownRejected = false
        if case .invalid = unknownTool { unknownRejected = true }
        checks.append(.init(name: "unknown_tool_rejected", pass: unknownRejected,
                            detail: "run_shell rejected"))

        let malformedTool = ChatToolRegistry.validate(callName: "calculator",
                                                      rawArguments: "{\"expression\":",
                                                      allowed: ["calculator"])
        var malformedRejected = false
        if case .invalid = malformedTool { malformedRejected = true }
        checks.append(.init(name: "malformed_tool_rejected", pass: malformedRejected,
                            detail: "truncated JSON rejected"))

        let validTool = ChatToolRegistry.validate(callName: "calculator",
                                                   rawArguments: "{\"expression\":\"17*23+9\"}",
                                                   allowed: ["calculator"])
        var validAccepted = false
        if case .valid = validTool { validAccepted = true }
        checks.append(.init(name: "calculator_schema", pass: validAccepted,
                            detail: "valid arguments accepted"))

        checks.append(.init(name: "tool_loop_bound",
                            pass: ChatToolRegistry.maxRounds == 4 && ChatToolRegistry.maxRepairs == 1,
                            detail: "4 rounds, 1 repair"))

        let bounded = MainActor.assumeIsolated { () -> Bool in
            var conversation = Conversation(title: "bounded", model: "qwen3.8-9b-distill")
            conversation.messages = (0..<200).map { index in
                StoredMessage(role: index % 2 == 0 ? "user" : "assistant",
                              content: String(repeating: "context ", count: 120))
            }
            guard let latest = conversation.messages.last else { return false }
            let plan = ChatContextAssembler.plan(conversation: conversation,
                                                currentUserMessageID: latest.id,
                                                modelContext: 4096,
                                                maxOutputTokens: 512)
            let latestKept = plan.messages.last?.content == latest.content
            return latestKept && plan.droppedMessages > 0 && plan.estimatedTokens <= 4096
        }
        checks.append(.init(name: "context_bounded", pass: bounded,
                            detail: "200 messages bounded, latest preserved"))

        let passed = checks.filter(\.pass).count
        let payload: [String: Any] = [
            "passed": passed,
            "total": checks.count,
            "checks": checks.map { ["name": $0.name, "pass": $0.pass, "detail": $0.detail] },
        ]
        emit(payload)
        exit(passed == checks.count ? 0 : 1)
    }

    // MARK: Synchronous helpers

    /// End-to-end chat through the same API path the UI uses: submit, poll, read output.
    private static func smokeChat() -> Never {
        let token = TokenStore.token()
        let submit = postJSON("http://127.0.0.1:17802/api/jobs", body: [
            "capability": "chat",
            "model": "qwen3.8-9b-distill",
            "payload": [
                "messages": [["role": "user", "content": "Reply with exactly: NATIVE_SMOKE_OK"]],
                "max_tokens": 48,
                "reasoning_effort": "none",
            ],
        ], token: token)
        guard let obj = submit.json as? [String: Any], let jobID = obj["id"] as? String else {
            print("{\"ok\":false,\"error\":\"submit failed\"}")
            exit(1)
        }
        var state = "QUEUED"
        var output = ""
        for _ in 0..<90 {
            let detail = getJSON("http://127.0.0.1:17802/api/jobs/\(jobID)", token: token)
            if let d = detail.json as? [String: Any],
               let job = d["job"] as? [String: Any],
               let s = job["state"] as? String {
                state = s
                if ["COMPLETED", "FAILED", "CANCELLED", "INTERRUPTED"].contains(s) { break }
            }
            Thread.sleep(forTimeInterval: 2)
        }
        if state == "COMPLETED" {
            let out = getJSON("http://127.0.0.1:17802/api/job-output/\(jobID)", token: token)
            if let d = out.json as? [String: Any],
               let choices = d["choices"] as? [[String: Any]],
               let message = choices.first?["message"] as? [String: Any],
               let content = message["content"] as? String {
                output = content
            }
        }
        let payload: [String: Any] = [
            "ok": state == "COMPLETED" && !output.isEmpty,
            "job": jobID,
            "state": state,
            "content": String(output.prefix(160)),
        ]
        emit(payload)
        exit(state == "COMPLETED" && !output.isEmpty ? 0 : 1)
    }

    private static func emit(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) else { return }
        var out = data
        out.append(0x0A)
        FileHandle.standardOutput.write(out)
    }

    private struct Response { var status: Int; var json: Any? }
    private final class ResponseBox: @unchecked Sendable {
        var status = 0
        var json: Any?
    }

    private static func getJSON(_ url: String, token: String?) -> Response {
        request(url: url, method: "GET", body: nil, token: token)
    }

    private static func postJSON(_ url: String, body: [String: Any], token: String?) -> Response {
        let data = try? JSONSerialization.data(withJSONObject: body)
        return request(url: url, method: "POST", body: data, token: token)
    }

    private static func request(url: String, method: String, body: Data?, token: String?) -> Response {
        guard let url = URL(string: url) else { return Response(status: 0, json: nil) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-Studio-Request")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = body
        let semaphore = DispatchSemaphore(value: 0)
        let box = ResponseBox()
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            box.status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if let data { box.json = try? JSONSerialization.jsonObject(with: data) }
            semaphore.signal()
        }.resume()
        _ = semaphore.wait(timeout: .now() + 10)
        return Response(status: box.status, json: box.json)
    }
}
