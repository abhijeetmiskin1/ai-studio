import Foundation

/// Single source of truth for AI Studio loopback service ports (BUG-0007).
/// Defaults match `scripts/ai-studio-candidate` (candidate mode: 17802/17817/17809/17810/8001/10100)
/// and honor `AI_STUDIO_PORT`, `AI_STUDIO_GATEWAY_PORT`, `AI_STUDIO_CALC_PORT`,
/// `AI_STUDIO_COMPUTE_PORT`, `AI_STUDIO_MUSIC_PORT`, and `AI_STUDIO_MAGNITUDE_PORT` environment overrides.
struct StudioPortConfig: Sendable, Equatable {
    static let shared = StudioPortConfig(environment: ProcessInfo.processInfo.environment)

    static let defaultAPIPort = 17802
    static let defaultGatewayPort = 17817
    static let defaultCalcPort = 17809
    static let defaultComputePort = 17810
    static let defaultMusicPort = 8001
    static let defaultMagnitudePort = 10100

    let apiPort: Int
    let gatewayPort: Int
    let calcPort: Int
    let computePort: Int
    let musicPort: Int
    let magnitudePort: Int

    init(environment: [String: String]) {
        self.apiPort = Self.parsePort(environment["AI_STUDIO_PORT"], fallback: Self.defaultAPIPort)
        self.gatewayPort = Self.parsePort(environment["AI_STUDIO_GATEWAY_PORT"], fallback: Self.defaultGatewayPort)
        self.calcPort = Self.parsePort(environment["AI_STUDIO_CALC_PORT"], fallback: Self.defaultCalcPort)
        self.computePort = Self.parsePort(environment["AI_STUDIO_COMPUTE_PORT"], fallback: Self.defaultComputePort)
        self.musicPort = Self.parsePort(environment["AI_STUDIO_MUSIC_PORT"], fallback: Self.defaultMusicPort)
        self.magnitudePort = Self.parsePort(environment["AI_STUDIO_MAGNITUDE_PORT"], fallback: Self.defaultMagnitudePort)
    }

    static func parsePort(_ raw: String?, fallback: Int) -> Int {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              let port = Int(raw),
              (1024...65535).contains(port) else {
            return fallback
        }
        return port
    }

    static func loopbackURL(port: Int, path: String = "") -> URL {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = port
        if !path.isEmpty {
            components.path = path.hasPrefix("/") ? path : "/" + path
        }
        return components.url ?? URL(fileURLWithPath: "/")
    }

    var apiBaseURL: URL { Self.loopbackURL(port: apiPort) }
    var gatewayBaseURL: URL { Self.loopbackURL(port: gatewayPort) }
    var apiHealthURL: URL { Self.loopbackURL(port: apiPort, path: "/healthz") }
    var gatewayHealthURL: URL { Self.loopbackURL(port: gatewayPort, path: "/healthz") }
    var musicHealthURL: URL { Self.loopbackURL(port: musicPort, path: "/health") }
    var magnitudeBaseURL: URL { Self.loopbackURL(port: magnitudePort) }
    var magnitudeOpenAIURL: URL { Self.loopbackURL(port: magnitudePort, path: "/inference/v1") }
    var magnitudeAnthropicURL: URL { Self.loopbackURL(port: magnitudePort, path: "/inference/anthropic") }
    var magnitudeHealthURL: URL { Self.loopbackURL(port: magnitudePort, path: "/inference/v1/models") }
}
