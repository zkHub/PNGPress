import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = CompressionViewModel()
    @State private var isDropTargeted = false

    private let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            HSplitView {
                mainContent
                    .frame(minWidth: 610)
                settingsSidebar
                    .frame(minWidth: 250, idealWidth: 280, maxWidth: 320)
            }
        }
        .task {
            await model.checkTools()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("PNGPress")
                    .font(.title2.weight(.semibold))
                Text("Local PNG compression with pngquant + oxipng")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            toolBadge(
                name: "pngquant",
                found: model.toolStatus.pngquantURL != nil
            )
            toolBadge(
                name: "oxipng",
                found: model.toolStatus.oxipngURL != nil
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var mainContent: some View {
        VStack(spacing: 14) {
            DropZoneView(
                isTargeted: isDropTargeted,
                onChoose: model.chooseImages
            )
            .dropDestination(for: URL.self) { urls, _ in
                model.addURLs(urls)
                return urls.contains { $0.pathExtension.lowercased() == "png" }
            } isTargeted: { targeted in
                isDropTargeted = targeted
            }

            GroupBox {
                if model.items.isEmpty {
                    VStack(spacing: 9) {
                        Image(systemName: "photo")
                            .font(.system(size: 30))
                            .foregroundStyle(.secondary)
                        Text("No PNG Files")
                            .font(.headline)
                        Text("Choose or drop one or more PNG images.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 190)
                } else {
                    List {
                        ForEach(model.items) { item in
                            CompressionRowView(
                                item: item,
                                isCompressing: model.isCompressing,
                                onRemove: { model.remove(item) }
                            )
                        }
                    }
                    .listStyle(.inset)
                    .frame(minHeight: 190)
                }
            } label: {
                HStack {
                    Text("Files")
                    Text("\(model.items.count)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear", action: model.clear)
                        .buttonStyle(.link)
                        .disabled(model.items.isEmpty || model.isCompressing)
                }
            }

            GroupBox("Progress & Log") {
                VStack(spacing: 10) {
                    HStack {
                        ProgressView(value: model.progress)
                        Text("\(model.completedCount)/\(model.items.count)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    LogView(logs: model.logs)
                        .frame(minHeight: 110, idealHeight: 140)
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
    }

    private var settingsSidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            GroupBox("Output") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Output mode", selection: $model.outputMode) {
                        ForEach(OutputMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.radioGroup)

                    if model.outputMode == .archive {
                        Text("Packages all compressed PNGs into one ZIP next to the first source image. Originals stay unchanged.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if model.outputMode == .directory {
                        Button("Choose Output Folder…") {
                            model.chooseOutputDirectory()
                        }
                        Text(model.outputDirectory?.path ?? "No folder selected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("Parameters") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                    parameterRow("Quality", "65–90")
                    parameterRow("Speed", "1")
                    parameterRow("Metadata", "Strip")
                    parameterRow("OxiPNG", "Level 4")
                    parameterRow("OxiPNG strip", "Safe")
                }
                .padding(.top, 4)
            }

            GroupBox("Tools") {
                VStack(alignment: .leading, spacing: 9) {
                    toolPath("pngquant", model.toolStatus.pngquantURL)
                    toolPath("oxipng", model.toolStatus.oxipngURL)
                    HStack {
                        Button("Check Again") {
                            Task { await model.checkTools() }
                        }
                        .disabled(model.isCheckingTools || model.isCompressing)

                        if !model.toolStatus.isReady {
                            Button("Copy Install Command") {
                                model.copyInstallCommand()
                            }
                        }
                    }
                    if !model.toolStatus.isReady {
                        Text("Install with Homebrew:\nbrew install pngquant oxipng")
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                summary
                Button {
                    Task { await model.compressAll() }
                } label: {
                    if model.isCompressing {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Start Compression")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.canStart)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Total")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(byteFormatter.string(fromByteCount: model.totalOriginalBytes))
                .font(.headline.monospacedDigit())
            if let compressed = model.totalCompressedBytes {
                Text("Compressed: \(byteFormatter.string(fromByteCount: compressed))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func toolBadge(name: String, found: Bool) -> some View {
        Label(name, systemImage: found ? "checkmark.circle.fill" : "xmark.circle.fill")
            .font(.caption)
            .foregroundStyle(found ? .green : .red)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.quaternary, in: Capsule())
    }

    private func parameterRow(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .monospaced))
        }
    }

    private func toolPath(_ name: String, _ url: URL?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(
                name,
                systemImage: url == nil ? "xmark.circle" : "checkmark.circle"
            )
            .foregroundStyle(url == nil ? .red : .primary)
            Text(url?.path ?? "Not found")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .frame(width: 1080, height: 720)
    }
}
