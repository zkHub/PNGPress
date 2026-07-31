import Foundation

struct CompressionItem: Identifiable {
    enum Status: Equatable {
        case waiting
        case compressing
        case succeeded
        case failed(String)

        var label: String {
            switch self {
            case .waiting: "Waiting"
            case .compressing: "Compressing"
            case .succeeded: "Done"
            case .failed: "Failed"
            }
        }
    }

    let id = UUID()
    let sourceURL: URL
    var originalBytes: Int64
    var compressedBytes: Int64?
    var outputURL: URL?
    var status: Status = .waiting

    var savedFraction: Double? {
        guard let compressedBytes, originalBytes > 0 else { return nil }
        return 1 - (Double(compressedBytes) / Double(originalBytes))
    }
}

enum OutputMode: String, CaseIterable, Identifiable {
    case archive
    case overwrite
    case directory

    var id: Self { self }

    var title: String {
        switch self {
        case .archive: "ZIP in original folder"
        case .overwrite: "Overwrite originals"
        case .directory: "Output to folder"
        }
    }
}

struct ToolStatus: Equatable {
    let pngquantURL: URL?
    let oxipngURL: URL?

    var isReady: Bool {
        pngquantURL != nil && oxipngURL != nil
    }
}
