import AVFoundation
import Foundation
import ImageIO
import Testing
@testable import Recast

@Suite("Output naming")
struct OutputNamingTests {
    @Test("An existing file gets the next free number")
    func numbersTakenNames() throws {
        let dir = try TempDir()
        try Data().write(to: dir.file("photo.jpg"))
        try Data().write(to: dir.file("photo 2.jpg"))

        let output = Converter.outputURL(for: dir.file("photo.heic"), in: dir.url, extension: "jpg")

        #expect(output.lastPathComponent == "photo 3.jpg")
    }

    @Test("Without a folder, output goes beside the source")
    func defaultsToSourceFolder() throws {
        let dir = try TempDir()
        let source = try dir.folder("album").appending(path: "photo.heic")

        let output = Converter.outputURL(for: source, in: nil, extension: "jpg")

        #expect(output == source.deletingPathExtension().appendingPathExtension("jpg"))
    }
}

@Suite("Photo conversion")
struct PhotoConversionTests {
    @Test("HEIC converts to the chosen format", arguments: PhotoFormat.allCases)
    func convertsHEIC(format: PhotoFormat) throws {
        let dir = try TempDir()
        let source = dir.file("photo.heic")
        try makeHEIC(at: source, width: 4, height: 2)

        let output = try Converter.convertPhoto(source, to: nil, format: format, quality: 0.9)

        #expect(output == dir.file("photo.\(format.fileExtension)"))
        let image = try #require(CGImageSourceCreateWithURL(output as CFURL, nil))
        #expect(CGImageSourceGetType(image) as String? == format.type.identifier)
        let properties = try imageProperties(of: output)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 4)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 2)
    }

    @Test("A rotated photo is saved upright", arguments: PhotoFormat.allCases)
    func appliesOrientation(format: PhotoFormat) throws {
        let dir = try TempDir()
        let source = dir.file("portrait.heic")
        try makeHEIC(at: source, width: 4, height: 2, orientation: .right)

        let output = try Converter.convertPhoto(source, to: nil, format: format, quality: 0.9)

        let properties = try imageProperties(of: output)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 2)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 4)
        #expect((properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
    }

    @Test("A damaged photo fails without leaving a file behind")
    func damagedPhoto() throws {
        let dir = try TempDir()
        let source = dir.file("broken.heic")
        try Data("not an image".utf8).write(to: source)

        #expect(throws: ConversionError.unreadable) {
            try Converter.convertPhoto(source, to: nil, format: .jpeg, quality: 0.9)
        }
        #expect(dir.contents == ["broken.heic"])
    }

    private func imageProperties(of url: URL) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }
}

@Suite("Video conversion")
struct VideoConversionTests {
    @Test("H.264 and HEVC movies become H.264 MP4", arguments: [AVVideoCodecType.h264, .hevc])
    func convertsMovie(codec: AVVideoCodecType) async throws {
        let dir = try TempDir()
        let source = dir.file("clip.mov")
        try await makeMovie(at: source, codec: codec)

        let output = try await Converter.convertVideo(source, to: nil)

        #expect(output == dir.file("clip.mp4"))
        #expect(await Converter.codecName(of: output) == "H.264")
        let tracks = try await AVURLAsset(url: output).loadTracks(withMediaType: .video)
        let size = try await #require(tracks.first).load(.naturalSize)
        #expect(size == CGSize(width: 128, height: 128))
    }

    @Test("Codec names are short, and non-videos have none")
    func codecNames() async throws {
        let dir = try TempDir()
        try await makeMovie(at: dir.file("h264.mov"), codec: .h264)
        try await makeMovie(at: dir.file("hevc.mov"), codec: .hevc)
        try Data("not a movie".utf8).write(to: dir.file("fake.mov"))

        #expect(await Converter.codecName(of: dir.file("h264.mov")) == "H.264")
        #expect(await Converter.codecName(of: dir.file("hevc.mov")) == "HEVC")
        #expect(await Converter.codecName(of: dir.file("fake.mov")) == nil)
    }

    @Test("A damaged movie fails without leaving a file behind")
    func damagedMovie() async throws {
        let dir = try TempDir()
        let source = dir.file("broken.mov")
        try Data("not a movie".utf8).write(to: source)

        await #expect(throws: (any Error).self) {
            try await Converter.convertVideo(source, to: nil)
        }
        #expect(dir.contents == ["broken.mov"])
    }
}

@Suite("Conversion list")
@MainActor
struct ConversionListTests {
    private let defaults = MemoryDefaults()

    @Test("Photos and videos are added, duplicates ignored, and other files skipped")
    func adding() {
        let model = ConvertModel(defaults: defaults)
        let photo = URL(filePath: "/tmp/photo.heif")
        let loud = URL(filePath: "/tmp/LOUD.HEIC")
        let clip = URL(filePath: "/tmp/clip.mov")

        #expect(model.add([photo, URL(filePath: "/tmp/notes.txt"), clip]) == 2)
        #expect(model.message?.text == "Skipped notes.txt. Recast accepts HEIC, HEIF, MOV, and MP4 files.")
        #expect(model.add([photo, loud, URL(filePath: "/tmp/a.png"), URL(filePath: "/tmp/b.gif")]) == 1)
        #expect(model.message?.text == "Skipped 2 files. Recast accepts HEIC, HEIF, MOV, and MP4 files.")
        #expect(model.add([clip]) == 0)
        #expect(model.message == nil)
        #expect(model.files == [photo, clip, loud])
    }

    @Test("A run converts good files, removes them, and keeps failures with a reason")
    func runIntoFolder() async throws {
        let dir = try TempDir()
        let output = try dir.folder("out")
        let photo = dir.file("photo.heic")
        let clip = dir.file("clip.mov")
        let broken = dir.file("broken.heic")
        try makeHEIC(at: photo)
        try await makeMovie(at: clip, codec: .hevc)
        try Data("not an image".utf8).write(to: broken)
        let model = ConvertModel(defaults: defaults)
        model.destination = output
        model.format = .png
        model.add([photo, broken, clip])

        model.convert()
        #expect(model.status == "Converting 1 of 3…")
        try await waitUntil { !model.isWorking }

        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).sorted() == ["clip.mp4", "photo.png"])
        #expect(model.files == [broken])
        #expect(model.failures[broken] == "Can’t read this file. It may be damaged.")
        #expect(model.message == .init(text: "1 file couldn’t be converted.", isWarning: true))
        #expect(model.status == nil)

        model.remove([broken])
        #expect(model.failures.isEmpty)
        #expect(model.message == nil)
    }

    @Test("Two sources with the same name get distinct outputs")
    func sameNameSources() async throws {
        let dir = try TempDir()
        let output = try dir.folder("out")
        let first = try dir.folder("a").appending(path: "photo.heic")
        let second = try dir.folder("b").appending(path: "photo.heic")
        try makeHEIC(at: first)
        try makeHEIC(at: second)
        let model = ConvertModel(defaults: defaults)
        model.destination = output
        model.add([first, second])

        model.convert()
        try await waitUntil { !model.isWorking }

        let names = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
        #expect(names == ["photo 2.jpg", "photo.jpg"])
        #expect(model.message?.text == "Converted 2 files.")
    }

    @Test("Cancelling stops the run and keeps unconverted files")
    func cancelling() async throws {
        let dir = try TempDir()
        let sources = try (1...20).map { index in
            let url = dir.file("photo\(index).heic")
            try makeHEIC(at: url, width: 512, height: 512)
            return url
        }
        let model = ConvertModel(defaults: defaults)
        model.add(sources)

        model.convert()
        model.cancel()
        #expect(model.status == "Cancelling…")
        try await waitUntil { !model.isWorking }

        let converted = sources.count - model.files.count
        #expect(!model.files.isEmpty)
        #expect(model.message?.text == "Cancelled after converting \(converted) of \(sources.count).")
    }

    @Test("Videos show their codec until removed")
    func codecs() async throws {
        let dir = try TempDir()
        let clip = dir.file("clip.mov")
        try await makeMovie(at: clip, codec: .hevc)
        let model = ConvertModel(defaults: defaults)

        model.add([clip])
        try await waitUntil { model.codecs[clip] != nil }

        #expect(model.codecs[clip] == "HEVC")
        model.clear()
        #expect(model.files.isEmpty)
        #expect(model.codecs.isEmpty)
    }

    @Test("Settings are remembered, and a missing save folder is forgotten")
    func remembersSettings() throws {
        let dir = try TempDir()
        let folder = try dir.folder("out")

        let model = ConvertModel(defaults: defaults)
        #expect(model.format == .jpeg)
        #expect(model.jpegQuality == 0.9)
        #expect(!model.hasCustomSettings)
        model.format = .png
        model.jpegQuality = 0.5
        model.destination = folder
        #expect(model.hasCustomSettings)

        let reopened = ConvertModel(defaults: defaults)
        #expect(reopened.format == .png)
        #expect(reopened.jpegQuality == 0.5)
        #expect(reopened.destination?.standardizedFileURL == folder.standardizedFileURL)
        #expect(reopened.hasCustomSettings)

        reopened.restoreDefaults()
        #expect(reopened.format == .jpeg)
        #expect(reopened.jpegQuality == 0.9)
        #expect(reopened.destination == nil)
        #expect(!reopened.hasCustomSettings)
        #expect(defaults.object(forKey: "photoFormat") == nil)
        #expect(defaults.object(forKey: "jpegQuality") == nil)
        #expect(defaults.object(forKey: "destinationDir") == nil)

        reopened.destination = folder
        try FileManager.default.removeItem(at: folder)
        #expect(ConvertModel(defaults: defaults).destination == nil)
    }
}
