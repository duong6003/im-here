import AVFoundation
import Combine
import CoreImage
import SwiftUI
import UIKit

struct SelfieCaptureView: View {
    let context: SelfieCaptureContext
    let onConfirm: (ConfirmedSelfie) -> Void
    let onCancel: () -> Void

    @Environment(AttendanceStore.self) private var store
    @Environment(\.sky) private var sky
    @Environment(\.clock) private var clock
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var reviewFocused: Bool

    @State private var camera: SelfieCameraSession
    @State private var modes: [CameraCaptureMode]
    @State private var mode: CameraCaptureMode
    @State private var dualPrimary: CameraFacing = .front
    @AppStorage("cameraPiPCorner") private var preferredPiPCorner: PiPCorner = .topLeading
    @State private var pipCorner: PiPCorner
    @State private var draggingPiP = false
    @State private var cameraNotice: String?
    @State private var noticeRevision = 0
    @State private var modeChanges = 0
    @State private var primarySwaps = 0
    @State private var flow = SelfieCaptureState()
    @State private var review: SelfieReview?
    @State private var reviewCaption = ""
    @State private var sessionReady = false
    @State private var interrupted = false
    @State private var sessionRevision = 0
    @State private var closing = false
    @State private var operation: Task<Void, Never>?
    @State private var exporting = false
    @State private var error: String?
    @State private var microphoneEnabled = false
    @State private var requestingMicrophone = false
    @State private var showsMicrophonePermission = false
    @State private var flash: Double = 0
    @State private var focusPoint: CGPoint?
    @State private var shotCount = 0
    @State private var recordCount = 0
    @State private var finishedCount = 0
    @State private var acceptedCount = 0
    @State private var retakeCount = 0

    @State private var timeOrigin = ContinuousClock.now
    @State private var recordingStartedAt: Duration?

    private static var cameraModeKey: String {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "demoData") { return "demoCameraCaptureMode" }
        #endif
        return "cameraCaptureMode"
    }

    init(
        context: SelfieCaptureContext,
        onConfirm: @escaping (ConfirmedSelfie) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.context = context
        self.onConfirm = onConfirm
        self.onCancel = onCancel

        let availableModes = SelfieCameraSession.availableModes()
        let defaults = UserDefaults.standard
        let savedMode = defaults.string(forKey: Self.cameraModeKey).flatMap(CameraCaptureMode.init(rawValue:))
        let initialMode = savedMode.flatMap { availableModes.contains($0) ? $0 : nil }
            ?? (availableModes.contains(.dual) ? .dual : (availableModes.first ?? .front))
        let savedCorner = defaults.string(forKey: "cameraPiPCorner").flatMap(PiPCorner.init(rawValue:))
        _mode = State(initialValue: initialMode)
        _modes = State(initialValue: availableModes)
        _camera = State(initialValue: SelfieCameraSession(preview: .init(mode: initialMode), mode: initialMode))
        _pipCorner = State(initialValue: savedCorner ?? .topLeading)
    }

    private var now: Duration { ContinuousClock.now - timeOrigin }
    private var videoLimit: Duration { .seconds(VideoProcessor.maxDurationSeconds) }
    private var secondsLimit: Int { Int(VideoProcessor.maxDurationSeconds) }
    private var wantsSession: Bool {
        !closing && !flow.isReview && scenePhase != .background && flow.phase != .unavailable(.sessionFailed)
    }
    private var canCapture: Bool {
        sessionReady && !interrupted && !closing && !draggingPiP && !requestingMicrophone && scenePhase == .active
    }
    private var primary: CameraFacing { mode == .dual ? dualPrimary : mode == .back ? .back : .front }
    private var showsPiP: Bool { mode == .dual }
    private var nextMode: CameraCaptureMode {
        guard let index = modes.firstIndex(of: mode) else { return modes.first ?? .front }
        return modes[(index + 1) % modes.count]
    }
    private var isRecording: Bool { flow.recording != nil }
    private var isBusy: Bool { operation != nil || isRecording }
    #if targetEnvironment(simulator)
    @State private var simulatorImage: UIImage?
    @State private var simulatorScene: UIImage?
    #endif

    private var recordedDuration: Duration {
        guard let started = recordingStartedAt, let recording = flow.recording else { return .zero }
        return min(videoLimit, max(.zero, (recording.stoppedAt ?? now) - started))
    }

    var body: some View {
        VStack(spacing: 10) {
            topBar.layoutPriority(1)
            GeometryReader { geometry in
                let width = min(geometry.size.width, geometry.size.height * SelfieFraming.aspectRatio)
                frame
                    .frame(width: width, height: width / SelfieFraming.aspectRatio)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 16)
            controls
                .padding(.horizontal, 20)
                .frame(minHeight: 122, alignment: .bottom)
                .layoutPriority(1)
        }
        .padding(.top, 8)
        .padding(.bottom, 16)
        .background { SkyBackground(paused: true) }
        .preferredColorScheme(sky.isDark ? .dark : .light)
        .interactiveDismissDisabled()
        .accessibilityAction(.escape) { if !exporting && !isRecording { close() } }
        .alert("Cần quyền mic", isPresented: $showsMicrophonePermission) {
            Button("Mở Cài đặt", action: openSettings)
            Button("Để sau", role: .cancel) {}
        } message: {
            Text("Cho phép imin dùng mic để quay video có tiếng.")
        }
        .task(id: SessionDemand(runs: wantsSession, revision: sessionRevision)) { await updateSession() }
        .task(id: noticeRevision) {
            guard cameraNotice != nil else { return }
            do {
                try await Task.sleep(for: .seconds(1.2))
                withAnimation(.easeOut(duration: 0.15)) { cameraNotice = nil }
            } catch {}
        }
        .task(id: flow.recording?.startedAt) { await finishSimulatedRecordingAtLimit() }
        .task(id: focusPoint) {
            guard focusPoint != nil else { return }
            do {
                try await Task.sleep(for: .milliseconds(800))
                withAnimation(.easeOut(duration: 0.15)) { focusPoint = nil }
            } catch {}
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, !flow.isReview {
                abandonCapture()
                interrupted = false
            }
            if phase == .active, flow.phase == .denied {
                sessionRevision += 1
            }
        }
        .onReceive(sessionNotifications(AVCaptureSession.wasInterruptedNotification)) { notification in
            guard wantsSession, isCurrentSession(notification) else { return }
            interrupted = true
            abandonCapture()
        }
        .onReceive(sessionNotifications(AVCaptureSession.interruptionEndedNotification)) { notification in
            guard isCurrentSession(notification) else { return }
            interrupted = false
            if wantsSession { sessionRevision += 1 }
        }
        .onReceive(sessionNotifications(AVCaptureSession.runtimeErrorNotification)) { notification in
            if isCurrentSession(notification) { handleRuntimeError(notification) }
        }
        .onDisappear(perform: shutDown)
        .sensoryFeedback(.impact(weight: .medium), trigger: shotCount)
        .sensoryFeedback(.impact(weight: .light), trigger: recordCount)
        .sensoryFeedback(.impact(weight: .medium), trigger: finishedCount)
        .sensoryFeedback(.impact(weight: .medium), trigger: acceptedCount)
        .sensoryFeedback(.selection, trigger: retakeCount)
        .sensoryFeedback(.selection, trigger: modeChanges)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: primarySwaps)
    }

    private struct SessionDemand: Equatable {
        let runs: Bool
        let revision: Int
    }

    private func sessionNotifications(_ name: Notification.Name) -> some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: name, object: camera.preview.notificationSource)
            .receive(on: RunLoop.main)
    }

    private func isCurrentSession(_ notification: Notification) -> Bool {
        guard let source = notification.object as? AVCaptureSession else { return false }
        return source === camera.preview.notificationSource && camera.mode == mode
    }

    private var cardShape: RoundedRectangle { RoundedRectangle(cornerRadius: Metrics.cardCorner) }

    private func stamp(at date: Date = .now) -> SelfieCaptureContext.Stamp {
        review?.stamp ?? context.stamp(now: clock.adjust(date, calendar: store.calendar), calendar: store.calendar)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(sky.ink)
                    .frame(width: 44, height: 44)
                    .glassPill(interactive: true)
            }
            .buttonStyle(PressScaleButtonStyle())
            .accessibilityLabel("Đóng camera")
            .accessibilityHint("Huỷ và quay về màn hình trước")
            .accessibilityInputLabels(["Đóng", "Huỷ"])
            .accessibilityIdentifier("selfie.close")
            .disabled(exporting || isRecording)
            .opacity(isRecording ? 0.35 : 1)

            Group {
                if let recording = flow.recording {
                    TimelineView(.animation(minimumInterval: 1.0 / 12, paused: recording.stoppedAt != nil)) { _ in
                        let elapsed = Int(recordedDuration / .seconds(1))
                        let pulse = reduceMotion ? 1 : 0.675 + 0.325 * cos((now / .seconds(1)) * .pi * 2)
                        pill("0:0\(elapsed) / 0:0\(secondsLimit)", dotOpacity: pulse)
                            .accessibilityLabel("Đang quay, \(elapsed) trên \(secondsLimit) giây")
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                } else {
                    TimelineView(.everyMinute) { timeline in
                        let stamp = stamp(at: timeline.date)
                        pill(stamp.pillLabel)
                            .accessibilityLabel(stamp.spokenPill)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            if modes.count > 1, flow.phase == .idle || isRecording {
                modeButton
            } else {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 20)
    }

    private var modeButton: some View {
        Button(action: switchMode) {
            Image(systemName: mode.symbol)
                .font(.system(size: 17, weight: .semibold))
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .foregroundStyle(sky.ink)
                .frame(width: 44, height: 44)
                .glassPill(interactive: true)
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(isBusy || draggingPiP || exporting || !sessionReady)
        .opacity(isBusy || draggingPiP || exporting || !sessionReady ? 0.35 : 1)
        .accessibilityLabel("Chế độ camera: \(mode.shortLabel)")
        .accessibilityHint("Chạm để đổi sang \(nextMode == .dual ? "chế độ cả hai" : nextMode.label.lowercased())")
        .accessibilityInputLabels(["Đổi camera", "Chế độ camera"])
        .accessibilityIdentifier("selfie.cameraMode")
    }

    private func switchMode() {
        guard !isBusy, !draggingPiP, sessionReady else { return }
        let selected = nextMode
        focusPoint = nil
        error = nil
        if selected == .dual { pipCorner = preferredPiPCorner }
        withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.22)) {
            #if !targetEnvironment(simulator)
            sessionReady = false
            #endif
            mode = selected
            dualPrimary = .front
        }
        UserDefaults.standard.set(selected.rawValue, forKey: Self.cameraModeKey)
        sessionRevision += 1
        modeChanges += 1
        showCameraNotice(selected.label)
        AccessibilityNotification.Announcement("Đã chuyển sang \(selected.label.lowercased())").post()
    }

    private func swapPrimary() {
        guard canCapture, !isBusy, mode == .dual else { return }
        focusPoint = nil
        withAnimation(.easeInOut(duration: reduceMotion ? 0.18 : 0.22)) { dualPrimary = dualPrimary.other }
        primarySwaps += 1
        showCameraNotice("Ảnh chính: \(dualPrimary.label)")
        AccessibilityNotification.Announcement("Đã đặt \(dualPrimary.label.lowercased()) làm ảnh chính").post()
    }

    private func showCameraNotice(_ text: String) {
        withAnimation(.easeInOut(duration: 0.15)) { cameraNotice = text }
        noticeRevision += 1
    }

    private func pill(_ title: String, dotOpacity: Double = 1) -> some View {
        HStack(spacing: 7) {
            Circle().fill(sky.accent).frame(width: 7, height: 7).opacity(dotOpacity)
            Text(title)
                .font(.system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit())
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(sky.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 36)
        .glassPill()
        .accessibilityElement(children: .ignore)
    }

    private var frame: some View {
        ZStack {
            switch flow.phase {
            case .review:
                if let review {
                    SelfieReviewPanel(review: review, focused: $reviewFocused)
                        .overlay(alignment: .bottom) {
                            TextField("Thêm ghi chú…", text: $reviewCaption, axis: .vertical)
                                .lineLimit(1...3)
                                .multilineTextAlignment(.center)
                                .font(.system(.subheadline, design: .rounded, weight: .medium))
                                .foregroundStyle(Sky.onPhoto)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.black.opacity(0.56), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
                                .padding(.horizontal, 20)
                                .padding(.bottom, 56)
                                .disabled(exporting)
                                .onChange(of: reviewCaption) {
                                    if reviewCaption.count > 500 {
                                        reviewCaption = String(reviewCaption.prefix(500))
                                    }
                                }
                        }
                        .transition(.opacity)
                }
            case .denied:
                SelfieCameraMessage.denied.panel
            case let .unavailable(reason):
                message(for: reason).panel
            case .idle, .recording:
                viewfinder
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(cardShape)
        .shadow(color: Sky.shadow.opacity(0.25), radius: 24, y: 14)
    }

    private var viewfinder: some View {
        ZStack {
            mainViewfinder
            if showsPiP {
                CameraPiP(facing: primary.other, corner: $pipCorner, isDragging: $draggingPiP,
                          isEnabled: sessionReady && !isBusy && !interrupted, swap: swapPrimary) {
                    cameraImage(primary.other, interactive: false)
                        .allowsHitTesting(false)
                }
                .opacity(sessionReady ? 1 : 0)
                .accessibilityHidden(isRecording)
                .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.22), value: sessionReady)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.88)))
                .zIndex(1)
            }

            cardShape.strokeBorder(
                isRecording ? sky.accent.opacity(0.85) : (sky.isDark ? sky.viewfinderBorder : .clear),
                lineWidth: isRecording ? 2.5 : 1
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            Sky.onPhoto.opacity(flash).allowsHitTesting(false).accessibilityHidden(true).zIndex(2)
        }
        .overlay(alignment: .top) {
            if let cameraNotice, !isRecording, !draggingPiP {
                Text(cameraNotice)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(Sky.onPhoto)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Sky.photoScrim.opacity(0.72), in: .capsule)
                    .padding(.top, 14)
                    .padding(.horizontal, showsPiP ? 24 : 14)
                    .frame(maxWidth: .infinity, alignment: showsPiP && !pipCorner.isBottom
                           ? (pipCorner.isTrailing ? .leading : .trailing) : .center)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            if interrupted {
                Text("Camera đang tạm gián đoạn")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .glassPill()
                    .foregroundStyle(sky.ink)
                    .padding(16)
            }
        }
    }

    private var mainViewfinder: some View {
        let facing = primary
        let animatesBlur = !reduceMotion && modeChanges > 0
        return ZStack {
            if sky.isDark {
                sky.viewfinderGlass
            } else {
                RadialGradient(colors: [sky.viewfinderTop, sky.viewfinderBottom],
                               center: .center, startRadius: 0, endRadius: 300)
            }

            cameraImage(facing, interactive: true)
                .keyframeAnimator(initialValue: CGFloat(0), trigger: modeChanges * 2 + (sessionReady ? 1 : 0)) { view, blur in
                    view.blur(radius: animatesBlur ? blur : 0)
                } keyframes: { _ in
                    MoveKeyframe(2.5)
                    CubicKeyframe(0, duration: 0.22)
                }
                .opacity(sessionReady ? 1 : 0)
                .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.22), value: sessionReady)

            Viewfinder(hiddenCorner: showsPiP && !draggingPiP ? pipCorner : nil)
                .stroke(Sky.viewfinderInk.opacity(isRecording ? 0.15 : 0.35),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .padding(20)
                .allowsHitTesting(false)

            if let focusPoint {
                Circle()
                    .strokeBorder(Sky.onPhoto.opacity(0.85), lineWidth: 1.5)
                    .frame(width: 56, height: 56)
                    .position(focusPoint)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(viewfinderAccessibilityLabel)
        .accessibilityHint("Chạm để lấy nét")
        .accessibilityAction(named: "Lấy nét giữa khung") {
            guard canCapture && !isBusy else { return }
            Task { await camera.focus(at: CGPoint(x: 0.5, y: 0.5), facing: facing) }
        }
    }

    private var viewfinderAccessibilityLabel: String {
        let facing = primary.label.lowercased()
        let label = mode == .dual ? "Khung ngắm cả hai camera, ảnh chính là \(facing)" : "Khung ngắm \(facing)"
        return isRecording ? label + ", đang ghi hình" : label
    }

    @ViewBuilder
    private func cameraImage(_ facing: CameraFacing, interactive: Bool) -> some View {
        #if targetEnvironment(simulator)
        if let image = facing == .front ? simulatorImage : simulatorScene {
            Color.clear
                .overlay {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .id(facing)
                        .transition(.opacity)
                }
                .clipped()
        }
        #else
        SelfieCameraPreview(
            source: camera.preview, facing: facing, fadeDuration: reduceMotion ? 0.18 : 0.22,
            onFocus: interactive ? { point, devicePoint in
                guard canCapture && !isBusy else { return }
                focusPoint = point
                Task { await camera.focus(at: devicePoint, facing: facing) }
            } : nil
        )
        #endif
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if let error {
                Text(error)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(sky.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassPill()
            }
            switch flow.phase {
            case .idle, .recording:
                shutterDock
            case .review:
                if let review { reviewActions(review) }
            case .denied:
                SelfieCameraMessage.denied.actions(primary: openSettings, secondary: close)
            case let .unavailable(reason):
                message(for: reason).actions(primary: reason == .sessionFailed ? retrySession : close)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var shutterDock: some View {
        VStack(spacing: 14) {
            Text(flow.recording.map {
                if recordingStartedAt == nil, $0.stoppedAt == nil { return "Đang chuẩn bị quay…" }
                return $0.handsFree ? "Chạm nút dừng để kết thúc sớm" : "Thả tay để dừng"
            }
                 ?? shutterInstruction)
                .font(.caption.weight(.medium))
                .foregroundStyle(sky.inkSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .contentTransition(.opacity)
                .accessibilityHidden(true)

            ZStack {
                TimelineView(.animation(paused: !isRecording || flow.recording?.stoppedAt != nil)) { _ in
                    SelfieShutter(progress: isRecording ? recordedDuration / videoLimit : nil, pressed: flash > 0)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                SelfieShutterButton(
                    isEnabled: canCapture,
                    isRecording: isRecording,
                    secondsLimit: secondsLimit,
                    isDual: mode == .dual,
                    includesAudio: microphoneEnabled,
                    onTap: shutterTap,
                    onHold: { beginRecording(handsFree: false) },
                    onRelease: { if flow.recording?.handsFree == false { endRecording() } },
                    onHandsFree: { beginRecording(handsFree: true) }
                )
            }
            .frame(width: 88, height: 88)
            .opacity(canCapture ? 1 : 0.45)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                microphoneButton.padding(.trailing, 12)
            }
        }
    }

    private var microphoneButton: some View {
        Button(action: toggleMicrophone) {
            Image(systemName: microphoneEnabled ? "mic.fill" : "mic.slash.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(microphoneEnabled ? sky.accent : sky.ink)
                .frame(width: 44, height: 44)
                .glassPill(interactive: true)
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!canCapture || isBusy)
        .opacity(canCapture && !isBusy ? 1 : 0.45)
        .accessibilityLabel(microphoneEnabled ? "Tắt mic khi quay" : "Bật mic khi quay")
        .accessibilityIdentifier("selfie.microphone")
    }

    private func toggleMicrophone() {
        if microphoneEnabled {
            microphoneEnabled = false
            return
        }
        #if targetEnvironment(simulator)
        microphoneEnabled = true
        #else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            microphoneEnabled = true
        case .notDetermined:
            requestingMicrophone = true
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard !closing else { return }
                requestingMicrophone = false
                microphoneEnabled = granted
                showsMicrophonePermission = !granted
            }
        default:
            showsMicrophonePermission = true
        }
        #endif
    }

    private var shutterInstruction: String {
        if draggingPiP { return "Thả tay để hít vào góc gần nhất" }
        return mode == .dual
            ? "Chạm chụp · Giữ quay cả hai camera"
            : "Chạm chụp · Giữ quay \(secondsLimit) giây"
    }

    private func reviewActions(_ review: SelfieReview) -> some View {
        let stacked = typeSize >= .accessibility3
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if stacked { confirmButton(review) }
            SelfieActionButton("Chụp lại", icon: "arrow.counterclockwise", action: retake)
                .accessibilityHint("Bỏ bản vừa chụp và mở lại khung ngắm")
                .accessibilityInputLabels(["Chụp lại"])
                .accessibilityIdentifier("selfie.retake")
                .disabled(exporting)
            if !stacked {
                confirmButton(review)
                    .containerRelativeFrame(.horizontal) { width, _ in max(0, (width - 52) * 5 / 9) }
            }
        }
        .transition(.opacity)
    }

    private func confirmButton(_ review: SelfieReview) -> some View {
        let title = review.video == nil ? "Dùng ảnh" : "Dùng video"
        return SelfieActionButton(exporting ? "Đang lưu…" : title, icon: "checkmark", primary: true, busy: exporting) {
            confirm(review)
        }
        .accessibilityLabel(exporting ? "Đang lưu video" : "\(title) \(review.stamp.action) lúc \(review.stamp.clock)")
        .accessibilityHint(exporting ? "" : "Lưu và quay về màn hình trước")
        .accessibilityInputLabels([title])
        .accessibilityIdentifier("selfie.confirm")
        .disabled(exporting)
    }

    private func message(for reason: SelfieCaptureState.Unavailability) -> SelfieCameraMessage {
        switch reason {
        case .restricted: .restricted
        case .missingCamera: .missing
        case .sessionFailed: .failed
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    private func retrySession() {
        flow.reset()
        sessionRevision += 1
    }
}

extension SelfieCaptureView {
    private func handleRuntimeError(_ notification: Notification) {
        let failure = notification.userInfo?[AVCaptureSessionErrorKey] as? NSError
        let context = "AVCaptureSession.runtimeErrorNotification recording=\(isRecording) sessionReady=\(sessionReady)"
        if let failure {
            CameraDiagnostics.log(context, error: failure)
        } else {
            CameraDiagnostics.log("\(context) missing AVCaptureSessionErrorKey")
        }

        guard wantsSession else { return }
        sessionReady = false
        interrupted = false
        abandonCapture()
        if failure?.domain == AVFoundationErrorDomain,
           failure?.code == AVError.Code.mediaServicesWereReset.rawValue, flow.beginSessionRecovery() {
            CameraDiagnostics.log("Restarting session after mediaServicesWereReset", level: .info)
            sessionRevision += 1
        } else {
            handleSessionFailure()
        }
    }

    private func handleSessionFailure() {
        if mode == .dual, let fallback = modes.first {
            modes.removeAll { $0 == .dual }
            mode = fallback
            UserDefaults.standard.set(fallback.rawValue, forKey: Self.cameraModeKey)
            sessionRevision += 1
            showCameraNotice("Cả hai camera chưa sẵn sàng")
            AccessibilityNotification.Announcement("Cả hai camera chưa sẵn sàng").post()
        } else {
            flow.makeUnavailable(.sessionFailed)
        }
    }

    private func updateSession() async {
        guard !Task.isCancelled else { return }
        guard wantsSession else {
            sessionReady = false
            await camera.stop()
            return
        }
        #if targetEnvironment(simulator)
        if simulatorImage == nil {
            simulatorImage = SimulatorSelfie.make(isCheckOut: context.isCheckOut)
            simulatorScene = SimulatorSelfie.makeRearScene()
        }
        sessionReady = true
        #else
        let revision = sessionRevision
        var authorization = AVCaptureDevice.authorizationStatus(for: .video)
        guard authorization != .restricted else {
            flow.makeUnavailable(.restricted)
            return
        }
        guard let defaultMode = modes.first else {
            flow.makeUnavailable(.missingCamera)
            return
        }
        if authorization == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            authorization = granted ? .authorized : .denied
        }
        guard !Task.isCancelled, wantsSession, revision == sessionRevision else { return }
        switch authorization {
        case .authorized:
            do {
                if !modes.contains(mode) { mode = defaultMode }
                if camera.mode != mode {
                    await camera.stop()
                    guard !Task.isCancelled, wantsSession, revision == sessionRevision else { return }
                    camera = SelfieCameraSession(preview: .init(mode: mode), mode: mode)
                }
                let isRunning = try await camera.start()
                guard !Task.isCancelled, wantsSession, revision == sessionRevision else { return }
                if !isBusy { flow.reset() }
                if isRunning, flow.finishSessionRecovery() {
                    CameraDiagnostics.log("Session restarted after mediaServicesWereReset", level: .info)
                }
                withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.22)) { sessionReady = isRunning }
            } catch is CancellationError {
                return
            } catch {
                CameraDiagnostics.log("camera.start()", error: error)
                guard !Task.isCancelled, wantsSession, revision == sessionRevision else { return }
                sessionReady = false
                if case .notRunning? = error as? SelfieCameraSession.Failure {
                    // Let startRunning's runtime notification drive recovery before showing the fallback.
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, wantsSession, revision == sessionRevision else { return }
                }
                handleSessionFailure()
            }
        case .denied, .notDetermined:
            flow.deny()
        case .restricted:
            flow.makeUnavailable(.restricted)
        @unknown default:
            flow.makeUnavailable(.restricted)
        }
        #endif
    }

    private func shutterTap() {
        guard canCapture else { return }
        if isRecording {
            endRecording()
        } else if !isBusy {
            let stamp = stamp()
            runCapture("takePhoto") { try await takePhoto(stamp) }
        }
    }

    private func beginRecording(handsFree: Bool) {
        guard canCapture, !isBusy else { return }
        #if !targetEnvironment(simulator)
        if microphoneEnabled, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            microphoneEnabled = false
            showsMicrophonePermission = true
            return
        }
        #endif
        guard flow.beginRecording(at: now, handsFree: handsFree) else { return }
        #if targetEnvironment(simulator)
        recordingStartedAt = now
        #else
        recordingStartedAt = nil
        #endif
        error = nil
        recordCount += 1
        AccessibilityNotification.Announcement("Bắt đầu quay video \(secondsLimit) giây").post()
        #if !targetEnvironment(simulator)
        let stamp = stamp()
        let includeAudio = microphoneEnabled
        let failureMessage = includeAudio ? "Không quay được video có tiếng. Bạn có thể tắt mic rồi thử lại."
            : "Không quay được video. Thử lại nhé."
        runCapture("recordMovie", failureMessage: failureMessage) {
            try await recordMovie(stamp, includeAudio: includeAudio)
        }
        #endif
    }

    private func endRecording() {
        guard flow.endRecording(at: now) else { return }
        #if targetEnvironment(simulator)
        guard let recording = flow.recording else { return }
        let elapsed = recording.elapsed(at: now, limit: videoLimit)
        let stamp = stamp()
        runCapture("simulated recording") {
            if flow.recordingResult(fileDuration: elapsed) == .photo {
                try await takePhoto(stamp)
            } else {
                try await makeSimulatedMovie(stamp, duration: elapsed)
            }
        }
        #else
        Task { await camera.stopMovie() }
        #endif
    }

    private func finishSimulatedRecordingAtLimit() async {
        #if targetEnvironment(simulator)
        guard isRecording else { return }
        do {
            try await Task.sleep(for: videoLimit)
            endRecording()
        } catch {}
        #endif
    }

    private func runCapture(
        _ event: String, failureMessage: String = "Không chụp được. Thử lại nhé.",
        _ capture: @escaping () async throws -> Void
    ) {
        error = nil
        operation = Task {
            defer { operation = nil }
            do {
                try Task.checkCancellation()
                try await capture()
            } catch is CancellationError {
                return
            } catch {
                CameraDiagnostics.log(event, error: error)
                guard !Task.isCancelled, !closing else { return }
                flow.reset()
                report(failureMessage)
            }
        }
    }

    private func takePhoto(_ stamp: SelfieCaptureContext.Stamp) async throws {
        shotCount += 1
        flash = reduceMotion ? 0.18 : 0.35
        defer { flash = 0 }
        try await Task.sleep(for: .milliseconds(24))
        withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.18)) { flash = 0 }

        let photo: CapturedPhoto
        #if targetEnvironment(simulator)
        func image(_ facing: CameraFacing) -> UIImage {
            let source = facing == .front
                ? SimulatorSelfie.make(at: stamp.time, isCheckOut: stamp.isCheckOut)
                : simulatorScene ?? SimulatorSelfie.makeRearScene()
            return SelfieFraming.cropPhoto(source)
        }
        photo = CapturedPhoto(
            image: image(primary), secondary: mode == .dual ? image(primary.other) : nil,
            primaryCamera: primary, corner: pipCorner
        )
        try await Task.sleep(for: .milliseconds(180))
        #else
        photo = try await camera.takePhoto(primary: primary, corner: pipCorner)
        #endif
        try Task.checkCancellation()
        showReview(SelfieReview(stamp: stamp, photo: photo))
    }

    #if !targetEnvironment(simulator)
    private func recordMovie(_ stamp: SelfieCaptureContext.Stamp, includeAudio: Bool) async throws {
        let url = SelfieReview.temporaryMovieURL()
        defer { if review?.video?.url != url { SelfieCaptureCleanup.removeIfTemporary(url) } }
        let started: @Sendable () -> Void = {
            Task { @MainActor in
                guard let recording = flow.recording, recording.stoppedAt == nil, canCapture else {
                    await camera.stopMovie()
                    return
                }
                recordingStartedAt = now
            }
        }
        do {
            if mode == .dual {
                try await camera.recordDual(to: url, primary: primary, corner: pipCorner, includeAudio: includeAudio, started: started)
            } else {
                try await camera.record(to: url, includeAudio: includeAudio, started: started)
            }
        } catch {
            try Task.checkCancellation()
            // A release before the first encoded frame can leave no movie at all.
            if let recording = flow.recording, recording.stoppedAt != nil,
               recording.elapsed(at: now, limit: videoLimit) < SelfieCaptureState.minimumVideo {
                try await takePhoto(stamp)
                return
            }
            throw error
        }
        try Task.checkCancellation()
        let duration = try await SelfieReview.movieDuration(url)
        if flow.recordingResult(fileDuration: .seconds(duration)) == .photo {
            try await takePhoto(stamp)
        } else {
            try await showMovie(url, duration: duration, stamp: stamp)
        }
    }
    #endif

    #if targetEnvironment(simulator)
    private func makeSimulatedMovie(_ stamp: SelfieCaptureContext.Stamp, duration: Duration) async throws {
        #if DEBUG
        let url = SelfieReview.temporaryMovieURL()
        defer { if review?.video?.url != url { SelfieCaptureCleanup.removeIfTemporary(url) } }
        let still: CGImage?
        if mode == .dual, let front = simulatorImage?.cgImage, let back = simulatorScene?.cgImage {
            let main = CIImage(cgImage: primary == .front ? front : back)
            let inset = CIImage(cgImage: primary == .front ? back : front)
            let frame = DualMovieFrame.composite(main: main, inset: inset, corner: pipCorner)
            still = CIContext().createCGImage(frame, from: frame.extent)
        } else {
            still = primary == .back ? simulatorScene?.cgImage : nil
        }
        try await SimulatorVideo.makeClip(
            to: url,
            durationSeconds: duration / .seconds(1),
            size: mode == .dual ? DualMovieFrame.size : CGSize(width: 540, height: 720),
            palette: stamp.isCheckOut ? SimulatorVideo.eveningIndigo : SimulatorVideo.warmMorning,
            includeAudio: microphoneEnabled,
            stillImage: still
        )
        try await showMovie(url, duration: SelfieReview.movieDuration(url), stamp: stamp)
        #else
        try await takePhoto(stamp)
        #endif
    }
    #endif

    private func showMovie(_ url: URL, duration: Double, stamp: SelfieCaptureContext.Stamp) async throws {
        let hasAudio = try await VideoProcessor.hasAudio(url)
        let image = try await VideoProcessor.generateThumbnail(from: url)
        try Task.checkCancellation()
        finishedCount += 1
        let poster = CapturedPhoto(image: SelfieFraming.cropPhoto(image), primaryCamera: primary,
                                   corner: pipCorner, isCompositeVideo: mode == .dual)
        showReview(SelfieReview(stamp: stamp, photo: poster, video: .init(url: url, duration: duration, hasAudio: hasAudio)))
        AccessibilityNotification.Announcement("Đã quay xong, xem lại video").post()
    }

    private func showReview(_ item: SelfieReview) {
        withAnimation(reviewAnimation) {
            review = item
            flow.showReview(item.video == nil ? .photo : .video)
        }
    }

    private var reviewAnimation: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.25) }

    private func confirm(_ item: SelfieReview) {
        guard !exporting && !closing else { return }
        acceptedCount += 1
        exporting = true
        error = nil
        let compact = store.data.compactPhotos
        operation = Task {
            var exportedURL: URL?
            defer {
                if let exportedURL { SelfieCaptureCleanup.removeIfTemporary(exportedURL) }
                if closing && Task.isCancelled { clearReview() }
                exporting = false
                operation = nil
            }
            do {
                var photo = item.photo
                if let video = item.video {
                    let exported = try await VideoProcessor.export(
                        sourceURL: video.url, compact: compact, cropToSelfie: true, includeAudio: video.hasAudio
                    )
                    exportedURL = exported.tempURL
                    photo = CapturedPhoto(image: exported.thumbnail, primaryCamera: photo.primaryCamera,
                                          corner: photo.corner, isCompositeVideo: photo.isCompositeVideo)
                }
                let encoded = try await AttendanceStore.preparePhoto(photo, compact: compact)
                guard !Task.isCancelled, !closing else { return }
                closing = true
                if photo.mode == .dual { preferredPiPCorner = photo.corner }
                let capture = ConfirmedSelfie(photo: encoded, stamp: item.stamp, video: exportedURL, caption: reviewCaption)
                exportedURL = nil
                onConfirm(capture)
            } catch {
                guard !Task.isCancelled, !closing else { return }
                CameraDiagnostics.log("Prepare captured media", error: error)
                report(item.video == nil ? "Không lưu được ảnh. Thử lại nhé."
                    : "Không xuất được video. Thử lưu lại hoặc chụp ảnh nhé.")
            }
        }
    }

    private func clearReview() {
        if let url = review?.video?.url { SelfieCaptureCleanup.removeIfTemporary(url) }
        review = nil
    }

    private func retake() {
        guard !exporting else { return }
        retakeCount += 1
        error = nil
        reviewFocused = false
        withAnimation(reviewAnimation) {
            clearReview()
            flow.reset()
        }
    }

    private func report(_ message: String) {
        error = message
        AccessibilityNotification.Announcement(message).post()
    }

    private func abandonCapture() {
        operation?.cancel()
        draggingPiP = false
        if isRecording { flow.reset() }
        Task { await camera.stopMovie() }
    }

    private func close() {
        guard !exporting, !closing else { return }
        closing = true
        operation?.cancel()
        Task { await camera.stop() }
        onCancel()
    }

    private func shutDown() {
        closing = true
        operation?.cancel()
        if !exporting { clearReview() }
        Task { await camera.stop() }
    }
}

private extension CameraCaptureMode {
    var shortLabel: String {
        switch self {
        case .front: "Trước"
        case .back: "Sau"
        case .dual: "Cả hai"
        }
    }

    var label: String {
        switch self {
        case .front: CameraFacing.front.label
        case .back: CameraFacing.back.label
        case .dual: shortLabel
        }
    }

    var symbol: String {
        switch self {
        case .front: "person.fill.viewfinder"
        case .back: "camera.viewfinder"
        case .dual: "inset.filled.topleft.rectangle.portrait"
        }
    }
}
