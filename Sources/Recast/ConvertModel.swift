import AppKit
import Observation

@MainActor
@Observable
final class ConvertModel {
    struct Message: Equatable {
        var text: String
        var isWarning = false
    }

    private(set) var files: [URL] = []
    private(set) var failures: [URL: String] = [:]
    private(set) var codecs: [URL: String] = [:]
    private(set) var message: Message?

    private(set) var isWorking = false
    private(set) var isCancelling = false
    private(set) var current: URL?
    private(set) var progress = (position: 0, total: 0)

    var format: PhotoFormat {
        didSet { defaults.set(format.rawValue, forKey: Keys.format) }
    }
    var jpegQuality: Double {
        didSet { defaults.set(jpegQuality, forKey: Keys.jpegQuality) }
    }
    /// Where converted files go. Nil means beside each original.
    var destination: URL? {
        didSet { defaults.set(destination?.path(percentEncoded: false), forKey: Keys.destination) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var task: Task<Void, Never>?

    private enum Keys {
        static let format = "photoFormat"
        static let jpegQuality = "jpegQuality"
        static let destination = "destinationDir"
    }

    private enum Defaults {
        static let format: PhotoFormat = .jpeg
        static let jpegQuality = 0.9
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        format = defaults.string(forKey: Keys.format).flatMap(PhotoFormat.init) ?? Defaults.format
        jpegQuality = defaults.object(forKey: Keys.jpegQuality) as? Double ?? Defaults.jpegQuality
        // A remembered folder that was since moved or deleted falls back to beside the originals.
        var isDirectory: ObjCBool = false
        if let path = defaults.string(forKey: Keys.destination),
           FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
            destination = URL(filePath: path, directoryHint: .isDirectory)
        }
    }

    var status: String? {
        guard isWorking else { return nil }
        return isCancelling ? "Cancelling…" : "Converting \(progress.position) of \(progress.total)…"
    }

    var hasCustomSettings: Bool {
        format != Defaults.format
            || (jpegQuality * 100).rounded() != (Defaults.jpegQuality * 100).rounded()
            || destination != nil
    }

    /// Adds the photos and videos among `urls` to the list and returns how many were added.
    /// Files already in the list are ignored, and anything else is reported as skipped.
    @discardableResult
    func add(_ urls: [URL]) -> Int {
        guard !isWorking else { return 0 }
        let supported = urls.filter { MediaKind($0) != nil }
        var seen = Set(files)
        let added = supported.filter { seen.insert($0).inserted }
        files += added

        let skipped = urls.filter { MediaKind($0) == nil }
        message = switch skipped.count {
        case 0: nil
        case 1: Message(text: "Skipped \(skipped[0].lastPathComponent). Recast accepts HEIC, HEIF, MOV, and MP4 files.")
        default: Message(text: "Skipped \(Self.count(skipped.count)). Recast accepts HEIC, HEIF, MOV, and MP4 files.")
        }
        probeCodecs(added)
        return added.count
    }

    func remove(_ urls: Set<URL>) {
        guard !isWorking else { return }
        files.removeAll { urls.contains($0) }
        for url in urls {
            failures[url] = nil
            codecs[url] = nil
        }
        message = nil
    }

    func clear() {
        remove(Set(files))
    }

    func pickFiles() {
        guard !isWorking else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = MediaKind.photoTypes + MediaKind.videoTypes
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func pickDestination() {
        guard !isWorking else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK { destination = panel.url }
    }

    func restoreDefaults() {
        guard !isWorking else { return }
        format = Defaults.format
        jpegQuality = Defaults.jpegQuality
        destination = nil
        defaults.removeObject(forKey: Keys.format)
        defaults.removeObject(forKey: Keys.jpegQuality)
        defaults.removeObject(forKey: Keys.destination)
    }

    func convert() {
        guard !files.isEmpty, !isWorking else { return }
        isWorking = true
        isCancelling = false
        progress = (1, files.count)
        failures = [:]
        message = nil

        let queue = files, format = format, quality = jpegQuality, destination = destination
        task = Task.detached(priority: .userInitiated) { [weak self] in
            var converted = 0
            var cancelled = false
            for (index, url) in queue.enumerated() {
                if Task.isCancelled {
                    cancelled = true
                    break
                }
                await self?.start(url, position: index + 1)
                do {
                    if MediaKind(url) == .video {
                        try await Converter.convertVideo(url, to: destination)
                    } else {
                        try Converter.convertPhoto(url, to: destination, format: format, quality: quality)
                    }
                    converted += 1
                    await self?.finish(url, failure: nil)
                } catch {
                    if Task.isCancelled {
                        cancelled = true
                        break
                    }
                    await self?.finish(url, failure: error.localizedDescription)
                }
            }
            await self?.end(converted: converted, cancelled: cancelled)
        }
    }

    func cancel() {
        guard isWorking else { return }
        isCancelling = true
        task?.cancel()
    }

    private func start(_ url: URL, position: Int) {
        current = url
        progress.position = position
    }

    private func finish(_ url: URL, failure: String?) {
        if let failure {
            failures[url] = failure
        } else {
            files.removeAll { $0 == url }
            codecs[url] = nil
        }
    }

    private func end(converted: Int, cancelled: Bool) {
        let total = progress.total
        isWorking = false
        isCancelling = false
        current = nil
        task = nil
        message = if cancelled {
            Message(text: "Cancelled after converting \(converted) of \(total).")
        } else if failures.isEmpty {
            Message(text: "Converted \(Self.count(converted)).")
        } else {
            Message(text: "\(Self.count(failures.count)) couldn’t be converted.", isWarning: true)
        }
    }

    private static func count(_ files: Int) -> String {
        files == 1 ? "1 file" : "\(files) files"
    }

    private func probeCodecs(_ urls: [URL]) {
        let videos = urls.filter { MediaKind($0) == .video }
        guard !videos.isEmpty else { return }
        Task {
            for url in videos {
                guard let name = await Converter.codecName(of: url) else { continue }
                // The file may have been removed while it was being probed.
                if files.contains(url) { codecs[url] = name }
            }
        }
    }
}
