import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct LoadedImage: @unchecked Sendable {
    public var image: CGImage
    public var width: Int
    public var height: Int
    /// The file was online-only before it was read, so it can go back to online-only after.
    public var wasOnlineOnly = false
}

/// Loads a representative still: the image itself, the middle frame of a GIF, or the
/// frame halfway through a video.
public enum ImageLoader {
    /// Stop downloading from Dropbox when the disk gets this full.
    public static let minimumFreeBytes: Int64 = 500_000_000

    public static func load(_ url: URL) async throws -> LoadedImage {
        let wasOnlineOnly = isOnlineOnly(url)
        var loaded = try await decode(url)
        loaded.wasOnlineOnly = wasOnlineOnly
        return loaded
    }

    static func decode(_ url: URL) async throws -> LoadedImage {
        let data = try materialize(url)
        let ext = url.pathExtension.lowercased()
        if MediaKind.videoExtensions.contains(ext) {
            return try await videoFrame(url)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw FindshotError.unreadable(url.lastPathComponent)
        }
        let count = CGImageSourceGetCount(source)
        let index = count > 1 ? count / 2 : 0
        guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else {
            throw FindshotError.unreadable(url.lastPathComponent)
        }
        return LoadedImage(image: image, width: image.width, height: image.height)
    }

    /// Reads the whole file. A plain read makes an online-only Dropbox file download first;
    /// ImageIO and AVFoundation can see an empty file instead.
    static func materialize(_ url: URL) throws -> Data {
        if let free = freeBytes(), free < minimumFreeBytes {
            throw FindshotError.diskFull(free)
        }
        let data = try Data(contentsOf: url)
        let expected = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? data.count
        guard data.count > 0, data.count == expected else {
            throw FindshotError.notDownloaded(url.lastPathComponent)
        }
        return data
    }

    /// Whether the file's contents are only in the cloud (a File Provider "dataless" file).
    public static func isOnlineOnly(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_DATALESS) != 0
    }

    /// Hands the downloaded copy back to Dropbox so the file is online-only again. Fails
    /// while something still has the file open.
    @discardableResult
    public static func makeOnlineOnly(_ url: URL) -> Bool {
        (try? FileManager.default.evictUbiquitousItem(at: url)) != nil
    }

    public static func freeBytes() -> Int64? {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    static func videoFrame(_ url: URL) async throws -> LoadedImage {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let time = CMTime(seconds: max(0, duration.seconds / 2), preferredTimescale: 600)
        let image = try await generator.image(at: time).image
        return LoadedImage(image: image, width: image.width, height: image.height)
    }

    public static func writeThumbnail(_ image: CGImage, to url: URL, maxPixel: Int = 480) throws {
        let scale = min(1, Double(maxPixel) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw FindshotError.thumbnail }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let scaled = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw FindshotError.thumbnail }
        CGImageDestinationAddImage(dest, scaled, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw FindshotError.thumbnail }
    }

    /// `kMDItemScreenCaptureType` (selection, window, display), when macOS recorded it.
    public static func captureType(_ url: URL) -> String? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL),
              let value = MDItemCopyAttribute(item, "kMDItemScreenCaptureType" as CFString)
        else { return nil }
        return value as? String
    }
}

public enum FindshotError: LocalizedError {
    case unreadable(String)
    case thumbnail
    case modelUnavailable(String)
    case diskFull(Int64)
    case notDownloaded(String)
    case visionUnavailable

    /// Vision fails this way when it can't compile its model, usually because the disk is
    /// nearly full. Every following file would fail the same way, so the run should stop.
    static func isModelLoadFailure(_ error: Error) -> Bool {
        let text = String(describing: error)
        return text.contains("e5rt") || text.contains("CRImageReaderError")
    }

    public var errorDescription: String? {
        switch self {
        case .unreadable(let name): "Couldn't read \(name)"
        case .thumbnail: "Couldn't write the thumbnail"
        case .modelUnavailable(let reason): "Apple's on-device model isn't available: \(reason)"
        case .diskFull(let free): "Stopped: only \(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) free on disk"
        case .notDownloaded(let name): "\(name) didn't download from Dropbox"
        case .visionUnavailable: "Stopped: Vision couldn't load its text recognition model. This usually means the disk is nearly full."
        }
    }
}
