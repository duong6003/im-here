import SwiftUI
import UIKit

/// Kết quả trả về từ camera: ảnh tĩnh hoặc đường dẫn file video tạm.
struct CapturedPhoto: Sendable {
    let image: UIImage
    var secondary: UIImage?
    var primaryCamera: CameraFacing = .front
    var corner: PiPCorner = .topLeading
    var isCompositeVideo = false

    var mode: CameraCaptureMode {
        if secondary != nil || isCompositeVideo { return .dual }
        return primaryCamera == .back ? .back : .front
    }
}

struct ConfirmedSelfie {
    let photo: AttendanceStore.PreparedPhoto
    let stamp: SelfieCaptureContext.Stamp
    let video: URL?
    var caption: String = ""
}

enum SelfieCaptureCleanup {
    static func removeIfTemporary(_ url: URL) {
        let tempDir = FileManager.default.temporaryDirectory.standardizedFileURL.path(percentEncoded: false)
        let target = url.standardizedFileURL.path(percentEncoded: false)
        guard target.hasPrefix(tempDir.hasSuffix("/") ? tempDir : tempDir + "/") else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// Nguồn zoom cho màn camera (M2).
struct CameraZoomSource {
    let id: String
    let namespace: Namespace.ID
}

extension View {
    func selfieCapture(
        isPresented: Binding<Bool>,
        isCheckOut: Bool = false,
        originalTime: Date? = nil,
        zoomSource: CameraZoomSource? = nil,
        onCapture: @escaping (ConfirmedSelfie) -> Void,
        onCancel: @escaping () -> Void = {}
    ) -> some View {
        modifier(SelfieCaptureModifier(
            isPresented: isPresented,
            context: SelfieCaptureContext(isCheckOut: isCheckOut, originalTime: originalTime),
            zoomSource: zoomSource,
            onCapture: onCapture,
            onCancel: onCancel
        ))
    }
}

private struct SelfieCaptureModifier: ViewModifier {
    @Binding var isPresented: Bool
    let context: SelfieCaptureContext
    let zoomSource: CameraZoomSource?
    let onCapture: (ConfirmedSelfie) -> Void
    let onCancel: () -> Void

    @State private var pendingMedia: ConfirmedSelfie?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented, onDismiss: handleDismiss) {
            let camera = SelfieCaptureView(context: context) { result in
                pendingMedia = result
                isPresented = false
            } onCancel: {
                isPresented = false
            }
            if let zoomSource, !reduceMotion {
                camera.navigationTransition(.zoom(sourceID: zoomSource.id, in: zoomSource.namespace))
            } else {
                camera
            }
        }
    }

    private func handleDismiss() {
        // Commit only once the cover is gone, so Today can start M3/M4 on screen.
        if let media = pendingMedia {
            pendingMedia = nil
            onCapture(media)
        } else {
            onCancel()
        }
    }
}
