import SwiftUI

/// Every generated artifact in one place: videos, images, audio and text.
/// Files live under candidate/Generated and candidate/outputs; nothing is
/// moved or rewritten by browsing.
struct LibraryView: View {
    struct Item: Identifiable, Hashable {
        let url: URL
        let size: Int64
        let modified: Date
        var id: URL { url }
        var name: String { url.lastPathComponent }
        var ext: String { url.pathExtension.lowercased() }
        var kind: Kind {
            switch ext {
            case "mp4", "mov", "m4v": return .video
            case "png", "jpg", "jpeg", "heic", "webp": return .image
            case "wav", "mp3", "m4a", "flac", "aiff": return .audio
            default: return .text
            }
        }
        enum Kind: String, CaseIterable, Identifiable {
            case all = "All", video = "Video", image = "Image", audio = "Audio", text = "Text"
            var id: String { rawValue }
        }
    }

    @State private var items: [Item] = []
    @State private var filter: Item.Kind = .all
    @State private var selection: Item?
    @State private var status = ""

    private var filtered: [Item] {
        filter == .all ? items : items.filter { $0.kind == filter }
    }

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceHeroHeader(
                title: "Library",
                subtitle: "Everything AI Studio generated, ready to preview, reveal or save",
                symbol: "books.vertical.fill",
                colors: [Theme.accent, Theme.vizBlue],
                badge: "\(items.count) files")
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 6)

            HStack(spacing: 10) {
                Picker("Filter", selection: $filter) {
                    ForEach(Item.Kind.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 140)
                Spacer()
                Text("\(filtered.count) shown").font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Button("Refresh") { reload() }.buttonStyle(QuietButtonStyle())
            }
            .padding(.horizontal, 14).padding(.bottom, 8)

            Divider()
            HSplitView {
                list.frame(minWidth: 360)
                detail.frame(minWidth: 320, idealWidth: 420)
            }
        }
        .onAppear { reload() }
        .background(Color.clear)
    }

    private var list: some View {
        List(filtered, selection: $selection) { item in
            HStack(spacing: 9) {
                Image(systemName: symbol(for: item.kind))
                    .foregroundStyle(Theme.accent).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    Text("\(item.kind.rawValue) · \(byteString(item.size)) · \(item.modified.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 9.5)).foregroundStyle(Theme.textSecondary)
                }
            }
            .tag(item)
        }
        .listStyle(.inset)
        .onChange(of: selection) { _, new in prepare(new) }
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let selection {
                    Text(selection.name).font(.system(size: 15, weight: .semibold))
                    Text(selection.url.path).font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                    preview(selection)
                    HStack(spacing: 8) {
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([selection.url])
                        }.buttonStyle(QuietButtonStyle())
                        Button("Save to Downloads") { save(selection) }.buttonStyle(GoldButtonStyle())
                    }
                    if !status.isEmpty { Text(status).font(.system(size: 10)).foregroundStyle(Theme.textSecondary) }
                } else {
                    EmptyState(symbol: "tray", title: "Nothing selected",
                               message: "Pick a file to preview it.")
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
            if let img = NSImage(contentsOf: item.url) {
                Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        case .audio:
            Text("Audio file").font(.system(size: 11))
        case .text:
            if let text = try? String(contentsOf: item.url, encoding: .utf8) {
                Text(String(text.prefix(4000))).font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
            }
        case .all:
            EmptyView()
        }
    }

    private func prepare(_ item: Item?) { _ = item }

    private func reload() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let roots = [home.appendingPathComponent("AppData/Ai studio/candidate/Generated"),
                     home.appendingPathComponent("AppData/Ai studio/candidate/outputs")]
        let allowed: Set<String> = ["mp4", "mov", "m4v", "png", "jpg", "jpeg", "heic", "webp",
                                    "wav", "mp3", "m4a", "flac", "aiff", "json", "txt", "md"]
        var found: [Item] = []
        for root in roots {
            guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                                         options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in en {
                guard allowed.contains(url.pathExtension.lowercased()) else { continue }
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                found.append(Item(url: url,
                                  size: Int64(values?.fileSize ?? 0),
                                  modified: values?.contentModificationDate ?? .distantPast))
            }
        }
        items = found.sorted { $0.modified > $1.modified }
        status = items.isEmpty ? "No files yet. Generate a video or image first." : ""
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
        case .text: return "doc.text"
        case .all: return "doc"
        }
    }

    private func byteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}