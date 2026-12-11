import AVFoundation
import SwiftUI
import UIKit

struct SelfieReview {
    struct Video {
        let url: URL
        let duration: Double
        let hasAudio: Bool

        var durationText: String {
            duration.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "vi_VN")))
        }
    }

    let stamp: SelfieCaptureContext.Stamp
    let photo: CapturedPhoto
    var video: Video?

    static func temporaryMovieURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "imhere-capture-\(UUID().uuidString).mov", directoryHint: .notDirectory)
    }

    static func movieDuration(_ url: URL) async throws -> Double {
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        guard duration.isFinite, duration > 0 else {
            throw SelfieCameraSession.Failure.capture("invalid movie duration: \(duration)")
        }
        return min(duration, VideoProcessor.maxDurationSeconds)
    }
}

struct SelfieReviewPanel: View {
    let review: SelfieReview
    let focused: AccessibilityFocusState<Bool>.Binding

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playOnceToken = 0
    @State private var isPlayingOnce = false
    @State private var isMuted = true

    var body: some View {
        ZStack {
            Color.clear
                .overlay { Image(uiImage: review.photo.image).resizable().scaledToFill() }
                .overlay {
                    if let video = review.video {
                        LoopingVideoView(
                            url: video.url, revision: 0,
                            isActive: scenePhase == .active,
                            loops: !reduceMotion, playOnceToken: playOnceToken, isMuted: isMuted
                        ) {
                            isPlayingOnce = false
                        }
                        .opacity(!reduceMotion || isPlayingOnce ? 1 : 0)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    Text(review.stamp.cardLabel)
                        .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(Sky.onPhoto)
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Sky.bottomTextScrim)
                }
                .overlay(alignment: .topLeading) {
                    if let video = review.video {
                        Label {
                            Text(video.hasAudio ? "\(video.durationText)s" : "\(video.durationText)s · Không tiếng")
                        } icon: {
                            Image(systemName: "play.fill").font(.system(size: 9))
                        }
                        .font(.system(.caption, design: .rounded, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(Sky.onPhoto)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Sky.photoScrim.opacity(0.65), in: .capsule)
                        .padding(14)
                    }
                }
                .overlay {
                    if let secondary = review.photo.secondary {
                        PlacedPhotoPiP(style: .review, corner: review.photo.corner) {
                            Image(uiImage: secondary).resizable().scaledToFill()
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .clipped()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityAddTraits(.isImage)
                .accessibilityFocused(focused)
                .accessibilityIdentifier("selfie.review")

            if review.video != nil, reduceMotion, !isPlayingOnce {
                Button {
                    isPlayingOnce = true
                    playOnceToken += 1
                } label: {
                    Image(systemName: "play.fill")
                        .font(.title3.weight(.semibold))
                        .offset(x: 1.5)
                        .foregroundStyle(Sky.onPhoto)
                        .frame(width: 56, height: 56)
                        .background(Sky.photoScrim.opacity(0.6), in: .circle)
                        .glassCard(cornerRadius: 28)
                }
                .buttonStyle(PressScaleButtonStyle())
                .accessibilityLabel("Phát video")
                .accessibilityHint("Phát clip một lần")
            }
        }
        .overlay(alignment: .topTrailing) {
            if review.video?.hasAudio == true {
                VideoPlaybackSoundButton(isMuted: $isMuted).padding(14)
            }
        }
        .onAppear { focused.wrappedValue = true }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                isPlayingOnce = false
                isMuted = true
            }
        }
        .onChange(of: reduceMotion) { _, _ in isPlayingOnce = false }
    }

    private var accessibilityLabel: String {
        if let video = review.video {
            let sound = video.hasAudio ? "có âm thanh" : "không tiếng"
            let camera = review.photo.isCompositeVideo ? " cả hai camera" : ""
            return "Xem trước video\(camera) \(review.stamp.spokenMilestone), dài \(video.durationText) giây, \(sound)"
        }
        if review.photo.secondary != nil {
            return "Xem trước ảnh cả hai camera \(review.stamp.spokenMilestone), ảnh chính \(review.photo.primaryCamera.label.lowercased())"
        }
        return "Xem trước ảnh \(review.stamp.spokenMilestone)"
    }
}

struct SelfieShutter: View {
    let progress: Double?
    let pressed: Bool

    @Environment(\.sky) private var sky
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isRecording = progress != nil
        let size: CGFloat = isRecording && !reduceMotion ? 88 : 76
        ZStack {
            Circle().fill(sky.surface)
            Circle().strokeBorder(
                isRecording ? sky.track : (sky.isDark ? Sky.viewfinderInk.opacity(0.35) : sky.ink.opacity(0.28)),
                lineWidth: isRecording ? 5 : 4
            )
            if let progress {
                Circle()
                    .inset(by: 2.5)
                    .trim(from: 0, to: progress)
                    .stroke(sky.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            RoundedRectangle(cornerRadius: isRecording ? 8 : 31)
                .fill(isRecording ? sky.accent : Sky.onPhoto)
                .frame(width: isRecording ? 28 : 62, height: isRecording ? 28 : 62)
                .scaleEffect(pressed && !isRecording && !reduceMotion ? 0.9 : 1)
                .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: pressed)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.15), value: isRecording)
    }
}

struct SelfieActionButton: View {
    let title: String
    var icon: String?
    var primary = false
    var busy = false
    var minHeight: CGFloat = 54
    let action: () -> Void

    @Environment(\.sky) private var sky

    init(
        _ title: String, icon: String? = nil, primary: Bool = false,
        busy: Bool = false, minHeight: CGFloat = 54, action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.primary = primary
        self.busy = busy
        self.minHeight = minHeight
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            if primary {
                label.background(sky.ink, in: .capsule)
            } else {
                label.glassPill(interactive: true)
            }
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    private var label: some View {
        HStack(spacing: 8) {
            if busy {
                ProgressView().tint(sky.inkInverse).accessibilityHidden(true)
            } else if let icon {
                Image(systemName: icon)
                    .foregroundStyle(icon == "checkmark" ? sky.accent : (primary ? sky.inkInverse : sky.ink))
                    .accessibilityHidden(true)
            }
            Text(title)
                .foregroundStyle(primary ? sky.inkInverse : sky.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(.headline, design: .rounded, weight: .semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .contentShape(.capsule)
    }
}

enum SelfieCameraMessage {
    case denied, restricted, missing, failed

    private var title: String {
        switch self {
        case .denied: "Cần quyền camera"
        case .restricted: "Camera đang bị giới hạn"
        case .missing: "Thiết bị không có camera"
        case .failed: "Camera chưa sẵn sàng"
        }
    }

    private var detail: String {
        switch self {
        case .denied:
            "Bật quyền camera cho imin trong Cài đặt để chụp ảnh hoặc quay clip tối đa \(Int(VideoProcessor.maxDurationSeconds)) giây khi có mặt."
        case .restricted: "Thiết bị đang chặn quyền camera trong Thời gian sử dụng hoặc cấu hình quản lý."
        case .missing: "Hãy mở imin trên thiết bị có camera để chụp ảnh chấm công."
        case .failed: "Không mở được camera. Thử lại nhé."
        }
    }

    private var icon: String {
        switch self {
        case .denied: "camera.fill"
        case .restricted: "lock.shield"
        case .missing, .failed: "video.slash.fill"
        }
    }

    var panel: some View { Panel(message: self) }

    @MainActor
    func actions(primary: @escaping () -> Void, secondary: (() -> Void)? = nil) -> some View {
        VStack(spacing: 10) {
            switch self {
            case .denied: SelfieActionButton("Mở Cài đặt", icon: "gearshape", primary: true, action: primary)
            case .restricted: SelfieActionButton("Đã hiểu", primary: true, action: primary)
            case .missing: SelfieActionButton("Đóng", primary: true, action: primary)
            case .failed: SelfieActionButton("Thử lại", primary: true, action: primary)
            }
            if let secondary {
                SelfieActionButton("Để sau", minHeight: 44, action: secondary)
            }
        }
    }

    private struct Panel: View {
        let message: SelfieCameraMessage
        @Environment(\.sky) private var sky

        var body: some View {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 16) {
                        symbol
                        Text(message.title)
                            .font(.system(.title3, design: .rounded, weight: .semibold))
                            .foregroundStyle(sky.ink)
                        Text(message.detail)
                            .font(.subheadline)
                            .foregroundStyle(sky.inkSecondary)
                        if message == .denied {
                            Label("Ảnh chỉ lưu trên máy, không tải lên mạng", systemImage: "lock.shield")
                                .font(.caption)
                                .foregroundStyle(sky.inkSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .glassPill()
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(20)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                    .accessibilityElement(children: .combine)
                }
                .defaultScrollAnchor(.center, for: .alignment)
                .scrollBounceBehavior(.basedOnSize)
            }
            .glassCard(cornerRadius: Metrics.cardCorner)
        }

        private var symbol: some View {
            Image(systemName: message.icon)
                .font(.system(size: 24))
                .foregroundStyle(sky.inkSecondary)
                .frame(width: 68, height: 68)
                .overlay { Circle().strokeBorder(sky.track, lineWidth: 5) }
                .overlay(alignment: .bottomTrailing) {
                    if message == .denied {
                        Image(systemName: "lock.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(sky.accent)
                            .frame(width: 24, height: 24)
                            .glassPill()
                    }
                }
                .accessibilityHidden(true)
        }
    }
}
