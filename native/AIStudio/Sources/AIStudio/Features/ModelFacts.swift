import Foundation

/// Shared model classification so Live Models, the library and detail pages
/// agree on runtime and residency. Nothing here guesses a state: "resident"
/// means the LM Studio runtime holds it; everything else is on demand.
enum ModelFacts {
    enum Kind: String {
        case llm = "LLM"
        case vision = "Vision"
        case embedding = "Embedding"
        case image = "Image"
        case speech = "Speech"
        case transcription = "Transcription"
        case music = "Music"

        var symbol: String {
            switch self {
            case .llm: return "text.bubble"
            case .vision: return "eye"
            case .embedding: return "square.stack.3d.up"
            case .image: return "photo"
            case .speech: return "waveform"
            case .transcription: return "text.bubble"
            case .music: return "music.note"
            }
        }
    }

    @MainActor
    static func kind(_ model: StudioModel, registry: RegistryStore = .shared) -> Kind {
        let id = model.id.lowercased()
        let reg = registry.model(id: model.id)
        if id.contains("embed") || model.type == "embedding" { return .embedding }
        if id.contains("z-image") || id.contains("flux") { return .image }
        if id.contains("tts") || id.contains("kokoro") { return .speech }
        if id.contains("whisper") { return .transcription }
        if id.contains("ace-step") { return .music }
        if (reg?.tasks ?? []).contains("vision") || model.type == "vlm" { return .vision }
        return .llm
    }

    @MainActor
    static func runtimeLabel(_ model: StudioModel, registry: RegistryStore = .shared) -> String {
        let reg = registry.model(id: model.id)
        switch kind(model, registry: registry) {
        case .image: return "MFLUX / MLX"
        case .music: return "ACE-Step (native)"
        case .speech, .transcription: return "MLX-Audio"
        case .embedding: return "llama.cpp"
        case .vision, .llm:
            if let runtime = reg?.runtime?.lowercased(), runtime.contains("prism") {
                return "PrismML ternary"
            }
            if let runtime = reg?.runtime?.lowercased(), runtime.contains("mlx") { return "MLX" }
            if model.id.lowercased().contains("27b") { return "MLX" }
            return "llama.cpp / Metal"
        }
    }

    /// Only llama.cpp/MLX chat, vision and embedding models are loaded into the
    /// LM Studio runtime. Creative runtimes start on demand inside their own
    /// process and do not appear as loaded models.
    @MainActor
    static func isResidentRuntime(_ model: StudioModel, registry: RegistryStore = .shared) -> Bool {
        let reg = registry.model(id: model.id)
        // PrismML ternary GGUFs run in their own process and exit after each
        // request; LM Studio never holds them, so they are not residents.
        if let runtime = reg?.runtime?.lowercased(), runtime.contains("prism") { return false }
        switch kind(model, registry: registry) {
        case .llm, .vision, .embedding: return true
        case .image, .music, .speech, .transcription: return false
        }
    }
}

enum UsageFormat {
    static func tokens(_ value: Int?) -> String {
        guard let value else { return "—" }
        if value >= 1_000_000 { return String(format: "%.2fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fk", Double(value) / 1_000) }
        return "\(value)"
    }

    static func ms(_ value: Int?) -> String {
        guard let value else { return "—" }
        if value >= 60_000 { return String(format: "%.1f min", Double(value) / 60_000) }
        if value >= 1_000 { return String(format: "%.2f s", Double(value) / 1_000) }
        return "\(value) ms"
    }

    static func duration(_ ms: Int?) -> String {
        guard let ms else { return "—" }
        let seconds = ms / 1000
        if seconds >= 3600 { return "\(seconds / 3600)h \((seconds % 3600) / 60)m" }
        if seconds >= 60 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds)s"
    }

    static func tps(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f tok/s", value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.0f%%", value * 100)
    }

    @MainActor
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    @MainActor
    private static let shortDateTimeFormatter: DateFormatter = {
        let out = DateFormatter()
        out.dateStyle = .short
        out.timeStyle = .short
        return out
    }()

    @MainActor
    private static let mediumDayFormatter: DateFormatter = {
        let out = DateFormatter()
        out.dateStyle = .medium
        out.timeStyle = .none
        return out
    }()

    @MainActor
    private static let bucketParsers: [(DateFormatter, DateFormatter)] = {
        let specs: [(String, String)] = [
            ("yyyy-MM-dd'T'HH:mm:ssZ", "HH:mm"),
            ("yyyy-MM-dd", "d MMM"),
            ("yyyy-'W'ww", "'Wk' ww"),
            ("yyyy-MM", "MMM yyyy"),
        ]
        return specs.map { inFmt, outFmt in
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.timeZone = TimeZone(identifier: "UTC")
            parser.dateFormat = inFmt
            let renderer = DateFormatter()
            renderer.dateFormat = outFmt
            renderer.timeZone = .current
            return (parser, renderer)
        }
    }()

    /// Formats an ISO timestamp as local short date/time without inventing data.
    @MainActor
    static func localTimestamp(_ iso: String?) -> String {
        guard let iso else { return "—" }
        guard let date = isoFormatter.date(from: iso) else { return iso }
        return shortDateTimeFormatter.string(from: date)
    }

    @MainActor
    static func localDay(_ iso: String?) -> String {
        guard let iso else { return "—" }
        guard let date = isoFormatter.date(from: iso) else { return iso }
        return mediumDayFormatter.string(from: date)
    }

    /// The backend buckets by UTC strings; label them in local time.
    @MainActor
    static func bucketLabel(_ bucket: String) -> String {
        for (parser, renderer) in bucketParsers {
            if let date = parser.date(from: bucket) {
                return renderer.string(from: date)
            }
        }
        return bucket
    }
}
