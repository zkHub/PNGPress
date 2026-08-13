import Foundation

struct CompressionResult {
    let outputURL: URL
    let compressedBytes: Int64
    let pngquantMessage: String
    let oxipngMessage: String
}

enum CompressionError: LocalizedError {
    case invalidPNG
    case commandFailed(tool: String, status: Int32, output: String)
    case missingFileSize
    case emptyArchive

    var errorDescription: String? {
        switch self {
        case .invalidPNG:
            "The selected file is not a valid PNG image."
        case let .commandFailed(tool, status, output):
            "\(tool) exited with status \(status). \(output)"
        case .missingFileSize:
            "Could not read the compressed file size."
        case .emptyArchive:
            "No compressed images were available to package."
        }
    }
}

struct PNGCompressionService {
    func compress(
        sourceURL: URL,
        outputMode: OutputMode,
        outputDirectory: URL?,
        tools: ToolStatus
    ) async throws -> CompressionResult {
        guard let pngquantURL = tools.pngquantURL,
              let oxipngURL = tools.oxipngURL
        else {
            throw CompressionError.commandFailed(
                tool: "Tool check",
                status: -1,
                output: "pngquant and oxipng must both be installed."
            )
        }

        return try await runOffMain {
            let sourceAccess = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if sourceAccess { sourceURL.stopAccessingSecurityScopedResource() }
            }

            guard Self.hasPNGSignature(sourceURL) else {
                throw CompressionError.invalidPNG
            }

            let destinationDirectory: URL
            switch outputMode {
            case .overwrite:
                destinationDirectory = sourceURL.deletingLastPathComponent()
            case .archive, .directory:
                guard let outputDirectory else {
                    throw CocoaError(.fileNoSuchFile)
                }
                destinationDirectory = outputDirectory
            }

            let directoryAccess = destinationDirectory.startAccessingSecurityScopedResource()
            defer {
                if directoryAccess {
                    destinationDirectory.stopAccessingSecurityScopedResource()
                }
            }

            let fileManager = FileManager.default
            try fileManager.createDirectory(
                at: destinationDirectory,
                withIntermediateDirectories: true
            )

            let temporaryURL = destinationDirectory
                .appendingPathComponent(".pngpress-\(UUID().uuidString)")
                .appendingPathExtension("png")
            defer { try? fileManager.removeItem(at: temporaryURL) }

            let pngquantMessage: String
            do {
                pngquantMessage = try Self.run(
                    executable: pngquantURL,
                    arguments: [
                        "--quality=65-90",
                        "--speed=1",
                        "--strip",
                        "--force",
                        "--output", temporaryURL.path,
                        sourceURL.path
                    ],
                    name: "pngquant"
                )
            } catch CompressionError.commandFailed(let tool, let status, _)
                where tool == "pngquant" && status == 99 {
                if fileManager.fileExists(atPath: temporaryURL.path) {
                    try fileManager.removeItem(at: temporaryURL)
                }
                try fileManager.copyItem(at: sourceURL, to: temporaryURL)
                pngquantMessage = "Color quantization was skipped because it would fall below quality 65; applied lossless OxiPNG only."
            }

            let oxipngMessage = try Self.run(
                executable: oxipngURL,
                arguments: [
                    "-o", "4",
                    "--strip", "safe",
                    temporaryURL.path
                ],
                name: "oxipng"
            )

            let destinationURL: URL
            if outputMode == .overwrite {
                destinationURL = sourceURL
            } else {
                destinationURL = Self.availableDestination(
                    named: sourceURL.lastPathComponent,
                    in: destinationDirectory
                )
            }

            if fileManager.fileExists(atPath: destinationURL.path) {
                _ = try fileManager.replaceItemAt(
                    destinationURL,
                    withItemAt: temporaryURL
                )
            } else {
                try fileManager.moveItem(at: temporaryURL, to: destinationURL)
            }

            let values = try destinationURL.resourceValues(forKeys: [.fileSizeKey])
            guard let fileSize = values.fileSize else {
                throw CompressionError.missingFileSize
            }

            return CompressionResult(
                outputURL: destinationURL,
                compressedBytes: Int64(fileSize),
                pngquantMessage: pngquantMessage,
                oxipngMessage: oxipngMessage
            )
        }
    }

    func createArchive(
        from directory: URL,
        in destinationDirectory: URL
    ) async throws -> URL {
        try await runOffMain {
            let fileManager = FileManager.default
            let contents = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            )
            guard !contents.isEmpty else {
                throw CompressionError.emptyArchive
            }

            let destinationAccess = destinationDirectory.startAccessingSecurityScopedResource()
            defer {
                if destinationAccess {
                    destinationDirectory.stopAccessingSecurityScopedResource()
                }
            }

            let archiveURL = Self.availableDestination(
                named: "PNGPress-Compressed.zip",
                in: destinationDirectory
            )
            let temporaryArchiveURL = destinationDirectory
                .appendingPathComponent(".pngpress-\(UUID().uuidString)")
                .appendingPathExtension("zip")
            defer { try? fileManager.removeItem(at: temporaryArchiveURL) }

            _ = try Self.run(
                executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                arguments: [
                    "-c", "-k", "--norsrc",
                    directory.path,
                    temporaryArchiveURL.path
                ],
                name: "ditto"
            )
            try fileManager.moveItem(at: temporaryArchiveURL, to: archiveURL)
            return archiveURL
        }
    }

    private func runOffMain<T>(_ operation: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try operation() })
            }
        }
    }

    private static func run(
        executable: URL,
        arguments: [String],
        name: String
    ) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output

        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let message = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else {
            throw CompressionError.commandFailed(
                tool: name,
                status: process.terminationStatus,
                output: message.isEmpty ? "No diagnostic output." : message
            )
        }
        return message
    }

    private static func hasPNGSignature(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let signature = try? handle.read(upToCount: 8)
        return signature == Data([137, 80, 78, 71, 13, 10, 26, 10])
    }

    private static func availableDestination(
        named fileName: String,
        in directory: URL
    ) -> URL {
        let fileManager = FileManager.default
        let proposed = directory.appendingPathComponent(fileName)

        if !fileManager.fileExists(atPath: proposed.path) {
            return proposed
        }

        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var index = 2
        while true {
            let candidateName = ext.isEmpty
                ? "\(base)-\(index)"
                : "\(base)-\(index).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }
}
