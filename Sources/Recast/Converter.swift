import AVFoundation
import CoreMedia
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum MediaKind {
    case photo, video

    static let photoTypes: [UTType] = [.heic, .heif]
    static let videoTypes: [UTType] = [.quickTimeMovie, .mpeg4Movie]

    private static let photoExtensions = extensions(of: photoTypes)
    private static let videoExtensions = extensions(of: videoTypes)

    init?(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if Self.photoExtensions.contains(ext) {
            self = .photo
        } else if Self.videoExtensions.contains(ext) {
            self = .video
        } else {
            return nil
        }
    }

    var systemImage: String { self == .photo ? "photo" : "film" }

    private static func extensions(of types: [UTType]) -> Set<String> {
        Set(types.flatMap { $0.tags[.filenameExtension] ?? [] })
    }
}

enum PhotoFormat: String, CaseIterable, Identifiable {
    case jpeg = "JPEG"
    case png = "PNG"

    var id: Self { self }
    var type: UTType { self == .jpeg ? .jpeg : .png }
    var fileExtension: String { self == .jpeg ? "jpg" : "png" }
}

enum ConversionError: LocalizedError {
    case unreadable, writeFailed, incompatibleVideo

    var errorDescription: String? {
        switch self {
        case .unreadable: "Can’t read this file. It may be damaged."
        case .writeFailed: "Can’t save the converted file. Check that you can write to the folder."
        case .incompatibleVideo: "This video can’t be converted to H.264 MP4."
        }
    }
}

enum Converter {
    /// Converts a HEIC or HEIF photo to JPEG or PNG and returns the new file's URL.
    @discardableResult
    static func convertPhoto(
        _ source: URL, to folder: URL?, format: PhotoFormat, quality: Double
    ) throws -> URL {
        // Draw the primary image upright. Not every app honors the orientation tag, so it is
        // applied to the pixels instead. Extra frames (Live Photo, burst) have no place in a JPEG or PNG.
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              var properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height)
              ] as CFDictionary)
        else { throw ConversionError.unreadable }

        properties[kCGImagePropertyOrientation] = 1
        if var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            properties[kCGImagePropertyTIFFDictionary] = tiff
        }
        if format == .jpeg {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }

        let output = outputURL(for: source, in: folder, extension: format.fileExtension)
        guard let destination = CGImageDestinationCreateWithURL(
            output as CFURL, format.type.identifier as CFString, 1, nil
        ) else { throw ConversionError.writeFailed }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: output)
            throw ConversionError.writeFailed
        }
        return output
    }

    /// Converts a video to H.264 MP4 and returns the new file's URL. H.264 video is copied
    /// without re-encoding when MP4 allows it; everything else is re-encoded at full resolution.
    @discardableResult
    static func convertVideo(_ source: URL, to folder: URL?) async throws -> URL {
        let output = outputURL(for: source, in: folder, extension: "mp4")
        do {
            let asset = AVURLAsset(url: source)
            let presets = try await codec(of: asset) == kCMVideoCodecType_H264
                ? [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality]
                : [AVAssetExportPresetHighestQuality]
            var chosen: String?
            for preset in presets where await AVAssetExportSession.compatibility(
                ofExportPreset: preset, with: asset, outputFileType: .mp4
            ) {
                chosen = preset
                break
            }
            guard let chosen, let session = AVAssetExportSession(asset: asset, presetName: chosen) else {
                throw ConversionError.incompatibleVideo
            }
            try await session.export(to: output, as: .mp4)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        return output
    }

    /// A short name for a video's codec, such as "H.264", "HEVC", or "ProRes".
    /// Returns nil if the file has no readable video track.
    static func codecName(of url: URL) async -> String? {
        guard let code = try? await codec(of: AVURLAsset(url: url)) else { return nil }
        switch code {
        case kCMVideoCodecType_H264: return "H.264"
        case kCMVideoCodecType_HEVC, kCMVideoCodecType_HEVCWithAlpha: return "HEVC"
        default:
            // Show any other codec by its four-character code. ProRes codes all start with "ap".
            let bytes = (0..<4).map { UInt8(truncatingIfNeeded: code >> (8 * (3 - $0))) }
            guard bytes.allSatisfy({ (32...126).contains($0) }) else { return nil }
            let tag = String(bytes: bytes, encoding: .ascii) ?? ""
            return tag.hasPrefix("ap") ? "ProRes" : tag.uppercased()
        }
    }

    /// The output file's URL: the source's name with the new extension, in `folder` or else
    /// beside the source. A number is added to the name if the file already exists.
    static func outputURL(for source: URL, in folder: URL?, extension ext: String) -> URL {
        let folder = folder ?? source.deletingLastPathComponent()
        let name = source.deletingPathExtension().lastPathComponent
        var candidate = folder.appending(path: "\(name).\(ext)")
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
            candidate = folder.appending(path: "\(name) \(number).\(ext)")
            number += 1
        }
        return candidate
    }

    private static func codec(of asset: AVURLAsset) async throws -> CMVideoCodecType {
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let format = try await track.load(.formatDescriptions).first
        else { throw ConversionError.unreadable }
        return CMFormatDescriptionGetMediaSubType(format)
    }
}
