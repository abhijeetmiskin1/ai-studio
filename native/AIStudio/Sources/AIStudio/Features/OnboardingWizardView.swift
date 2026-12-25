import SwiftUI

/// First-run onboarding wizard for open-source macOS users (Phase 13).
struct OnboardingWizardView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject private var downloader = SectionModelDownloader.shared
    @Environment(\.dismiss) private var dismiss

    @State private var step = 0
    @State private var selectedMode: String = UserDefaults.standard.string(forKey: "ai.studio.ui.experienceMode") ?? "beginner"
    private let mac = LocalMacProfile.current

    private var recommendedStarterModel: DownloadableSectionModel? {
        let llms = downloader.models(for: .llm)
        if mac.ramGB >= 24 {
            return llms.first(where: { $0.sizeGB >= 7.0 && $0.sizeGB <= 10.0 }) ?? llms.first
        } else if mac.ramGB >= 16 {
            return llms.first(where: { $0.sizeGB >= 4.0 && $0.sizeGB <= 6.5 }) ?? llms.first
        } else {
            return llms.first(where: { $0.sizeGB >= 2.0 && $0.sizeGB <= 3.5 }) ?? llms.first
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to AI Studio")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Step \(step + 1) of 4 · Local-first, open-source AI workstation for macOS")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Skip") { finishOnboarding() }
                    .buttonStyle(QuietButtonStyle())
            }

            Divider().opacity(0.4)

            // Step content
            Group {
                switch step {
                case 0:
                    welcomeStep
                case 1:
                    hardwareStep
                case 2:
                    modeAndStorageStep
                default:
                    starterModelStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider().opacity(0.4)

            // Navigation
            HStack {
                if step > 0 {
                    Button("Back") { step -= 1 }
                        .buttonStyle(QuietButtonStyle())
                }
                Spacer()
                if step < 3 {
                    Button("Continue") { step += 1 }
                        .buttonStyle(GoldButtonStyle())
                } else {
                    Button("Start Using AI Studio") { finishOnboarding() }
                        .buttonStyle(GoldButtonStyle())
                }
            }
        }
        .padding(22)
        .frame(width: 620, height: 470)
        .background(Theme.background)
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Private, Local-First AI on Your Own Mac")
                .font(.system(size: 15, weight: .semibold))
            Text("AI Studio runs open-weight language, coding, image, video, voice, transcription, and music models locally on your Apple Silicon Mac. No account or cloud API key is required to get started.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)

            VStack(alignment: .leading, spacing: 8) {
                bulletRow("cpu", "Hardware-Aware Model Intelligence", "Matches models and quantizations to your exact RAM and disk capacity.")
                bulletRow("arrow.down.circle.fill", "Universal Download Manager", "Pause, resume, verify, and organize Hugging Face GGUF & MLX models.")
                bulletRow("lock.shield.fill", "Zero Telemetry by Default", "Your prompts, files, and local models never leave your Mac unless you enable a remote provider.")
            }
            .padding(12)
            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var hardwareStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Detected Hardware Profile")
                .font(.system(size: 15, weight: .semibold))
            VStack(alignment: .leading, spacing: 8) {
                infoRow("Processor", mac.chipName)
                infoRow("Unified Memory", "\(mac.ramGB) GB (\(mac.tierLabel))")
                infoRow("Free Disk Space", "\(mac.freeDiskGB) GB available")
                infoRow("Recommended Model Tier", mac.ramGB >= 24 ? "7–18 GB models (12B–30B 4-bit)" : (mac.ramGB >= 16 ? "4–7 GB models (7B–12B 4-bit)" : "1–4 GB models (3B–4B 4-bit)"))
            }
            .padding(12)
            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 10))

            Text("You can inspect all local runtimes (MLX, llama.cpp, LM Studio, Ollama, ComfyUI) anytime in the Model Intelligence or Runtimes tab.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var modeAndStorageStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Experience Mode & Model Storage")
                .font(.system(size: 15, weight: .semibold))

            Picker("Interface Mode", selection: $selectedMode) {
                Text("Beginner Mode (Focused & Guided)").tag("beginner")
                Text("Advanced Mode (All Labs, APIs & Controls)").tag("advanced")
            }
            .pickerStyle(.radioGroup)

            Divider().opacity(0.35)

            VStack(alignment: .leading, spacing: 6) {
                Text("Custom Model Download Folder (Optional)")
                    .font(.system(size: 12, weight: .semibold))
                HStack {
                    Text(downloader.customDestinationPath.isEmpty ? "Default (~/Library/Application Support/AIStudio & ~/.lmstudio/models)" : downloader.customDestinationPath)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Choose Folder…") {
                        downloader.chooseDestinationFolder()
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
            .padding(10)
            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var starterModelStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recommended Starter Model for Your Mac")
                .font(.system(size: 15, weight: .semibold))
            Text("Download a verified starter model now, or skip and explore the full 11-size-range catalog in Downloads & Model Intelligence.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)

            if let starter = recommendedStarterModel {
                DownloadableModelRowCard(model: starter, showCategoryBadge: true)
            }
        }
    }

    private func finishOnboarding() {
        UserDefaults.standard.set(selectedMode, forKey: "ai.studio.ui.experienceMode")
        UserDefaults.standard.set(true, forKey: "ai.studio.onboarding.completed")
        app.experienceMode = selectedMode
        app.showOnboarding = false
        dismiss()
    }

    private func bulletRow(_ icon: String, _ title: String, _ desc: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Theme.gold)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(desc).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).font(.system(size: 11.5, weight: .semibold, design: .monospaced))
        }
    }
}
