import AVFoundation
import ImageIO
import UIKit

struct CameraCapture {
    let pixels: CGImage
    let orientation: CGImagePropertyOrientation
}

@MainActor
struct CameraService {
    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    static func authorize() async throws {
        guard isAvailable else { throw SceneImageError.cameraUnavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { throw SceneImageError.cameraDenied }
        default: throw SceneImageError.cameraDenied
        }
    }

    static func capture(from image: UIImage) -> CameraCapture? {
        guard let pixels = image.cgImage else { return nil }
        let orientation: CGImagePropertyOrientation
        switch image.imageOrientation {
        case .up: orientation = .up
        case .down: orientation = .down
        case .left: orientation = .left
        case .right: orientation = .right
        case .upMirrored: orientation = .upMirrored
        case .downMirrored: orientation = .downMirrored
        case .leftMirrored: orientation = .leftMirrored
        case .rightMirrored: orientation = .rightMirrored
        @unknown default: orientation = .up
        }
        return CameraCapture(pixels: pixels, orientation: orientation)
    }
}
