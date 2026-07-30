import Foundation

struct ToolLocator {
    private let commonDirectories = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/opt/local/bin",
        "/usr/bin",
        "/bin"
    ]

    func locateTools() async -> ToolStatus {
        async let pngquant = locate("pngquant")
        async let oxipng = locate("oxipng")
        return await ToolStatus(pngquantURL: pngquant, oxipngURL: oxipng)
    }

    private func locate(_ name: String) async -> URL? {
        let fileManager = FileManager.default
        let environmentPaths = ProcessInfo.processInfo.environment["PATH"]?
            .split(separator: ":")
            .map(String.init) ?? []

        for directory in commonDirectories + environmentPaths {
            let candidate = URL(fileURLWithPath: directory)
                .appendingPathComponent(name)
            if fileManager.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }

        return await locateUsingLoginShell(name)
    }

    private func locateUsingLoginShell(_ name: String) async -> URL? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let output = Pipe()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-lc", "command -v \(name)"]
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice

                do {
                    try process.run()
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    let path = String(decoding: data, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard process.terminationStatus == 0, !path.isEmpty,
                          FileManager.default.isExecutableFile(atPath: path)
                    else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: URL(fileURLWithPath: path))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
