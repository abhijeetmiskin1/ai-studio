import AppKit
import AVFoundation
import SwiftUI

@MainActor
final class SessionImageCache {
    static let shared = SessionImageCache()
    private let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 120
        return c
    }()
    func image(for url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }
    func store(_ img: NSImage, for url: URL) { cache.setObject(img, forKey: url as NSURL) }
}

/// Loads an image file off the main thread and caches it for the session.
struct AsyncImageFile: View {
    let url: URL
    var maxHeight: CGFloat = 220
    var fill: Bool = false
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                if fill {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(height: maxHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(maxHeight: maxHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Theme.background)
                    .frame(height: fill ? maxHeight : maxHeight * 0.6)
                    .overlay(ProgressView().controlSize(.small))
            }
        }
        .task(id: url) {
            if let cached = SessionImageCache.shared.image(for: url) {
                image = cached
                return
            }
            let targetURL = url
            let loaded: NSImage? = await Task.detached(priority: .userInitiated) {
                guard let data = try? Data(contentsOf: targetURL, options: .mappedIfSafe) else { return nil }
                return NSImage(data: data)
            }.value
            if let loaded {
                SessionImageCache.shared.store(loaded, for: url)
                image = loaded
            }
        }
    }
}

@MainActor
final class AudioPlaybackController: ObservableObject {
    @Published var isPlaying = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    private var player: AVAudioPlayer?
    private var progressTask: Task<Void, Never>?

    func load(_ url: URL) {
        stop()
        player = try? AVAudioPlayer(contentsOf: url)
        duration = player?.duration ?? 0
        progress = 0
    }

    func toggle() {
        guard let player else { return }
        if player.isPlaying {
            player.pause(); isPlaying = false; progressTask?.cancel()
        } else {
            player.play(); isPlaying = true
            progressTask?.cancel()
            progressTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard let self, let player = self.player, player.duration > 0 else { return }
                    self.progress = player.currentTime / player.duration
                    if !player.isPlaying { self.isPlaying = false; return }
                }
            }
        }
    }

    func seek(_ fraction: Double) {
        guard let player else { return }
        player.currentTime = fraction * player.duration
        progress = fraction
    }

    func stop() {
        progressTask?.cancel(); progressTask = nil
        player?.stop(); isPlaying = false; progress = 0
    }
}

struct AudioPlayerView: View {
    let url: URL
    @StateObject private var controller = AudioPlaybackController()

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if controller.duration == 0 { controller.load(url) }
                controller.toggle()
            } label: {
                Image(systemName: controller.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 22)).foregroundStyle(Theme.gold)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 3) {
                Slider(value: Binding(
                    get: { controller.progress },
                    set: { controller.seek($0) }
                ), in: 0...1)
                .controlSize(.small)
                HStack {
                    Text(time(controller.progress * controller.duration))
                    Spacer()
                    Text(time(controller.duration))
                }
                .font(.system(size: 9.5)).monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            }
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: { Image(systemName: "folder") }
            .buttonStyle(.plain).help("Reveal in Finder")
        }
        .onAppear { controller.load(url) }
        .onDisappear { controller.stop() }
    }

    private func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

enum StudioFiles {
    static var home: URL { URL(fileURLWithPath: NSHomeDirectory()) }
    static var outputs: URL {
        StudioPaths.outputsRoot
    }

    static func copyIntoOutputs(_ source: URL, group: String) throws -> URL {
        let dir = outputs.appendingPathComponent(group, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(UUID().uuidString + "." + source.pathExtension)
        try FileManager.default.copyItem(at: source, to: dest)
        return dest
    }

    static func isInsideOutputs(_ path: String) -> Bool {
        let root = outputs.standardized.path + "/"
        let candidate = URL(fileURLWithPath: path).standardized.path
        return candidate == outputs.standardized.path || candidate.hasPrefix(root)
    }
}

struct OutputGallery: View {
    let items: [OutputItem]
    var onSelect: (OutputItem) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
            ForEach(items) { item in
                Button { onSelect(item) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        AsyncImageFile(url: StudioFiles.outputs
                            .appendingPathComponent(item.group ?? "images")
                            .appendingPathComponent(item.name), maxHeight: 96)
                        Text(item.name).font(.system(size: 9.5)).lineLimit(1)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}
