import SwiftUI

struct ContentView: View {
    @Bindable var model: ConvertModel
    @State private var selection: Set<URL> = []
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            fileList
            Divider()
            settings
        }
        .disabled(model.isWorking)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .navigationSubtitle(subtitle)
        .toolbar {
            Button("Add Files…", systemImage: "plus", action: model.pickFiles)
                .disabled(model.isWorking)
        }
    }

    private var subtitle: String {
        switch model.files.count {
        case 0: ""
        case 1: "1 file"
        case let count: "\(count) files"
        }
    }

    private var fileList: some View {
        List(model.files, id: \.self, selection: $selection) { url in
            FileRow(
                url: url,
                codec: model.codecs[url],
                failure: model.failures[url],
                isConverting: model.current == url
            )
        }
        .contextMenu(forSelectionType: URL.self) { urls in
            if !urls.isEmpty {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(Array(urls)) }
                Button("Remove") { model.remove(urls) }
            }
        }
        .onDeleteCommand { model.remove(selection) }
        .overlay {
            if model.files.isEmpty {
                ContentUnavailableView {
                    Label("Drop Photos and Videos", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("HEIC photos become JPEG or PNG.\nHEVC and ProRes videos become H.264 MP4.")
                } actions: {
                    Button("Choose Files…", action: model.pickFiles)
                }
            }
        }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(.tint, lineWidth: 3)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls) > 0
        } isTargeted: { isTargeted = $0 }
    }

    private var settings: some View {
        Form {
            Picker("Photo format", selection: $model.format) {
                ForEach(PhotoFormat.allCases) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)

            if model.format == .jpeg {
                LabeledContent("JPEG quality") {
                    Slider(value: $model.jpegQuality, in: 0.1...1)
                        .labelsHidden()
                        .frame(maxWidth: 200)
                    Text(model.jpegQuality, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }

            LabeledContent("Save to") {
                Menu {
                    Button("Next to Originals") { model.destination = nil }
                    Button("Choose Folder…", action: model.pickDestination)
                } label: {
                    if let destination = model.destination {
                        Label(destination.lastPathComponent, systemImage: "folder")
                    } else {
                        Text("Next to Originals")
                    }
                }
                .fixedSize()
                .help(model.destination?.path(percentEncoded: false) ?? "Each file is saved beside its original")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let status = model.status {
                Text(status)
                    .foregroundStyle(.secondary)
            } else if let message = model.message {
                if message.isWarning {
                    Label(message.text, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else {
                    Text(message.text)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if model.isWorking {
                Button("Cancel", action: model.cancel)
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.isCancelling)
            } else {
                if model.hasCustomSettings {
                    Button("Restore Defaults", action: model.restoreDefaults)
                }
                Button("Convert", action: model.convert)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.files.isEmpty)
            }
        }
        .lineLimit(1)
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

private struct FileRow: View {
    let url: URL
    let codec: String?
    let failure: String?
    let isConverting: Bool

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if isConverting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: MediaKind(url)?.systemImage ?? "doc")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let failure {
                    Text(failure)
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }

            Spacer()

            if let codec {
                Text(codec)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .help(url.path(percentEncoded: false))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ContentView(model: ConvertModel())
        .frame(width: 560, height: 520)
}
