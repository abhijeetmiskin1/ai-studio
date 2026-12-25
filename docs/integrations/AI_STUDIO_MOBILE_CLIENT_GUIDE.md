# AI Studio Mobile Client Guide (iOS / Swift)

## 1. Pairing & Keychain Storage
Generate a one-time pairing code in AI Studio (**API Server -> Device pairing**, Platform `iOS`), then exchange it over HTTPS (Tailscale Serve / WireGuard) and store the returned `token` in the iOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).

## 2. Swift Mobile Client Example (`URLSession`)
```swift
struct StudioMobileClient {
    let baseURL: URL
    let token: String

    func listAssets(modality: String? = nil) async throws -> Data {
        var comps = URLComponents(url: baseURL.appendingPathComponent("api/v1/assets"), resolvingAgainstBaseURL: false)!
        if let modality { comps.queryItems = [URLQueryItem(name: "modality", value: modality)] }
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: req)
        return data
    }

    func streamRange(assetId: String, start: Int, end: Int) async throws -> Data {
        var req = URLRequest(url: baseURL.appendingPathComponent("api/v1/assets/\(assetId)/stream"))
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        let (data, _) = try await URLSession.shared.data(for: req)
        return data
    }
}
```
Note: `AVURLAsset` on iOS supports byte-range playback natively when served via `/api/v1/assets/{id}/stream` (`Accept-Ranges: bytes`, HTTP `206 Partial Content`).
