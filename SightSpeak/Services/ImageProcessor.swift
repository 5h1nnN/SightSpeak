import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct PreparedSceneImage: Equatable, Sendable {
    let data: Data
    let width: Int
    let height: Int
    let historyThumbnail: Data?
}

enum SceneImageError: LocalizedError {
    case unreadable, tooSmall, encodingFailed, cameraUnavailable, cameraDenied

    var errorDescription: String? {
        switch self {
        case .unreadable: "无法读取图片。请选择另一张照片。"
        case .tooSmall: "照片分辨率太低，请选择更清晰的场景。"
        case .encodingFailed: "无法将照片压缩至合适大小，请选择另一张图片。"
        case .cameraUnavailable: "此设备暂时无法拍照，请从相册选择。"
        case .cameraDenied: "相机权限未开启，你仍可从相册选取照片。"
        }
    }
}

/// Uses ImageIO's thumbnail transform to decode at the required size rather than
/// decoding the full original. The new JPEG contains no inherited EXIF/GPS data.
struct ImageProcessor {
    static let maxBytes = 2 * 1024 * 1024
    static let maxLongEdge = 1280

    static func prepare(_ original: Data) async throws -> PreparedSceneImage {
        let worker = Task.detached(priority: .userInitiated) { try prepareSynchronously(original) }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    static func prepareCamera(_ image: CGImage, orientation: CGImagePropertyOrientation) async throws -> PreparedSceneImage {
        // The picker supplies pixels and orientation separately. Preserve the
        // orientation in an intermediate image, then normalize it with ImageIO.
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            guard let encoded = jpeg(image, quality: 0.92, orientation: orientation) else {
                throw SceneImageError.encodingFailed
            }
            return try prepareSynchronously(encoded)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func prepareSynchronously(_ original: Data) throws -> PreparedSceneImage {
        try Task.checkCancellation()
        guard !original.isEmpty,
              let source = CGImageSourceCreateWithData(original as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw SceneImageError.unreadable
        }
        guard min(width, height) >= 64 else { throw SceneImageError.tooSmall }

        for longEdge in [maxLongEdge, 960, 640] {
            try Task.checkCancellation()
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(longEdge, max(width, height)),
                kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                throw SceneImageError.unreadable
            }
            guard min(image.width, image.height) >= 64 else { throw SceneImageError.tooSmall }
            for quality in [0.86, 0.72, 0.55] {
                try Task.checkCancellation()
                if let data = jpeg(image, quality: quality), data.count <= maxBytes {
                    return PreparedSceneImage(data: data, width: image.width, height: image.height,
                                              historyThumbnail: historyThumbnail(from: data))
                }
            }
        }
        throw SceneImageError.encodingFailed
    }

    private static func historyThumbnail(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 320,
              ] as CFDictionary) else { return nil }
        for quality in [0.78, 0.55, 0.35] {
            if let thumbnail = jpeg(image, quality: quality), thumbnail.count <= 120 * 1024 {
                return thumbnail
            }
        }
        return nil
    }

    private static func jpeg(_ image: CGImage, quality: Double, orientation: CGImagePropertyOrientation = .up) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyOrientation: orientation.rawValue,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
