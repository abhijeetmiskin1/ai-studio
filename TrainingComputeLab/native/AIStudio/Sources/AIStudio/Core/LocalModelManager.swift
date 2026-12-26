import AppKit
import Foundation

/// Resolves on-disk model locations across LM Studio (`~/.lmstudio/models`) and
/// AI Studio (`~/AppData/Ai studio/ExternalModels`), imports user-downloaded
/// `.gguf` files or MLX/Safetensors model folders, reveals them in Finder, and
/// safely moves models to macOS Trash.
enum LocalModelManager {
    enum ImportMode: String, CaseIterable, Identifiable {
        case move = "Move (no extra space)"
        case copy = "Copy (keep original)"
        case symlink = "Symlink (reference in place)"
        var id: String { rawValue }
    }

    struct DiskLocation: Identifiable, Hashable {
        let folderURL: URL
        let primaryFileURL: URL?
        let sizeBytes: Int64
        let fileCount: Int
        let format: String
        let storeName: String

        var id: String { folderURL.path }
        var displayPath: String { (primaryFileURL ?? folderURL).path }
        var formattedSize: String {
            ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
        }
    }

    enum ManagerError: LocalizedError {
        case invalidSelection(String)
        case destinationExists(String)
        case unsafeDeleteTarget(String)
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidSelection(let msg): return msg
            case .destinationExists(let msg): return msg
            case .unsafeDeleteTarget(let msg): return msg
            case .ioFailed(let msg): return msg
            }
        }
    }

    static var lmStudioModelsRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".lmstudio/models", isDirectory: true)
    }

    static var externalModelsRoot: URL {
        StudioPaths.externalModelsRoot
    }

    /// Scans `~/.lmstudio/models` (including `local-imports/`) and `ExternalModels` so
    /// newly added/imported models appear immediately in Live Models even before LM Studio rescans.
    static func discoverLocalModels() -> [StudioModel] {
        let fm = FileManager.default
        var results: [StudioModel] = []
        var seen = Set<String>()
        let root = lmStudioModelsRoot
        guard fm.fileExists(atPath: root.path), let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return results }

        for case let url as URL in enumerator {
            let relDepth = url.pathComponents.count - root.pathComponents.count
            if relDepth > 4 {
                enumerator.skipDescendants()
                continue
            }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir && relDepth >= 1 else { continue }
            guard let contents = try? fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            let ggufs = contents.filter { $0.pathExtension.lowercased() == "gguf" }
            let hasMLX = contents.contains(where: { $0.lastPathComponent == "config.json" })
                && contents.contains(where: { $0.pathExtension.lowercased() == "safetensors" })
            guard !ggufs.isEmpty || hasMLX else { continue }

            let relPath = url.path.replacingOccurrences(of: root.path + "/", with: "")
            let publisher = relPath.split(separator: "/").first.map(String.init) ?? "local"
            let modelID: String
            if relPath.hasPrefix("local-imports/") || hasMLX {
                modelID = relPath
            } else if let firstGGUF = ggufs.first {
                let stem = firstGGUF.deletingPathExtension().lastPathComponent
                modelID = "\(relPath)/\(stem)"
            } else {
                modelID = relPath
            }
            let key = modelID.lowercased()
            guard seen.insert(key).inserted else { continue }
            results.append(StudioModel(
                id: modelID,
                state: "not-loaded",
                type: "llm",
                arch: hasMLX ? "mlx" : "gguf",
                quantization: nil,
                maxContext: nil,
                publisher: publisher
            ))
            enumerator.skipDescendants()
        }
        return results
    }

    static var localImportsRoot: URL {
        lmStudioModelsRoot.appendingPathComponent("local-imports", isDirectory: true)
    }

    /// Normalize a model ID or directory/file name for fuzzy matching across
    /// publisher prefixes, hyphens, dots, and case differences.
    static func normalize(_ text: String) -> String {
        let base = text.split(separator: "/").last.map(String.init) ?? text
        let stripped = base
            .replacingOccurrences(of: ".gguf", with: "", options: .caseInsensitive)
            .lowercased()
        return stripped.unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    /// Find the on-disk location for a given model ID across LM Studio and ExternalModels.
    static func locate(modelID: String) -> DiskLocation? {
        let fm = FileManager.default
        let targetNorm = normalize(modelID)
        let targetLower = modelID.lowercased()
        let targetTail = (modelID.split(separator: "/").last.map(String.init) ?? modelID).lowercased()

        let roots: [(URL, String)] = [
            (lmStudioModelsRoot, "LM Studio"),
            (externalModelsRoot, "ExternalModels"),
        ]

        var bestMatch: (score: Int, location: DiskLocation)?

        for (root, storeName) in roots {
            guard fm.fileExists(atPath: root.path) else { continue }
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            var candidateFolders: [URL] = []
            for case let url as URL in enumerator {
                let relDepth = url.pathComponents.count - root.pathComponents.count
                if relDepth > 3 {
                    enumerator.skipDescendants()
                    continue
                }
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir && relDepth >= 2 {
                    candidateFolders.append(url)
                }
            }

            for folder in candidateFolders {
                guard let contents = try? fm.contentsOfDirectory(
                    at: folder,
                    includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                let ggufs = contents.filter { $0.pathExtension.lowercased() == "gguf" }
                let safetensors = contents.filter { $0.pathExtension.lowercased() == "safetensors" }
                guard !ggufs.isEmpty || !safetensors.isEmpty else { continue }

                let folderName = folder.lastPathComponent
                let relPath = folder.path.replacingOccurrences(of: root.path + "/", with: "").lowercased()
                let folderNorm = normalize(folderName)
                let primaryGGUF = ggufs.first
                let ggufNorm = primaryGGUF.map { normalize($0.lastPathComponent) } ?? ""

                var score = 0
                if relPath == targetLower || folderName.lowercased() == targetTail {
                    score = 100
                } else if folderNorm == targetNorm || ggufNorm == targetNorm {
                    score = 90
                } else if !targetNorm.isEmpty && (folderNorm.contains(targetNorm) || targetNorm.contains(folderNorm)) {
                    score = 70
                } else if !targetNorm.isEmpty && !ggufNorm.isEmpty && (ggufNorm.contains(targetNorm) || targetNorm.contains(ggufNorm)) {
                    score = 65
                }

                guard score > 0 else { continue }
                if let current = bestMatch, current.score >= score { continue }

                let (totalBytes, fileCount) = measureFolder(folder)
                let format: String
                if !ggufs.isEmpty {
                    format = "GGUF"
                } else if contents.contains(where: { $0.lastPathComponent == "config.json" }) {
                    format = "MLX / Safetensors"
                } else {
                    format = "Safetensors"
                }

                let loc = DiskLocation(
                    folderURL: folder,
                    primaryFileURL: primaryGGUF,
                    sizeBytes: totalBytes,
                    fileCount: fileCount,
                    format: format,
                    storeName: storeName
                )
                bestMatch = (score, loc)
            }
        }

        return bestMatch?.location
    }

    static func measureFolder(_ folder: URL) -> (Int64, Int) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .totalFileSizeKey],
            options: []
        ) else { return (0, 0) }
        var total: Int64 = 0
        var count = 0
        for case let url as URL in enumerator {
            if url.lastPathComponent.hasPrefix(".") { continue }
            let resolved = url.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: resolved.path, isDirectory: &isDir), !isDir.boolValue else { continue }
            if let attrs = try? fm.attributesOfItem(atPath: resolved.path),
               let size = attrs[.size] as? NSNumber {
                total += size.int64Value
                count += 1
            } else if let vals = try? resolved.resourceValues(forKeys: [.fileSizeKey]),
                      let size = vals.fileSize {
                total += Int64(size)
                count += 1
            }
        }
        return (total, count)
    }

    /// Import a downloaded `.gguf` file or MLX/Safetensors model folder into
    /// `~/.lmstudio/models/local-imports/<modelName>/` so LM Studio and AI Studio
    /// detect it immediately.
    @discardableResult
    static func importModel(from sourceURL: URL, customName: String? = nil, mode: ImportMode = .move) throws -> DiskLocation {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir) else {
            throw ManagerError.invalidSelection("Selected path no longer exists.")
        }

        let rawName: String
        if let custom = customName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            rawName = custom
        } else {
            rawName = sourceURL.deletingPathExtension().lastPathComponent
        }
        let safeName = rawName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !safeName.isEmpty else {
            throw ManagerError.invalidSelection("Model name cannot be empty.")
        }

        try fm.createDirectory(at: localImportsRoot, withIntermediateDirectories: true)
        let destFolder = localImportsRoot.appendingPathComponent(safeName, isDirectory: true)

        if isDir.boolValue {
            // Verify folder contains model weights
            let files = (try? fm.contentsOfDirectory(at: sourceURL, includingPropertiesForKeys: nil)) ?? []
            let hasWeights = files.contains {
                let ext = $0.pathExtension.lowercased()
                return ext == "gguf" || ext == "safetensors"
            }
            guard hasWeights else {
                throw ManagerError.invalidSelection("Selected folder has no .gguf or .safetensors weight files.")
            }
            if fm.fileExists(atPath: destFolder.path) {
                throw ManagerError.destinationExists("A model named \"\(safeName)\" already exists in local-imports.")
            }
            do {
                switch mode {
                case .move:
                    try fm.moveItem(at: sourceURL, to: destFolder)
                case .copy:
                    try fm.copyItem(at: sourceURL, to: destFolder)
                case .symlink:
                    try fm.createSymbolicLink(at: destFolder, withDestinationURL: sourceURL)
                }
            } catch {
                throw ManagerError.ioFailed(error.localizedDescription)
            }
        } else {
            guard sourceURL.pathExtension.lowercased() == "gguf" else {
                throw ManagerError.invalidSelection("Single-file import requires a .gguf file (or choose a model folder for MLX/Safetensors).")
            }
            try fm.createDirectory(at: destFolder, withIntermediateDirectories: true)
            let destFile = destFolder.appendingPathComponent(sourceURL.lastPathComponent)
            if fm.fileExists(atPath: destFile.path) {
                throw ManagerError.destinationExists("File \(sourceURL.lastPathComponent) already exists in local-imports/\(safeName).")
            }
            do {
                switch mode {
                case .move:
                    try fm.moveItem(at: sourceURL, to: destFile)
                case .copy:
                    try fm.copyItem(at: sourceURL, to: destFile)
                case .symlink:
                    try fm.createSymbolicLink(at: destFile, withDestinationURL: sourceURL)
                }
            } catch {
                throw ManagerError.ioFailed(error.localizedDescription)
            }
        }

        let (bytes, count) = measureFolder(destFolder)
        let gguf = (try? fm.contentsOfDirectory(at: destFolder, includingPropertiesForKeys: nil))?
            .first(where: { $0.pathExtension.lowercased() == "gguf" })
        return DiskLocation(
            folderURL: destFolder,
            primaryFileURL: gguf,
            sizeBytes: bytes,
            fileCount: count,
            format: gguf != nil ? "GGUF" : "MLX / Safetensors",
            storeName: "LM Studio (local-imports)"
        )
    }

    /// Safely move a model directory to macOS Trash (reversible).
    static func trashModel(_ location: DiskLocation) throws {
        let fm = FileManager.default
        let target = location.folderURL.standardizedFileURL
        let protectedRoots = [
            lmStudioModelsRoot.standardizedFileURL.path,
            externalModelsRoot.standardizedFileURL.path,
            localImportsRoot.standardizedFileURL.path,
            externalModelsRoot.appendingPathComponent("LLM").standardizedFileURL.path,
            externalModelsRoot.appendingPathComponent("Video").standardizedFileURL.path,
        ]
        guard !protectedRoots.contains(target.path) else {
            throw ManagerError.unsafeDeleteTarget("Refusing to delete a root models folder.")
        }
        let allowedParent = target.path.hasPrefix(lmStudioModelsRoot.standardizedFileURL.path + "/")
            || target.path.hasPrefix(externalModelsRoot.standardizedFileURL.path + "/")
        guard allowedParent else {
            throw ManagerError.unsafeDeleteTarget("Model path is outside managed model roots.")
        }
        do {
            try fm.trashItem(at: target, resultingItemURL: nil)
        } catch {
            throw ManagerError.ioFailed(error.localizedDescription)
        }
    }

    /// Copy a model folder to a user-chosen destination (e.g. `/Users/Shared` or an external drive)
    /// so it can be shared with another macOS user account or backed up.
    static func exportModel(_ location: DiskLocation, toDirectory destinationRoot: URL) throws -> URL {
        let fm = FileManager.default
        let folderName = location.folderURL.lastPathComponent
        var dest = destinationRoot.appendingPathComponent(folderName, isDirectory: true)
        var n = 2
        while fm.fileExists(atPath: dest.path) {
            dest = destinationRoot.appendingPathComponent("\(folderName)-\(n)", isDirectory: true)
            n += 1
        }
        do {
            try fm.copyItem(at: location.folderURL.resolvingSymlinksInPath(), to: dest)
            // Make copied folder world-readable so another macOS user account can import/read it.
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            if let en = fm.enumerator(at: dest, includingPropertiesForKeys: [.isDirectoryKey]) {
                for case let item as URL in en {
                    let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    try? fm.setAttributes([.posixPermissions: isDir ? 0o755 : 0o644], ofItemAtPath: item.path)
                }
            }
            return dest
        } catch {
            throw ManagerError.ioFailed(error.localizedDescription)
        }
    }

    @MainActor
    static func revealInFinder(_ location: DiskLocation) {
        let folder = location.folderURL.resolvingSymlinksInPath()
        let target = (location.primaryFileURL ?? location.folderURL).resolvingSymlinksInPath()
        // Open the folder directly inside Finder (works even inside hidden ~/.lmstudio)
        // and select the exact weight file inside that window.
        let selected = NSWorkspace.shared.selectFile(target.path, inFileViewerRootedAtPath: folder.path)
        if !selected {
            NSWorkspace.shared.open(folder)
        }
    }

    @MainActor
    static func openModelsRoot() {
        let root = lmStudioModelsRoot
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(root)
    }
}
