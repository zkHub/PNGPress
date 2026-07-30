import SwiftUI

struct CompressionRowView: View {
    let item: CompressionItem
    let isCompressing: Bool
    let onRemove: () -> Void

    private let formatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter
    }()

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.sourceURL.lastPathComponent)
                    .lineLimit(1)
                    .help(item.sourceURL.path)
                Text(item.sourceURL.deletingLastPathComponent().path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            sizeColumn(title: "Original", value: format(item.originalBytes))
            sizeColumn(
                title: "Compressed",
                value: item.compressedBytes.map(format) ?? "—"
            )
            sizeColumn(title: "Saved", value: savedText)
                .foregroundStyle(savedColor)

            Button(role: .destructive, action: onRemove) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(isCompressing)
            .help("Remove from list")
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch item.status {
        case .waiting:
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
        case .compressing:
            ProgressView()
                .controlSize(.small)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case let .failed(message):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .help(message)
        }
    }

    private func sizeColumn(title: String, value: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .monospaced))
        }
        .frame(width: 100, alignment: .trailing)
    }

    private var savedText: String {
        guard let saved = item.savedFraction else { return "—" }
        return saved.formatted(.percent.precision(.fractionLength(1)))
    }

    private var savedColor: Color {
        guard let saved = item.savedFraction else { return .primary }
        return saved >= 0 ? .green : .orange
    }

    private func format(_ bytes: Int64) -> String {
        formatter.string(fromByteCount: bytes)
    }
}
