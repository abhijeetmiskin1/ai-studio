import Foundation

struct RegistryModel: Codable, Sendable, Identifiable, Hashable {
    var id: String
    var source: String?
    var format: String?
    var quant: String?
    var sizeBytes: Int64?
    var runtime: String?
    var license: String?
    var revision: String?
    var verified: Bool?
    var tasks: [String]?
    var capabilitiesVerified: [String]?
    var knownLimitations: [String]?
    var publisher: String?
    var baseCheckpoint: String?
    var communityModified: Bool?
    var integrity: String?
    var runtimeSupported: Bool?
    var downloadCompleteness: String?
    var measured: [String: Double]?

    enum CodingKeys: String, CodingKey {
        case id, source, format, quant, runtime, license, revision, verified, tasks, publisher, integrity, measured
        case sizeBytes = "size_bytes", capabilitiesVerified = "capabilities_verified"
        case knownLimitations = "known_limitations", baseCheckpoint = "base_checkpoint"
        case communityModified = "community_modified", runtimeSupported = "runtime_supported"
        case downloadCompleteness = "download_completeness"
    }

    var sizeGB: Double? { sizeBytes.map { Double($0) / 1_000_000_000 } }
}

struct RegistryFile: Codable, Sendable { var models: [RegistryModel]? }

@MainActor
final class RegistryStore: ObservableObject {
    static let shared = RegistryStore()
    @Published var models: [RegistryModel] = []
    private var loaded = false

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let primaryURL = home.appendingPathComponent("AppData/Ai studio/reports/MODEL_REGISTRY.json")
        let fallbackURL = home.appendingPathComponent("AI-Studio/reports/MODEL_REGISTRY.json")
        let url = FileManager.default.fileExists(atPath: primaryURL.path) ? primaryURL : fallbackURL
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(RegistryFile.self, from: data) else { return }
        models = file.models ?? []
        // Candidate-only overlay: adds locally verified external assets without
        // modifying the production registry.
        let primaryLocal = home.appendingPathComponent("AppData/Ai studio/candidate/reports/MODEL_REGISTRY.local.json")
        let fallbackLocal = home.appendingPathComponent("AI-Studio/candidate/reports/MODEL_REGISTRY.local.json")
        let local = FileManager.default.fileExists(atPath: primaryLocal.path) ? primaryLocal : fallbackLocal
        if let data = try? Data(contentsOf: local),
           let extra = try? JSONDecoder().decode(RegistryFile.self, from: data) {
            models.append(contentsOf: extra.models ?? [])
        }
    }

    func model(id: String) -> RegistryModel? { models.first { $0.id == id } }
}

/// App-local preferences (never credentials).
struct AppPreferences: Codable, Sendable {
    var defaultChatModel: String = "qwen3.8-9b-distill"
    var defaultCodingModel: String = "qwen3.8-9b-distill"
    var defaultVisionModel: String = "gemma-4-12b-it-heretic"
    var defaultSpeechModel: String = "Qwen3-TTS"
    var defaultImageModel: String = "z-image-turbo"
    var defaultMusicModel: String = "acestep-v15-turbo"
    var reasoning: String = "none"
    var maxTokens: Int = 512
    var keepServicesOnQuit: Bool = true
    var menuBarEnabled: Bool = true
    var favorites: [String] = []
}

@MainActor
final class PreferencesStore: ObservableObject {
    static let shared = PreferencesStore()
    @Published var prefs = AppPreferences() { didSet { save() } }
    private let url: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("preferences.json")
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) {
            prefs = decoded
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(prefs) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func toggleFavorite(_ id: String) {
        if prefs.favorites.contains(id) { prefs.favorites.removeAll { $0 == id } }
        else { prefs.favorites.append(id) }
    }
}
