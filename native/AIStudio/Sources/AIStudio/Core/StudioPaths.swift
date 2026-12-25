import Foundation

/// Single source of truth for AI Studio runtime scripts and per-user writable data paths.
/// Multi-user & open-source safe:
/// 1. Scripts are resolved from `AI_STUDIO_SCRIPTS_DIR`, then the app bundle's `Contents/Resources/scripts`,
///    then a local developer checkout (`~/AppData/Ai studio/scripts` or `~/AI-Studio/scripts`).
/// 2. Per-user writable state (`config/`, `registry/`, `logs/`, `outputs/`, `reports/`, `ExternalModels/`)
///    uses `AI_STUDIO_ROOT`, or an existing writable `~/AppData/Ai studio/candidate` checkout,
///    falling back to `~/Library/Application Support/AI Studio` for any other macOS user account.
enum StudioPaths {
    static var homeURL: URL {
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    /// Directory containing executable backend scripts (`ai-studio-candidate`, `ai-studio`, `studio_api.py`, `job-worker`, `gateway.py`).
    static var scriptsRoot: URL {
        let fm = FileManager.default
        if let env = ProcessInfo.processInfo.environment["AI_STUDIO_SCRIPTS_DIR"],
           !env.isEmpty,
           fm.fileExists(atPath: env + "/ai-studio") {
            return URL(fileURLWithPath: env, isDirectory: true)
        }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("scripts", isDirectory: true),
           fm.fileExists(atPath: res.appendingPathComponent("ai-studio").path) {
            return res
        }
        let devScripts = homeURL.appendingPathComponent("AppData/Ai studio/scripts", isDirectory: true)
        if fm.fileExists(atPath: devScripts.appendingPathComponent("ai-studio").path) {
            return devScripts
        }
        let altScripts = homeURL.appendingPathComponent("AI-Studio/scripts", isDirectory: true)
        if fm.fileExists(atPath: altScripts.appendingPathComponent("ai-studio").path) {
            return altScripts
        }
        return Bundle.main.resourceURL?.appendingPathComponent("scripts", isDirectory: true) ?? devScripts
    }

    /// Primary CLI executable used by ServiceManager to start/stop/manage backend services.
    static var cliURL: URL {
        let fm = FileManager.default
        let candidate = scriptsRoot.appendingPathComponent("ai-studio-candidate")
        if fm.isExecutableFile(atPath: candidate.path) {
            return candidate
        }
        let primary = scriptsRoot.appendingPathComponent("ai-studio")
        if fm.isExecutableFile(atPath: primary.path) {
            return primary
        }
        return candidate
    }

    /// Per-user writable root for SQLite DB, API tokens, logs, outputs, and imported external models.
    static var dataRoot: URL {
        let fm = FileManager.default
        if let env = ProcessInfo.processInfo.environment["AI_STUDIO_ROOT"], !env.isEmpty {
            let url = URL(fileURLWithPath: env, isDirectory: true)
            ensureDataDirectories(at: url)
            return url
        }
        let devCandidate = homeURL.appendingPathComponent("AppData/Ai studio/candidate", isDirectory: true)
        if fm.fileExists(atPath: devCandidate.path), fm.isWritableFile(atPath: devCandidate.path) {
            return devCandidate
        }
        let appSupport = homeURL
            .appendingPathComponent("Library/Application Support/AI Studio", isDirectory: true)
        ensureDataDirectories(at: appSupport)
        return appSupport
    }

    /// Read-only bundled resources root (for default `reports/MODEL_REGISTRY.json`, `integrations/`, `ui/`).
    static var resourcesRoot: URL {
        if let res = Bundle.main.resourceURL,
           FileManager.default.fileExists(atPath: res.appendingPathComponent("scripts").path) {
            return res
        }
        return scriptsRoot.deletingLastPathComponent()
    }

    static var configRoot: URL { dataRoot.appendingPathComponent("config", isDirectory: true) }
    static var logsRoot: URL { dataRoot.appendingPathComponent("logs", isDirectory: true) }
    static var outputsRoot: URL { dataRoot.appendingPathComponent("outputs", isDirectory: true) }
    static var reportsRoot: URL { dataRoot.appendingPathComponent("reports", isDirectory: true) }
    static var generatedRoot: URL { dataRoot.appendingPathComponent("Generated", isDirectory: true) }
    static var trainingRoot: URL { dataRoot.appendingPathComponent("training", isDirectory: true) }
    static var skillsRoot: URL { dataRoot.appendingPathComponent("skills", isDirectory: true) }
    static var environmentsRoot: URL { dataRoot.appendingPathComponent("environments", isDirectory: true) }
    static var integrationsRoot: URL { resourcesRoot.appendingPathComponent("integrations", isDirectory: true) }
    static var testsRoot: URL { resourcesRoot.appendingPathComponent("tests", isDirectory: true) }

    static var externalModelsRoot: URL {
        let devExt = homeURL.appendingPathComponent("AppData/Ai studio/ExternalModels", isDirectory: true)
        if FileManager.default.fileExists(atPath: devExt.path) {
            return devExt
        }
        return dataRoot.appendingPathComponent("ExternalModels", isDirectory: true)
    }

    static var apiTokenURL: URL {
        let primary = configRoot.appendingPathComponent("api_token")
        if FileManager.default.fileExists(atPath: primary.path) { return primary }
        let legacy = homeURL.appendingPathComponent("AI-Studio/config/api_token")
        if FileManager.default.fileExists(atPath: legacy.path) { return legacy }
        return primary
    }

    static var computeTokenURL: URL {
        configRoot.appendingPathComponent("compute_token")
    }

    static var mcpTokenURL: URL {
        let primary = configRoot.appendingPathComponent("mcp_client_token")
        if FileManager.default.fileExists(atPath: primary.path) { return primary }
        let legacy = homeURL.appendingPathComponent("AI-Studio/config/mcp_client_token")
        if FileManager.default.fileExists(atPath: legacy.path) { return legacy }
        return primary
    }

    static var mcpServersURL: URL {
        configRoot.appendingPathComponent("mcp_servers.json")
    }

    static var registryURL: URL {
        let candidates = [
            homeURL.appendingPathComponent("AppData/Ai studio/reports/MODEL_REGISTRY.json"),
            resourcesRoot.appendingPathComponent("reports/MODEL_REGISTRY.json"),
            reportsRoot.appendingPathComponent("MODEL_REGISTRY.json"),
            homeURL.appendingPathComponent("AI-Studio/reports/MODEL_REGISTRY.json"),
        ]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        return candidates[1]
    }

    static var localRegistryURL: URL {
        let candidates = [
            reportsRoot.appendingPathComponent("MODEL_REGISTRY.local.json"),
            homeURL.appendingPathComponent("AppData/Ai studio/candidate/reports/MODEL_REGISTRY.local.json"),
            homeURL.appendingPathComponent("AI-Studio/candidate/reports/MODEL_REGISTRY.local.json"),
        ]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        return candidates[0]
    }

    static func ensureDataDirectories(at root: URL) {
        let fm = FileManager.default
        let subs = [
            "config", "registry", "logs/run", "logs/jobs",
            "outputs/images", "outputs/audio", "outputs/music", "outputs/video",
            "outputs/documents", "outputs/chat", "outputs/receipts", "outputs/compute",
            "reports", "ExternalModels", "Generated", "skills", "training/adapters",
        ]
        for sub in subs {
            try? fm.createDirectory(at: root.appendingPathComponent(sub, isDirectory: true), withIntermediateDirectories: true)
        }
    }
}
