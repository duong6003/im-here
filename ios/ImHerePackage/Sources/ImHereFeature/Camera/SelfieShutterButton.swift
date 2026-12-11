import SwiftUI
import UIKit

struct SelfieShutterButton: UIViewRepresentable {
    let isEnabled: Bool
    let isRecording: Bool
    let secondsLimit: Int
    let isDual: Bool
    let includesAudio: Bool
    let onTap: () -> Void
    let onHold: () -> Void
    let onRelease: () -> Void
    let onHandsFree: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(control: self) }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func makeUIView(context: Context) -> UIButton {
        let coordinator = context.coordinator
        let button = UIButton(type: .custom, primaryAction: UIAction { [weak coordinator] _ in
            coordinator?.control.onTap()
        })
        button.isAccessibilityElement = true
        button.accessibilityIdentifier = "selfie.shutter"

        let hold = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleHold(_:)))
        hold.minimumPressDuration = SelfieCaptureState.shutterHold
        hold.allowableMovement = 32
        // A recognized hold cancels the button's pending tap.
        hold.cancelsTouchesInView = true
        button.addGestureRecognizer(hold)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.control = self
        button.isEnabled = isEnabled
        button.accessibilityLabel = isRecording ? "Dừng quay video" : isDual ? "Chụp ảnh cả hai camera" : "Chụp ảnh"
        if isRecording {
            button.accessibilityHint = "Chạm để dừng sớm"
        } else {
            let subject = isDual ? "chụp trước và sau" : "chụp ảnh"
            let camera = isDual ? " cả hai camera" : ""
            let sound = includesAudio ? "có tiếng" : "không tiếng"
            button.accessibilityHint = "Chạm để \(subject), hoặc giữ tối đa \(secondsLimit) giây để quay video\(camera) \(sound)"
        }
        button.accessibilityUserInputLabels = isRecording ? ["Dừng quay", "Dừng"] : ["Chụp ảnh", "Chụp"]
        button.accessibilityCustomActions = isEnabled && !isRecording ? [
            UIAccessibilityCustomAction(name: "Quay video \(secondsLimit) giây") { [weak coordinator] _ in
                guard let coordinator else { return false }
                coordinator.control.onHandsFree()
                return true
            }
        ] : nil
    }

    @MainActor
    final class Coordinator {
        var control: SelfieShutterButton

        init(control: SelfieShutterButton) { self.control = control }

        @objc func handleHold(_ hold: UILongPressGestureRecognizer) {
            switch hold.state {
            case .began: control.onHold()
            case .ended, .cancelled: control.onRelease()
            default: break
            }
        }
    }
}
