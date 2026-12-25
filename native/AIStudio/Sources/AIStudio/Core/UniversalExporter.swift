import AppKit
import Foundation
import UniformTypeIdentifiers

/// Universal, verified macOS exporter for Chat, Image, Video, Audio, Music, and Code assets.
@MainActor
enum UniversalExporter {
    struct ExportOutcome {
        let ok: Bool
        let message: String
        let url: URL?
    }

    enum ChatFormat: String, CaseIterable, Identifiable {
        case markdown = "Markdown (.md)"
        case plainText = "Plain Text (.txt)"
        case json = "JSON (.json)"
        case html = "HTML (.html)"

        var id: String { rawValue }
        var ext: String {
            switch self {
            case .markdown: return "md"
            case .plainText: return "txt"
            case .json: return "json"
            case .html: return "html"
            }
        }
        var utType: UTType {
            switch self {
            case .markdown: return UTType(filenameExtension: "md") ?? .plainText
            case .plainText: return .plainText
            case .json: return .json
            case .html: return .html
            }
        }
    }

    enum ImageFormat: String, CaseIterable, Identifiable {
        case png = "PNG"
        case jpeg = "JPEG"
        case tiff = "TIFF"

        var id: String { rawValue }
        var ext: String {
            switch self {
            case .png: return "png"
            case .jpeg: return "jpg"
            case .tiff: return "tiff"
            }
        }
        var utType: UTType {
            switch self {
            case .png: return .png
            case .jpeg: return .jpeg
            case .tiff: return .tiff
            }
        }
    }

    /// Exports text/markdown/json/html content with editable filename and post-write verification.
    @discardableResult
    static func exportText(
        _ content: String,
        defaultName: String,
        format: ChatFormat
    ) -> ExportOutcome {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(sanitizeFilename(defaultName)).\(format.ext)"
        panel.allowedContentTypes = [format.utType]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let dest = panel.url else {
            return ExportOutcome(ok: false, message: "Export cancelled", url: nil)
        }
        do {
            try content.write(to: dest, atomically: true, encoding: .utf8)
            return verifyWrittenFile(at: dest)
        } catch {
            return ExportOutcome(ok: false, message: "Export failed: \(error.localizedDescription)", url: nil)
        }
    }

    /// Exports an NSImage in PNG, JPEG, or TIFF format with post-write verification.
    @discardableResult
    static func exportImage(
        _ image: NSImage,
        defaultName: String,
        format: ImageFormat = .png
    ) -> ExportOutcome {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(sanitizeFilename(defaultName)).\(format.ext)"
        panel.allowedContentTypes = [format.utType]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else {
            return ExportOutcome(ok: false, message: "Export cancelled", url: nil)
        }
        guard let tiffData = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiffData) else {
            return ExportOutcome(ok: false, message: "Could not encode image data", url: nil)
        }
        let encoded: Data?
        switch format {
        case .png:
            encoded = rep.representation(using: .png, properties: [:])
        case .jpeg:
            encoded = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])
        case .tiff:
            encoded = rep.representation(using: .tiff, properties: [:])
        }
        guard let data = encoded else {
            return ExportOutcome(ok: false, message: "Image conversion failed", url: nil)
        }
        do {
            try data.write(to: dest, options: .atomic)
            return verifyWrittenFile(at: dest)
        } catch {
            return ExportOutcome(ok: false, message: "Export failed: \(error.localizedDescription)", url: nil)
        }
    }

    /// Exports any existing generated file (video, audio, music, image, document) safely with verification.
    @discardableResult
    static func exportExistingFile(
        from sourceURL: URL,
        defaultName: String? = nil
    ) -> ExportOutcome {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            return ExportOutcome(ok: false, message: "Source file not found", url: nil)
        }
        let ext = sourceURL.pathExtension
        let panel = NSSavePanel()
        let base = defaultName ?? sourceURL.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = ext.isEmpty ? sanitizeFilename(base) : "\(sanitizeFilename(base)).\(ext)"
        if let ut = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [ut]
        }
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else {
            return ExportOutcome(ok: false, message: "Export cancelled", url: nil)
        }
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: sourceURL, to: dest)
            return verifyWrittenFile(at: dest)
        } catch {
            return ExportOutcome(ok: false, message: "Export failed: \(error.localizedDescription)", url: nil)
        }
    }

    private static func verifyWrittenFile(at url: URL) -> ExportOutcome {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path),
              let attrs = try? fm.attributesOfFileSystem(forPath: url.deletingLastPathComponent().path),
              let fileAttrs = try? fm.attributesOfItem(atPath: url.path),
              let bytes = (fileAttrs[.size] as? NSNumber)?.int64Value,
              bytes > 0 else {
            return ExportOutcome(ok: false, message: "Export verification failed: file missing or empty", url: nil)
        }
        _ = attrs
        let kb = max(1, bytes / 1024)
        return ExportOutcome(ok: true, message: "Exported \(url.lastPathComponent) (\(kb) KB)", url: url)
    }

    private static func sanitizeFilename(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._- "))
        let cleaned = String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "ai-studio-export" : cleaned
    }
}
