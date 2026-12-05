import Darwin
import Foundation

// MARK: - Request / result contract

/// One short chat request for the reviewed ModelScope adapter.
///
/// Only the *current* prompt travels. Transcript turns are deliberately absent
/// from this type so no caller can accidentally ship private history.
struct HostedChatRequest: Sendable, Equatable {
    var modelID: String
    var prompt: String
    var maxTokens: Int
    var streaming: Bool

    init(modelID: String, prompt: String, maxTokens: Int, streaming: Bool = false) {
        self.modelID = modelID
        self.prompt = prompt
        self.maxTokens = maxTokens
        self.streaming = streaming
    }
}

/// Token usage reported by the provider, when it reports any.
struct HostedChatUsage: Sendable, Equatable {
    var promptTokens: Int?
    var completionTokens: Int?
    var totalTokens: Int?

    /// Build from the adapter's decoded `usage` value. Returns nil when the
    /// provider sent nothing usable.
    init?(json: Any?) {
        guard let dict = json as? [String: Any] else { return nil }
        let prompt = (dict["prompt_tokens"] as? NSNumber)?.intValue
        let completion = (dict["completion_tokens"] as? NSNumber)?.intValue
        let total = (dict["total_tokens"] as? NSNumber)?.intValue
        guard prompt != nil || completion != nil || total != nil else { return nil }
        self.promptTokens = prompt
        self.completionTokens = completion
        self.totalTokens = total
    }

    var summary: String {
        var parts: [String] = []
        if let promptTokens { parts.append("prompt \(promptTokens)") }
        if let completionTokens { parts.append("completion \(completionTokens)") }
        if let totalTokens { parts.append("total \(totalTokens)") }
        return parts.joined(separator: " · ")
    }
}

/// The adapter's JSON, decoded. `error` is the provider's own message; the
/// token is never part of this value.
struct HostedChatResult: Sendable, Equatable {
    var ok: Bool
    var status: Int?
    var model: String?
    var usage: HostedChatUsage?
    var error: String?
    var answer: String?
    var streaming: Bool

    init(ok: Bool, status: Int? = nil, model: String? = nil,
         usage: HostedChatUsage? = nil, error: String? = nil,
         answer: String? = nil, streaming: Bool = false) {
        self.ok = ok
        self.status = status
        self.model = model
        self.usage = usage
        self.error = error
        self.answer = answer
        self.streaming = streaming
    }

    var usageSummary: String? { usage?.summary }
}

/// Validation, launch and decoding failures. None of these carry the token.
enum HostedChatError: LocalizedError, Sendable {
    case notConfigured
    case invalidModelID
    case emptyPrompt
    case promptTooLong
    case invalidMaxTokens
    case adapterUnavailable
    case launchFailed(String)
    case invalidOutput(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "No ModelScope token is stored in the Keychain. Save one from Compute → ModelScope Hosted Inference → Configure first."
        case .invalidModelID:
            return "The model id is not valid. Use letters, digits, dot, underscore, slash or hyphen (1–120 characters)."
        case .emptyPrompt:
            return "Enter a prompt before sending."
        case .promptTooLong:
            return "The prompt is too long for one short hosted request."
        case .invalidMaxTokens:
            return "Max tokens must be a whole number in the supported range."
        case .adapterUnavailable:
            return "The reviewed ModelScope adapter script is missing or unreadable."
        case .launchFailed(let detail):
            return detail.isEmpty ? "The adapter could not be started." : detail
        case .invalidOutput(let detail):
            return detail.isEmpty ? "The adapter returned an unreadable response." : detail
        }
    }
}

// MARK: - Client

/// Runs the reviewed `scripts/modelscope_adapter.py` in a child process.
///
/// Invariants
/// ----------
/// * The token comes from `ComputeCredentials` (Keychain) only. It is written
///   to a uniquely named `0600` file that is deleted immediately after the run,
///   and it is never logged, returned or placed in an error.
/// * The adapter path and the Python interpreter are fixed; the adapter is run
///   with `-I` (isolated) and with `MODELSCOPE_API_TOKEN` removed from the
///   child environment so the Keychain file is the only token source.
/// * Non-streaming and `--stream` are both supported. The reviewed adapter
///   reports status, model, usage and provider errors; it does not return
///   generated text, so neither does this client.
actor HostedChatClient {
    static let shared = HostedChatClient()

    /// Candidate models offered by the picker. Mirrors the adapter defaults.
    static let defaultModels: [String] = [
        "deepseek-ai/DeepSeek-V4-Pro",
        "deepseek-ai/DeepSeek-V4.1-Flash-1017",
    ]

    /// Adapter limits, mirrored so the UI can validate before launching.
    static let maxTokensLimit = 4096
    static let defaultMaxTokens = 64
    static let promptCharacterLimit = 4000

    private let root: URL
    private let adapter: URL
    private let python: URL
    private let timeout: TimeInterval

    init(root: URL? = nil, adapter: URL? = nil,
         python: URL? = nil, timeout: TimeInterval = 60) {
        let resolvedRoot = root
            ?? URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("AppData/Ai studio")
        self.root = resolvedRoot
        self.adapter = adapter
            ?? resolvedRoot.appendingPathComponent("scripts/modelscope_adapter.py")
        self.python = python ?? URL(fileURLWithPath: "/usr/bin/python3")
        self.timeout = timeout
    }

    // MARK: Validation

    /// Mirrors the adapter's manual-id rule `^[A-Za-z0-9._/-]{1,120}$`.
    static func modelIDIsValid(_ id: String) -> Bool {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120 else { return false }
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._/-"
        )
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// True when a non-empty token is stored. Reading the Keychain can show a
    /// macOS consent prompt, so call this from an explicit user action.
    func tokenConfigured() -> Bool {
        ComputeCredentials.configured
    }

    // MARK: Commands

    /// `modelscope_adapter.py test` — verifies the stored token.
    func test() async throws -> HostedChatResult {
        let token = try requireToken()
        let data = try await runAdapter(arguments: ["test"], token: token)
        return try decode(data, streaming: false)
    }

    /// `modelscope_adapter.py chat` — one short prompt, optionally streaming.
    func chat(_ request: HostedChatRequest) async throws -> HostedChatResult {
        let token = try requireToken()

        let model = request.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.modelIDIsValid(model) else { throw HostedChatError.invalidModelID }

        let prompt = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { throw HostedChatError.emptyPrompt }
        guard prompt.count <= Self.promptCharacterLimit else { throw HostedChatError.promptTooLong }

        guard request.maxTokens >= 1, request.maxTokens <= Self.maxTokensLimit else {
            throw HostedChatError.invalidMaxTokens
        }

        let promptFile = try writeSecretFile(prompt, prefix: "modelscope-prompt")
        defer { try? FileManager.default.removeItem(at: promptFile) }

        var arguments = [
            "chat",
            "--model=\(model)",
            "--prompt-file=\(promptFile.path)",
            "--max-tokens=\(request.maxTokens)",
        ]
        if request.streaming {
            arguments.append("--stream")
        }

        let data = try await runAdapter(arguments: arguments, token: token)
        return try decode(data, streaming: request.streaming)
    }

    // MARK: Adapter execution

    private func requireToken() throws -> String {
        guard let token = ComputeCredentials.read(), !token.isEmpty else {
            throw HostedChatError.notConfigured
        }
        return token
    }

    private func runAdapter(arguments: [String], token: String) async throws -> Data {
        guard FileManager.default.isReadableFile(atPath: adapter.path) else {
            throw HostedChatError.adapterUnavailable
        }
        let tokenFile = try writeTokenFile(token)
        defer { try? FileManager.default.removeItem(at: tokenFile) }

        let fullArguments = ["-I", adapter.path] + arguments + ["--token-file", tokenFile.path]
        return try await Self.runProcess(python: python, arguments: fullArguments, timeout: timeout)
    }

    /// Write a secret to a uniquely named 0600 file inside the candidate root.
    private func writeSecretFile(_ text: String, prefix: String) throws -> URL {
        let dir = root.appendingPathComponent("candidate/config", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        sweepStaleFiles(in: dir)

        let url = dir.appendingPathComponent("\(prefix)-\(UUID().uuidString).tmp")
        let created = FileManager.default.createFile(
            atPath: url.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        )
        guard created else {
            throw HostedChatError.launchFailed("Cannot create a temporary secret file.")
        }
        do {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.write(contentsOf: Data(text.utf8))
            try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                  ofItemAtPath: url.path)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return url
    }

    private func sweepStaleFiles(in dir: URL) {
        let cutoff = Date().addingTimeInterval(-3600)
        let keys: Set<URLResourceKey> = [.creationDateKey, .isRegularFileKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: Array(keys)) else { return }
        for file in files {
            let name = file.lastPathComponent
            guard name.hasPrefix("modelscope-token-") || name.hasPrefix("modelscope-prompt-") else { continue }
            guard let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true,
                  let created = values.creationDate,
                  created < cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Write the token to a uniquely named 0600 file inside the candidate root.
    private func writeTokenFile(_ token: String) throws -> URL {
        try writeSecretFile(token, prefix: "modelscope-token")
    }

    /// Launch the adapter and collect stdout. The token file is removed by the
    /// caller. A non-zero exit with no stdout is reported as a launch failure;
    /// the adapter's own JSON error is preserved otherwise.
    private static func runProcess(python: URL, arguments: [String],
                                   timeout: TimeInterval) async throws -> Data {
        let process = Process()
        process.executableURL = python
        process.arguments = arguments

        // The child gets a minimal environment; the Keychain file is the only
        // token source and unrelated parent secrets are not inherited.
        process.environment = [
            "PATH": "/usr/bin:/bin",
            "HOME": NSHomeDirectory(),
        ]

        let pipes = AdapterPipes()
        process.standardOutput = pipes.output
        process.standardError = pipes.errors
        process.standardInput = FileHandle.nullDevice

        let box = AdapterRunBox()
        process.terminationHandler = { task in
            let data = pipes.output.fileHandleForReading.readDataToEndOfFile()
            let messageData = pipes.errors.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: messageData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if task.terminationStatus != 0 && data.isEmpty {
                let detail = message.isEmpty
                    ? "The adapter exited with status \(task.terminationStatus)."
                    : message
                box.finish(.failure(.launchFailed(detail)))
            } else {
                box.finish(.success(data))
            }
        }

        do {
            try process.run()
        } catch {
            throw HostedChatError.launchFailed(error.localizedDescription)
        }

        let pid = process.processIdentifier
        let deadline = Date().addingTimeInterval(timeout)
        let watchdog = Task.detached {
            while Date() < deadline {
                if box.isFinished { return }
                try? await Task.sleep(for: .milliseconds(200))
            }
            if !box.isFinished {
                kill(pid, SIGTERM)
                try? await Task.sleep(for: .milliseconds(500))
                kill(pid, SIGKILL)
            }
        }
        defer { watchdog.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            _ = box.observe { outcome in
                switch outcome {
                case .success(let data):
                    continuation.resume(returning: data)
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: Decoding

    private func decode(_ data: Data, streaming: Bool) throws -> HostedChatResult {
        guard !data.isEmpty else {
            throw HostedChatError.invalidOutput("The adapter returned no output.")
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HostedChatError.invalidOutput("The adapter output was not a JSON object.")
        }

        let ok = (object["ok"] as? NSNumber)?.boolValue ?? false
        let status = (object["status"] as? NSNumber)?.intValue
        let model = object["model"] as? String
        let usage = HostedChatUsage(json: object["usage"])
        let error = (object["error"] as? String) ?? (object["message"] as? String)
        let answer = object["answer"] as? String

        return HostedChatResult(ok: ok, status: status, model: model,
                                usage: usage, error: error, answer: answer,
                                streaming: streaming)
    }
}

// MARK: - Process completion box

/// The two pipes, wrapped so the `@Sendable` termination handler captures only
/// Sendable values.
final class AdapterPipes: @unchecked Sendable {
    let output = Pipe()
    let errors = Pipe()
}

/// Thread-safe hand-off between the `terminationHandler` and the awaiting task.
final class AdapterRunBox: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private var stored: Result<Data, HostedChatError>?
    private var observer: ((Result<Data, HostedChatError>) -> Void)?

    var isFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    func finish(_ outcome: Result<Data, HostedChatError>) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        stored = outcome
        let observer = observer
        self.observer = nil
        lock.unlock()
        observer?(outcome)
    }

    /// Register `body`. Returns true when an outcome was already stored and has
    /// been delivered synchronously.
    func observe(_ body: @escaping (Result<Data, HostedChatError>) -> Void) -> Bool {
        lock.lock()
        if let stored {
            lock.unlock()
            body(stored)
            return true
        }
        observer = body
        lock.unlock()
        return false
    }
}