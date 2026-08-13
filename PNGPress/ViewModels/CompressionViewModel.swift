import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class CompressionViewModel: ObservableObject {
    @Published var items: [CompressionItem] = []
    @Published var outputMode: OutputMode = .archive
    @Published var outputDirectory: URL?
    @Published var toolStatus = ToolStatus(pngquantURL: nil, oxipngURL: nil)
    @Published var isCheckingTools = false
    @Published var isCompressing = false
    @Published var completedCount = 0
    @Published var logs: [String] = []

    private let toolLocator = ToolLocator()
    private let compressionService = PNGCompressionService()

    var progress: Double {
        guard !items.isEmpty else { return 0 }
        return Double(completedCount) / Double(items.count)
    }

    var canStart: Bool {
        !items.isEmpty
            && toolStatus.isReady
            && !isCompressing
            && (outputMode != .directory || outputDirectory != nil)
    }

    var totalOriginalBytes: Int64 {
        items.reduce(0) { $0 + $1.originalBytes }
    }

    var totalCompressedBytes: Int64? {
        let completed = items.compactMap(\.compressedBytes)
        guard !completed.isEmpty else { return nil }
        return completed.reduce(0, +)
    }

    func checkTools() async {
        isCheckingTools = true
        toolStatus = await toolLocator.locateTools()
        isCheckingTools = false

        if toolStatus.isReady {
            appendLog("Found pngquant and oxipng.")
        } else {
            let missing = [
                toolStatus.pngquantURL == nil ? "pngquant" : nil,
                toolStatus.oxipngURL == nil ? "oxipng" : nil
            ].compactMap { $0 }.joined(separator: ", ")
            appendLog("Missing tools: \(missing).")
        }
    }

    func chooseImages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Add"
        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.folder]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK {
            outputDirectory = panel.url
        }
    }

    func addURLs(_ urls: [URL]) {
        var existing = Set(items.map { $0.sourceURL.standardizedFileURL })
        var added = 0

        for url in urls where url.pathExtension.lowercased() == "png" {
            let normalized = url.standardizedFileURL
            guard !existing.contains(normalized),
                  let values = try? normalized.resourceValues(forKeys: [.fileSizeKey]),
                  let size = values.fileSize
            else { continue }

            items.append(
                CompressionItem(
                    sourceURL: normalized,
                    originalBytes: Int64(size)
                )
            )
            existing.insert(normalized)
            added += 1
        }

        if added > 0 {
            appendLog("Added \(added) PNG file\(added == 1 ? "" : "s").")
        }
    }

    func remove(_ item: CompressionItem) {
        guard !isCompressing else { return }
        items.removeAll { $0.id == item.id }
    }

    func clear() {
        guard !isCompressing else { return }
        items.removeAll()
        completedCount = 0
        appendLog("Cleared the file list.")
    }

    func copyInstallCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            "brew install pngquant oxipng",
            forType: .string
        )
        appendLog("Copied Homebrew install command.")
    }

    func compressAll() async {
        guard canStart else { return }
        isCompressing = true
        completedCount = 0

        let selectedOutputMode = outputMode
        let archiveStagingDirectory: URL?
        if selectedOutputMode == .archive {
            let stagingDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("PNGPress Compressed-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(
                    at: stagingDirectory,
                    withIntermediateDirectories: true
                )
                archiveStagingDirectory = stagingDirectory
            } catch {
                appendLog("Could not prepare archive: \(error.localizedDescription)")
                isCompressing = false
                return
            }
        } else {
            archiveStagingDirectory = nil
        }
        defer {
            if let archiveStagingDirectory {
                try? FileManager.default.removeItem(at: archiveStagingDirectory)
            }
        }

        for index in items.indices {
            if let values = try? items[index].sourceURL.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                items[index].originalBytes = Int64(size)
            }
            items[index].status = .waiting
            items[index].compressedBytes = nil
            items[index].outputURL = nil
        }

        appendLog("Compression started with quality 65–90, speed 1, and OxiPNG level 4.")

        var succeededIndices: [Int] = []

        for index in items.indices {
            let item = items[index]
            items[index].status = .compressing
            do {
                let result = try await compressionService.compress(
                    sourceURL: item.sourceURL,
                    outputMode: selectedOutputMode,
                    outputDirectory: archiveStagingDirectory ?? outputDirectory,
                    tools: toolStatus
                )
                items[index].compressedBytes = result.compressedBytes
                items[index].outputURL = result.outputURL
                items[index].status = .succeeded
                succeededIndices.append(index)
                if selectedOutputMode == .archive {
                    appendLog("Compressed \(item.sourceURL.lastPathComponent) for the ZIP archive.")
                } else {
                    appendLog(
                        "Compressed \(item.sourceURL.lastPathComponent) → \(result.outputURL.path)."
                    )
                }
                if !result.pngquantMessage.isEmpty {
                    appendLog("pngquant: \(result.pngquantMessage)")
                }
                if !result.oxipngMessage.isEmpty {
                    appendLog("oxipng: \(result.oxipngMessage)")
                }
            } catch {
                let message = error.localizedDescription
                items[index].status = .failed(message)
                appendLog("Failed \(item.sourceURL.lastPathComponent): \(message)")
            }
            completedCount += 1
        }

        if let archiveStagingDirectory, !succeededIndices.isEmpty {
            let originalDirectory = items[0].sourceURL.deletingLastPathComponent()
            do {
                let archiveURL = try await compressionService.createArchive(
                    from: archiveStagingDirectory,
                    in: originalDirectory
                )
                for index in succeededIndices {
                    items[index].outputURL = archiveURL
                }
                appendLog("Created ZIP archive → \(archiveURL.path).")
                if !NSWorkspace.shared.open(archiveURL) {
                    appendLog("Could not open ZIP archive automatically.")
                }
            } catch {
                for index in succeededIndices {
                    items[index].status = .failed(error.localizedDescription)
                    items[index].compressedBytes = nil
                    items[index].outputURL = nil
                }
                appendLog("Failed to create ZIP archive: \(error.localizedDescription)")
            }
        }

        isCompressing = false
        appendLog("Compression finished.")
    }

    private func appendLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        logs.append("[\(formatter.string(from: Date()))] \(message)")
    }
}
