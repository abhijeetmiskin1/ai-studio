import AppKit
import CryptoKit
import SwiftUI

/// Central Media & Artifact Library: videos, images, audio and text generated or uploaded
/// across AI Studio (`outputs/`, `candidate/Generated`, `candidate/outputs`).
struct LibraryView: View {
    struct Item: Identifiable, Hashable {
        let url: URL
        let size: Int64
        let modified: Date
        let sourceGroup: String
        var id: URL { url }
        var name: String { url.lastPathComponent }
        var ext: String { url.pathExtension.lowercased() }
        var kind: Kind {
            switch ext {
            case "mp4", "mov", "m4v", "webm": return .video
            case "png", "jpg", "jpeg", "heic", "webp", "gif": return .image
            case "wav", "mp3", "m4a", "flac", "aiff", "ogg": return .audio
            case "glb", "gltf", "obj", "usdz", "stl": return .mesh3d
            default: return .text
            }
        }
        enum Kind: String, CaseIterable, Identifiable {
            case all = "All", video = "Video", image = "Image", audio = "Audio", mesh3d = "3D", text = "Text"
            var id: String { rawValue }
        }
    }

    @State private var items: [Item] = []
    @State private var filter: Item.Kind = .all
    @State private var searchText = ""
    @State private var viewMode: ViewMode = .list
    @State private var selection: Item?
    @State private var selectedSha256: String?
    @State private var selectedTextPreview: String?
    @State private var prepareTask: Task<Void, Never>?
    @State private var status = ""
    @State private var playingSound: NSSound?
    @State private var isPlayingAudio = false

    enum ViewMode: String, CaseIterable, Identifiable {
        case list = "List", grid = "Grid"
        var id: String { rawValue }
    }

    private var filtered: [Item] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            let matchesKind = (filter == .all || item.kind == filter)
            let matchesQuery = q.isEmpty || item.name.lowercased().contains(q) || item.sourceGroup.lowercased().contains(q)
            return matchesKind && matchesQuery
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceHeroHeader(
                title: "Central Media Library",
                subtitle: "Generated & uploaded images, audio, video and artifacts with SHA-256 provenance",
                symbol: "books.vertical.fill",
                colors: [Theme.accent, Theme.vizBlue],
                badge: "\(items.count) assets")
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 6)

            HStack(spacing: 10) {
                Picker("Filter", selection: $filter) {
                    ForEach(Item.Kind.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 120)
                TextField("Search filename or folder...", text: $searchText)
                    .textFieldStyle(.roundedBorder).frame(minWidth: 180, maxWidth: 260)
                Picker("View", selection: $viewMode) {
                    ForEach(ViewMode.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 110)
                Spacer()
                Text("\(filtered.count) shown").font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Button("Refresh") { reload() }.buttonStyle(QuietButtonStyle())
            }
            .padding(.horizontal, 14).padding(.bottom, 8)

            Divider()
            HStack(spacing: 0) {
                Group {
                    if viewMode == .list {
                        listView
                    } else {
                        gridView
                    }
                }
                .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
                Divider()
                detail
                    .frame(minWidth: 300, idealWidth: 380, maxWidth: 440, maxHeight: .infinity)
                    .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { reload() }
        .onDisappear { prepareTask?.cancel(); stopAudio() }
        .background(Color.clear)
    }

    private var listView: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(filtered) { item in
                    let isSelected = (selection == item)
                    Button {
                        selection = item
                        prepare(item)
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: symbol(for: item.kind))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text("\(item.kind.rawValue) · \(item.sourceGroup) · \(byteString(item.size)) · \(item.modified.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSelected ? Theme.goldSoft : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().opacity(0.45)
                }
            }
        }
    }

    private var gridView: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                ForEach(filtered) { item in
                    Button {
                        selection = item
                        prepare(item)
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Theme.surface)
                                    .frame(height: 86)
                                if item.kind == .image {
                                    AsyncImageFile(url: item.url, maxHeight: 86, fill: true)
                                } else {
                                    Image(systemName: symbol(for: item.kind))
                                        .font(.system(size: 26)).foregroundStyle(Theme.accent)
                                }
                            }
                            Text(item.name).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                            Text("\(item.kind.rawValue) · \(byteString(item.size))")
                                .font(.system(size: 9)).foregroundStyle(Theme.textSecondary)
                        }
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(selection == item ? Theme.accent : Color.clear, lineWidth: 2)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let selection {
                    HStack {
                        Text(selection.name).font(.system(size: 15, weight: .semibold))
                        Spacer()
                        StatusPill(text: selection.kind.rawValue.uppercased(), color: Theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(selection.url.path).font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                        HStack(spacing: 12) {
                            Text("Size: \(byteString(selection.size))")
                            Text("Source: \(selection.sourceGroup)")
                        }
                        .font(.system(size: 10)).foregroundStyle(Theme.textSecondary)
                        if let digest = selectedSha256 {
                            Text("SHA-256: \(digest)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                                .textSelection(.enabled)
                        }
                    }
                    preview(selection)
                    HStack(spacing: 8) {
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([selection.url])
                        }.buttonStyle(QuietButtonStyle())
                        Button("Copy Path") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(selection.url.path, forType: .string)
                            status = "Copied path to clipboard"
                        }.buttonStyle(QuietButtonStyle())
                        Button("Save to Downloads") { save(selection) }.buttonStyle(GoldButtonStyle())
                    }
                    if !status.isEmpty { Text(status).font(.system(size: 10)).foregroundStyle(Theme.textSecondary) }
                } else {
                    EmptyState(symbol: "tray", title: "Nothing selected",
                               message: "Pick an asset from the list or grid to inspect its preview and SHA-256 digest.")
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder private func preview(_ item: Item) -> some View {
        switch item.kind {
        case .video:
            VStack(spacing: 8) {
                Image(systemName: "film").font(.system(size: 34)).foregroundStyle(Theme.accent)
                Button("Open video") { NSWorkspace.shared.open(item.url) }
                    .buttonStyle(GoldButtonStyle())
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        case .image:
            AsyncImageFile(url: item.url, maxHeight: 360)
        case .audio:
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.system(size: 22)).foregroundStyle(Theme.accent)
                Button(isPlayingAudio ? "Stop Audio" : "Play Audio") {
                    toggleAudio(item.url)
                }.buttonStyle(GoldButtonStyle())
                Button("Open in Player") { NSWorkspace.shared.open(item.url) }
                    .buttonStyle(QuietButtonStyle())
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8))
        case .mesh3d:
            VStack(spacing: 8) {
                Image(systemName: "cube.transparent").font(.system(size: 34)).foregroundStyle(Theme.accent)
                Button("Open 3D Asset") { NSWorkspace.shared.open(item.url) }
                    .buttonStyle(GoldButtonStyle())
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        case .text:
            if let text = selectedTextPreview {
                Text(text).font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
            }
        case .all:
            EmptyView()
        }
    }

    private func toggleAudio(_ url: URL) {
        if isPlayingAudio {
            stopAudio()
            return
        }
        stopAudio()
        if let snd = NSSound(contentsOf: url, byReference: true) {
            playingSound = snd
            isPlayingAudio = snd.play()
        }
    }

    private func stopAudio() {
        playingSound?.stop()
        playingSound = nil
        isPlayingAudio = false
    }

    private func prepare(_ item: Item?) {
        prepareTask?.cancel()
        stopAudio()
        selectedSha256 = nil
        selectedTextPreview = nil
        guard let item else { return }
        let url = item.url
        let size = item.size
        let isText = (item.kind == .text)
        prepareTask = Task {
            let (digest, textPreview) = await Task.detached(priority: .userInitiated) {
                var sha: String? = nil
                if size <= 32 * 1024 * 1024,
                   let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                    let hash = SHA256.hash(data: data)
                    sha = hash.map { String(format: "%02x", $0) }.joined()
                }
                var txt: String? = nil
                if isText, let raw = try? String(contentsOf: url, encoding: .utf8) {
                    txt = String(raw.prefix(4000))
                }
                return (sha, txt)
            }.value
            if Task.isCancelled { return }
            selectedSha256 = digest
            selectedTextPreview = textPreview
        }
    }

    private nonisolated static func scanItems() -> [Item] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let roots: [(URL, String)] = [
            (StudioPaths.generatedRoot, "generated"),
            (StudioPaths.outputsRoot, "outputs"),
        ]
        let allowed: Set<String> = ["mp4", "mov", "m4v", "webm", "png", "jpg", "jpeg", "heic", "webp", "gif",
                                    "wav", "mp3", "m4a", "flac", "aiff", "ogg", "glb", "gltf", "obj", "usdz", "stl",
                                    "json", "txt", "md", "pdf"]
        var seen = Set<String>()
        var list: [Item] = []
        for (root, group) in roots {
            guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                                         options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in en {
                guard allowed.contains(url.pathExtension.lowercased()) else { continue }
                let canon = url.standardizedFileURL.path
                guard seen.insert(canon).inserted else { continue }
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                list.append(Item(url: url,
                                 size: Int64(values?.fileSize ?? 0),
                                 modified: values?.contentModificationDate ?? .distantPast,
                                 sourceGroup: group))
            }
        }
        return list.sorted { $0.modified > $1.modified }
    }

    private func reload() {
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                Self.scanItems()
            }.value
            items = found
            status = found.isEmpty ? "No files yet. Generate or upload an asset first." : ""
        }
    }

    private func save(_ item: Item) {
        let fm = FileManager.default
        let dest = fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/AI Studio", isDirectory: true)
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        var target = dest.appendingPathComponent(item.name)
        var n = 2
        while fm.fileExists(atPath: target.path) {
            let base = item.url.deletingPathExtension().lastPathComponent
            target = dest.appendingPathComponent("\(base)-\(n).\(item.ext)")
            n += 1
        }
        do {
            try fm.copyItem(at: item.url, to: target)
            status = "Saved to \(target.path)"
        } catch { status = error.localizedDescription }
    }

    private func symbol(for kind: Item.Kind) -> String {
        switch kind {
        case .video: return "film"
        case .image: return "photo"
        case .audio: return "waveform"
        case .mesh3d: return "cube.transparent"
        case .text: return "doc.text"
        case .all: return "doc"
        }
    }

    private func byteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
