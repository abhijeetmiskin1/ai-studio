import AppKit
import Foundation
import SwiftUI

// MARK: - Typed result

/// Terminal result of a queued job. `isSuccess` is only true when the backend
/// reported COMPLETED *and* the declared output was actually retrieved and is
/// non-empty. Empty output is never treated as success.
struct JobRunResult: Sendable {
    var jobID: String
    var state: String
    var job: Job?
    var events: [Event]
    var outputText: String?
    var outputData: Data?
    var error: String?
    var waitReason: String?
    var isSuccess: Bool

    static func failure(jobID: String, state: String, error: String,
                        job: Job? = nil, events: [Event] = []) -> JobRunResult {
        JobRunResult(jobID: jobID, state: state, job: job, events: events,
                     outputText: nil, outputData: nil, error: error,
                     waitReason: job?.waitReason, isSuccess: false)
    }
}

/// Submits a job to the existing scheduler and tracks it to completion.
/// The backend remains authoritative; this object never infers success.
@MainActor
final class JobRunner: ObservableObject {
    @Published var job: Job?
    @Published var events: [Event] = []
    @Published var outputText: String?
    @Published var outputData: Data?
    @Published var error: String?
    @Published var isRunning = false

    /// Supplied so callers can cancel before the first poll has populated `job`.
    private(set) var submittedJobID: String?

    private let api = APIClient.shared

    /// Legacy entry point used by the image/voice/knowledge studios. It now
    /// awaits the actual terminal state instead of returning immediately while
    /// a detached poll task is still running.
    func submit<P: Encodable & Sendable>(capability: String, model: String = "",
                                         payload: P) async {
        _ = await run(capability: capability, model: model, payload: payload)
    }

    /// Submit and await terminal completion, returning a typed result.
    @discardableResult
    func run<P: Encodable & Sendable>(capability: String, model: String = "",
                                      payload: P,
                                      timeout: TimeInterval = 1_800,
                                      pollInterval: TimeInterval = 1.0) async -> JobRunResult {
        reset()
        let started = Date()

        let jobID: String
        do {
            jobID = try await api.submit(capability: capability, model: model, payload: payload)
        } catch {
            isRunning = false
            self.error = "Could not queue the job: \(error.localizedDescription)"
            return JobRunResult.failure(jobID: "", state: "ERROR",
                                        error: self.error ?? "Could not queue the job.")
        }

        submittedJobID = jobID
        isRunning = true
        var transientFailures = 0

        while Date().timeIntervalSince(started) < timeout {
            if Task.isCancelled {
                try? await api.cancel(jobID)
                isRunning = false
                let message = "Cancelled by you."
                self.error = message
                return JobRunResult.failure(jobID: jobID, state: "CANCELLED",
                                            error: message, job: job, events: events)
            }

            do {
                let detail = try await api.job(jobID)
                transientFailures = 0
                if let job = detail.job {
                    self.job = job
                    self.events = detail.events ?? []

                    if job.isTerminal {
                        isRunning = false
                        submittedJobID = nil

                        if job.state == "COMPLETED" {
                            let retrieved = await loadOutput(job: job)
                            let message = retrieved
                                ? nil
                                : "The job completed, but its output could not be retrieved."
                            self.error = message
                            return JobRunResult(
                                jobID: jobID,
                                state: job.state ?? "COMPLETED",
                                job: job,
                                events: events,
                                outputText: outputText,
                                outputData: outputData,
                                error: message,
                                waitReason: job.waitReason,
                                isSuccess: retrieved
                            )
                        }

                        let message = job.error?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let resolved = (message?.isEmpty == false)
                            ? message!
                            : "Job ended in state \(job.state ?? "unknown")."
                        self.error = resolved
                        return JobRunResult(
                            jobID: jobID,
                            state: job.state ?? "UNKNOWN",
                            job: job,
                            events: events,
                            outputText: outputText,
                            outputData: outputData,
                            error: resolved,
                            waitReason: job.waitReason,
                            isSuccess: false
                        )
                    }
                }
            } catch {
                if Task.isCancelled { continue }
                transientFailures += 1
                if transientFailures >= 6 {
                    isRunning = false
                    submittedJobID = nil
                    let message = "Lost contact with the studio scheduler: \(error.localizedDescription)"
                    self.error = message
                    return JobRunResult.failure(jobID: jobID, state: "ERROR",
                                                error: message, job: job, events: events)
                }
            }

            do {
                try await Task.sleep(nanoseconds: UInt64(max(0.1, pollInterval) * 1_000_000_000))
            } catch {
                try? await api.cancel(jobID)
                isRunning = false
                submittedJobID = nil
                let message = "Cancelled by you."
                self.error = message
                return JobRunResult.failure(jobID: jobID, state: "CANCELLED",
                                            error: message, job: job, events: events)
            }
        }

        isRunning = false
        submittedJobID = nil
        let message = "Timed out after \(Int(timeout)) s waiting for job \(jobID)."
        self.error = message
        return JobRunResult.failure(jobID: jobID, state: "TIMED_OUT",
                                    error: message, job: job, events: events)
    }

    func cancel() {
        guard let id = submittedJobID ?? job?.id else { return }
        Task {
            try? await api.cancel(id)
        }
    }

    private func reset() {
        job = nil
        events = []
        outputText = nil
        outputData = nil
        error = nil
        isRunning = false
        submittedJobID = nil
    }

    /// Loads output with a bounded retry for the brief window where a terminal
    /// row exists before the output is readable. Returns true only for non-empty
    /// output.
    private func loadOutput(job: Job) async -> Bool {
        outputText = nil
        outputData = nil

        for attempt in 0..<6 {
            if Task.isCancelled { return false }

            if let path = job.outputPath, !path.isEmpty {
                if path.hasPrefix("db:") {
                    if let data = try? await api.jobOutputData(job.id), !data.isEmpty {
                        store(data)
                        return true
                    }
                } else {
                    let url = URL(fileURLWithPath: path)
                    let ext = url.pathExtension.lowercased()
                    let textual = ["txt", "json", "md", "csv", "log"].contains(ext)
                    if let data = try? Data(contentsOf: url), !data.isEmpty {
                        if textual {
                            outputText = String(data: data, encoding: .utf8)
                            outputData = data
                        } else {
                            outputData = data
                        }
                        return true
                    }
                }
            } else if let data = try? await api.jobOutputData(job.id), !data.isEmpty {
                store(data)
                return true
            }

            let delay = min(1_500_000_000, 120_000_000 * (1 << min(attempt, 3)))
            try? await Task.sleep(nanoseconds: UInt64(delay))
        }
        return false
    }

    private func store(_ data: Data) {
        outputData = data
        outputText = String(data: data, encoding: .utf8)
    }

    var outputFileURL: URL? {
        guard let path = job?.outputPath, !path.isEmpty, !path.hasPrefix("db:") else { return nil }
        return URL(fileURLWithPath: path)
    }
}

/// Small reusable status line for a running job.
struct JobStatusLine: View {
    @ObservedObject var runner: JobRunner
    var onCancel: (() -> Void)?
    var body: some View {
        HStack(spacing: 8) {
            if runner.isRunning {
                ProgressView().controlSize(.small)
                Text(runner.job?.state ?? "QUEUED")
                    .font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                if let reason = runner.job?.waitReason, !reason.isEmpty {
                    Text(reason).font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Spacer()
                Button("Cancel") { onCancel?() }.buttonStyle(.borderless)
                    .font(.system(size: 12.5))
            } else if let error = runner.error {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.failure)
                Text(error).font(.system(size: 12.5)).lineLimit(2)
            } else if let job = runner.job, job.state == "COMPLETED" {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                Text("Completed · \(job.id)").font(.system(size: 12.5)).monospacedDigit()
                Spacer()
                if let out = job.outputPath, !out.isEmpty, !out.hasPrefix("db:") {
                    Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: out)]) }
                        .buttonStyle(.borderless).font(.system(size: 12.5))
                }
            } else if let job = runner.job {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Theme.stateColor(job.state))
                Text("\(job.state ?? "ENDED") · \(job.id)")
                    .font(.system(size: 12.5)).monospacedDigit()
            }
        }
    }
}

enum OutputKind {
    static func isImage(_ name: String) -> Bool { ["png", "jpg", "jpeg"].contains((name as NSString).pathExtension.lowercased()) }
    static func isAudio(_ name: String) -> Bool { ["wav", "mp3", "m4a", "flac", "ogg"].contains((name as NSString).pathExtension.lowercased()) }
    static func isVideo(_ name: String) -> Bool { ["mp4", "mov"].contains((name as NSString).pathExtension.lowercased()) }
}
