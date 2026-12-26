import SwiftUI

/// Adds a non-local provider and one node to the candidate registry.
/// Secrets are never entered here: only an `env:NAME` credential reference is
/// accepted, so the registry never stores token material.
struct AddProviderView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var providerID = ""
    @State private var displayName = ""
    @State private var kind = "notebook"
    @State private var baseURL = ""
    @State private var credentialRef = ""
    @State private var capabilities = "evaluation,dataset"
    @State private var busy = false
    @State private var error: String?

    private let kinds = ["notebook", "ssh", "hosted_api", "private_worker", "manual"]
    private let capabilityChoices = ["dataset", "evaluation", "analysis", "resource_discovery", "training", "inference"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Add Compute Provider").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button("Close") { dismiss() }.buttonStyle(QuietButtonStyle())
            }
            if let error { ErrorBanner(message: error) }
            SectionCard(title: "Connection", subtitle: "Credentials are referenced by environment variable, never stored in the registry") {
                TextField("Stable id (lowercase, e.g. lab-gpu)", text: $providerID)
                TextField("Display name", text: $displayName)
                Picker("Connection type", selection: $kind) {
                    ForEach(kinds, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
                }
                if kind == "hosted_api" {
                    TextField("Public HTTPS base URL", text: $baseURL)
                    TextField("Credential reference (env:NAME)", text: $credentialRef)
                }
                Text("Allowed capabilities").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                TextField("comma-separated", text: $capabilities)
            }
            HStack {
                Button(busy ? "Saving…" : "Save Provider") { Task { await save() } }
                    .buttonStyle(GoldButtonStyle())
                    .disabled(busy || displayName.isEmpty || providerID.isEmpty)
                Spacer()
                Text("The new node is unverified until a real connection test passes.")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(20)
        .frame(minWidth: 520)
        .background(Theme.background)
    }

    @MainActor private func save() async {
        busy = true
        defer { busy = false }
        error = nil
        let caps = capabilities.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { capabilityChoices.contains($0) }
        do {
            _ = try await ComputeClient.shared.addProvider(
                id: providerID.trimmingCharacters(in: .whitespaces),
                displayName: displayName.trimmingCharacters(in: .whitespaces),
                kind: kind,
                baseURL: baseURL.isEmpty ? nil : baseURL,
                credentialRef: credentialRef.isEmpty ? nil : credentialRef,
                capabilities: caps)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}