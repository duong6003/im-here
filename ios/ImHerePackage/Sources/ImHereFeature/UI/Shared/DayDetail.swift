import SwiftUI
import UIKit

/// Một ngày đã có mặt được chọn để xem lớn.
struct DaySelection: Identifiable, Equatable {
    let dayKey: DayKey
    var id: DayKey { dayKey }
}

extension View {
    /// Sheet xem ảnh lớn với zoom transition (M5), dùng chung cho Hôm nay và Lịch sử.
    func dayDetailSheet(_ selection: Binding<DaySelection?>, namespace: Namespace.ID) -> some View {
        sheet(item: selection) { day in
            DayDetail(dayKey: day.dayKey)
                .presentationDetents([.large])
                .presentationBackground(Sky.detailBackground)
                .navigationTransition(.zoom(sourceID: day.dayKey, in: namespace))
        }
    }
}

/// Xem lớn: xấp thẻ lật được (vào / ra), tổng giờ làm và nút Chụp lại cho hôm nay.
struct DayDetail: View {
    let dayKey: DayKey

    @Environment(AttendanceStore.self) private var store
    @Environment(\.todayStart) private var todayStart
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var topKind: PhotoKind = .checkIn
    @State private var checkInOffset: CGSize = .zero
    @State private var checkOutOffset: CGSize = .zero
    @State private var isAnimatingFlip = false
    @State private var flipHapticCount = 0

    @Namespace private var cameraNamespace
    @State private var showsRetakeCamera = false
    @State private var errorMessage: String?
    @State private var isVisible = true
    @State private var playOnceToken = 0
    @State private var isPlayingOnce = false
    @State private var isVideoMuted = true
    @State private var videoWithAudio: VideoSource?
    @State private var swappedPhotos: Set<PhotoKind> = []
    @State private var cardSize: CGSize = .zero
    @State private var swapCount = 0

    private var checkIn: CheckIn? { store.data.checkins[dayKey] }
    private var hasTwoPhotos: Bool { checkIn.map { $0.halfDayStatus == nil } ?? false }
    private var visibleKind: PhotoKind { checkIn?.halfDayStatus == .missingIn ? .checkOut : topKind }
    private var todayKey: DayKey { store.calendar.dayKey(for: todayStart) }

    private struct VideoSource: Equatable {
        let url: URL
        let revision: Int
    }

    var body: some View {
        ZStack {
            Sky.detailBackground.ignoresSafeArea()
            if let checkIn {
                VStack(spacing: 16) {
                    topBar
                    cardStack(checkIn: checkIn)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if hasTwoPhotos {
                        pageDots
                    }
                    // Chữ và nút giữ đủ chỗ trước, thẻ ảnh co lại khi chữ lớn.
                    summarySection(checkIn: checkIn)
                        .layoutPriority(1)
                    if dayKey == todayKey {
                        retakeButton
                            .layoutPriority(1)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            isVisible = true
        }
        .onDisappear {
            isVisible = false
            isPlayingOnce = false
            isVideoMuted = true
        }
        .onChange(of: showsRetakeCamera) { _, _ in isVideoMuted = true }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { isVideoMuted = true }
        }
        .selfieCapture(
            isPresented: $showsRetakeCamera,
            isCheckOut: visibleKind == .checkOut,
            originalTime: visibleKind == .checkOut ? checkIn?.checkOut?.time : checkIn?.arrivalTime,
            zoomSource: CameraZoomSource(id: "retake", namespace: cameraNamespace),
            onCapture: handleRetake
        )
        .alert("Không lưu được", isPresented: errorAlertBinding) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: flipHapticCount)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: swapCount)
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    // MARK: - Thanh trên

    private var topBar: some View {
        HStack {
            Text(dateLabel)
                .font(.headline)
                .foregroundStyle(Sky.onPhoto)
            Spacer()
            if let shareURL {
                Group {
                    if let checkIn, let secondary = store.secondaryPhotoURL(for: dayKey, kind: visibleKind) {
                        let swapped = swappedPhotos.contains(visibleKind)
                        let item = DualPhotoShare(
                            primary: swapped ? secondary : shareURL,
                            secondary: swapped ? shareURL : secondary,
                            corner: checkIn.corner(for: visibleKind), displaySize: cardSize
                        )
                        ShareLink(item: item, preview: SharePreview("Ảnh cả hai camera")) {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        ShareLink(item: shareURL) {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .labelStyle(.iconOnly)
                .font(.headline)
                .foregroundStyle(Sky.onPhoto)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.circle)
                .glassCard(cornerRadius: 22)
            }
            Button("Đóng", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.headline)
                .foregroundStyle(Sky.onPhoto)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.circle)
                .glassCard(cornerRadius: 22)
        }
        .padding(.horizontal, 4)
    }

    private var shareURL: URL? {
        if let video = store.videoURL(for: dayKey, kind: visibleKind) { return video }
        let photo = visibleKind == .checkIn ? store.photoURL(for: dayKey) : store.checkOutPhotoURL(for: dayKey)
        return photo.flatMap { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) ? $0 : nil }
    }

    private var dateLabel: String {
        guard let date = store.calendar.date(for: dayKey) else { return dayKey }
        return DayText.long(date, calendar: store.calendar)
    }

    // MARK: - Xấp thẻ lật được

    private func cardStack(checkIn: CheckIn) -> some View {
        let canFlip = hasTwoPhotos
        let videoSource = store.videoURL(for: dayKey, kind: visibleKind).map {
            VideoSource(url: $0, revision: ThumbnailCache.shared.revision(for: dayKey, kind: visibleKind))
        }
        return ZStack {
            ZStack {
                if canFlip {
                    photoSlide(kind: .checkOut, checkIn: checkIn)
                    photoSlide(kind: .checkIn, checkIn: checkIn)
                } else {
                    photoSlide(kind: visibleKind, checkIn: checkIn)
                }
            }
            .contentShape(.rect)
            .gesture(canFlip ? flipDragGesture : nil)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(stackAccessibilityLabel(checkIn: checkIn))
            .accessibilityHint(canFlip ? "Chạm hoặc vuốt ngang để xem ảnh còn lại" : "")
            .accessibilityActions {
                if canFlip { Button("Ảnh tiếp", action: flipProgrammatically) }
                if store.secondaryPhotoURL(for: dayKey, kind: visibleKind) != nil {
                    Button("Đổi ảnh chính") { swapPhoto(visibleKind, checkIn: checkIn) }
                }
            }

            if reduceMotion, videoSource != nil, !isPlayingOnce {
                Button {
                    isPlayingOnce = true
                    playOnceToken += 1
                } label: {
                    Image(systemName: "play.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Sky.onPhoto)
                        .offset(x: 1.5)
                        .frame(width: 56, height: 56)
                        .background(Sky.photoScrim.opacity(0.6), in: .circle)
                        .glassCard(cornerRadius: 28)
                }
                .buttonStyle(PressScaleButtonStyle())
                .accessibilityLabel("Phát video")
                .accessibilityHint("Phát clip một lần")
            }
        }
        .aspectRatio(SelfieFraming.aspectRatio, contentMode: .fit)
        .overlay(alignment: .topTrailing) {
            if let videoSource, videoSource == videoWithAudio {
                VideoPlaybackSoundButton(isMuted: $isVideoMuted).padding(14)
            }
        }
        .task(id: videoSource) {
            isVideoMuted = true
            videoWithAudio = nil
            guard let videoSource else { return }
            do {
                if try await VideoProcessor.hasAudio(videoSource.url), !Task.isCancelled {
                    videoWithAudio = videoSource
                }
            } catch {
                guard !Task.isCancelled else { return }
                CameraDiagnostics.log("Read saved video audio track", error: error)
            }
        }
        .onGeometryChange(for: CGSize.self, of: \.size) { cardSize = $0 }
        .matchedTransitionSource(id: "retake", in: cameraNamespace) { source in
            source.clipShape(.rect(cornerRadius: Metrics.cardCorner))
        }
        .padding(.horizontal, canFlip ? 12 : 4)
        .onChange(of: topKind) { _, _ in
            isPlayingOnce = false
        }
    }

    private func photoSlide(kind: PhotoKind, checkIn: CheckIn) -> some View {
        let isTop = (kind == topKind) || !hasTwoPhotos
        let drag = offset(for: kind)
        let rotation = max(-12.0, min(12.0, Double(drag.width) / 20.0))

        let restingOffset: CGSize = isTop ? .zero : CGSize(width: 10, height: -6)
        let restingRotation: Double = isTop ? 0 : 5
        let restingScale: CGFloat = isTop ? 1 : 0.95
        let videoURL = store.videoURL(for: dayKey, kind: kind)
        let videoRevision = ThumbnailCache.shared.revision(for: dayKey, kind: kind)
        let isVideoActive = isTop && isVisible && !showsRetakeCamera && scenePhase == .active
        let hasPiP = store.secondaryPhotoURL(for: dayKey, kind: kind) != nil
        let swapped = hasPiP && swappedPhotos.contains(kind)
        let compositeVideo = videoURL != nil && checkIn.mode(for: kind) == .dual && !hasPiP
        let isBack = !compositeVideo && displayedFacing(kind, checkIn: checkIn) == .back

        return Color.clear
            .overlay {
                ZStack {
                    SelfieImage(dayKey: dayKey, kind: kind, checkIn: checkIn, size: .full) { MissingPhoto() }
                        .opacity(swapped ? 0 : 1)
                    if hasPiP {
                        SelfieImage(dayKey: dayKey, kind: kind, checkIn: checkIn, size: .full, secondary: true) {
                            MissingPhoto()
                        }
                        .opacity(swapped ? 1 : 0)
                    }
                }
            }
            .overlay {
                if let videoURL {
                    LoopingVideoView(
                        url: videoURL,
                        revision: videoRevision,
                        isActive: isVideoActive,
                        loops: !reduceMotion,
                        playOnceToken: isTop ? playOnceToken : 0,
                        isMuted: !isTop || isVideoMuted || videoWithAudio != VideoSource(url: videoURL, revision: videoRevision),
                        onPlayOnceFinished: {
                            isPlayingOnce = false
                        }
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .clipped()
            .contentShape(.rect)
            .onTapGesture {
                if hasTwoPhotos { flipProgrammatically() }
            }
            .accessibilityHidden(true)
            .overlay(alignment: .bottomLeading) {
                if isTop {
                    Text(slideBadge(kind: kind, checkIn: checkIn) + (isBack ? " · Cam sau" : ""))
                        .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Sky.onPhoto)
                        .lineLimit(1)
                        // Nhãn nằm trên thẻ đã co nhỏ; giờ đầy đủ vẫn phóng to ở dòng tóm tắt bên dưới.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.opacity)
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Sky.bottomTextScrim
                        )
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if hasPiP {
                    PlacedPhotoPiP(style: .detail, corner: checkIn.corner(for: kind), showsSwap: isTop, swapped: swapped) {
                        if isTop {
                            Button {
                                swapPhoto(kind, checkIn: checkIn)
                            } label: {
                                pipImages(kind, checkIn: checkIn, swapped: swapped)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Ô nhỏ: Ảnh \(displayedFacing(kind, checkIn: checkIn).other.label.lowercased())")
                            .accessibilityHint("Chạm hai lần để đổi làm ảnh chính")
                            .accessibilityIdentifier("dayDetail.pip")
                        } else {
                            pipImages(kind, checkIn: checkIn, swapped: swapped)
                                .accessibilityHidden(true)
                        }
                    }
                    .allowsHitTesting(isTop)
                }
            }
            .clipShape(.rect(cornerRadius: Metrics.cardCorner))
            .shadow(color: Sky.shadow.opacity(0.35), radius: 20, y: 10)
            .scaleEffect(reduceMotion ? 1 : restingScale)
            .rotationEffect(.degrees(reduceMotion ? 0 : (isTop ? rotation : restingRotation + rotation * 0.4)))
            .offset(
                x: reduceMotion ? 0 : (restingOffset.width + drag.width),
                y: reduceMotion ? 0 : (restingOffset.height + drag.height)
            )
            .opacity(reduceMotion && hasTwoPhotos ? (isTop ? 1 : 0) : 1)
            .zIndex(isTop ? 1 : 0)
    }

    private func displayedFacing(_ kind: PhotoKind, checkIn: CheckIn) -> CameraFacing {
        let facing = checkIn.facing(for: kind)
        return swappedPhotos.contains(kind) && store.secondaryPhotoURL(for: dayKey, kind: kind) != nil
            ? facing.other : facing
    }

    private func pipImages(_ kind: PhotoKind, checkIn: CheckIn, swapped: Bool) -> some View {
        ZStack {
            SelfieImage(dayKey: dayKey, kind: kind, checkIn: checkIn, size: .full) { MissingPhoto() }
                .opacity(swapped ? 1 : 0)
            SelfieImage(dayKey: dayKey, kind: kind, checkIn: checkIn, size: .full, secondary: true) { MissingPhoto() }
                .opacity(swapped ? 0 : 1)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func swapPhoto(_ kind: PhotoKind, checkIn: CheckIn) {
        withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 0.22)) {
            if swappedPhotos.remove(kind) == nil { swappedPhotos.insert(kind) }
        }
        swapCount += 1
        let facing = displayedFacing(kind, checkIn: checkIn).label.lowercased()
        AccessibilityNotification.Announcement("Đang xem ảnh chính là \(facing)").post()
    }

    private func slideBadge(kind: PhotoKind, checkIn: CheckIn) -> String {
        switch kind {
        case .checkIn:
            let inClock = checkIn.arrivalTime.map { DayText.clock($0, calendar: store.calendar) } ?? "—"
            return "Vào \(inClock)"
        case .checkOut:
            if let outTime = checkIn.checkOut?.time {
                return "Ra \(DayText.clock(outTime, calendar: store.calendar))"
            }
            return "Ra —"
        }
    }

    private func offset(for kind: PhotoKind) -> CGSize {
        kind == .checkIn ? checkInOffset : checkOutOffset
    }

    private func setOffset(_ value: CGSize, for kind: PhotoKind) {
        if kind == .checkIn {
            checkInOffset = value
        } else {
            checkOutOffset = value
        }
    }

    private var flipDragGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !isAnimatingFlip else { return }
                if !reduceMotion {
                    setOffset(value.translation, for: topKind)
                }
            }
            .onEnded { value in
                guard !isAnimatingFlip else { return }
                let dx = value.translation.width
                let vx = value.velocity.width
                if reduceMotion {
                    if abs(dx) > 40 || abs(vx) > 300 {
                        flipCardReducedMotion()
                    }
                    return
                }
                if abs(dx) > 100 || abs(vx) > 600 {
                    let direction: CGFloat = (dx != 0 ? (dx > 0 ? 1 : -1) : (vx >= 0 ? 1 : -1))
                    performFlip(direction: direction, verticalDrift: value.translation.height * 0.35)
                } else {
                    withAnimation(Motion.flipCancel) {
                        setOffset(.zero, for: topKind)
                    }
                }
            }
    }

    private func performFlip(direction: CGFloat, verticalDrift: CGFloat) {
        let outgoing = topKind
        isAnimatingFlip = true
        withAnimation(Motion.flipFlyOut) {
            setOffset(CGSize(width: direction * 360, height: verticalDrift), for: outgoing)
        } completion: {
            topKind = outgoing.other
            flipHapticCount += 1
            withAnimation(Motion.flipReturn) {
                setOffset(.zero, for: outgoing)
            } completion: {
                isAnimatingFlip = false
            }
        }
    }

    private func flipCardReducedMotion() {
        withAnimation(Motion.reducedFlip) {
            topKind = topKind.other
        }
        flipHapticCount += 1
    }

    private func flipProgrammatically() {
        if reduceMotion {
            flipCardReducedMotion()
        } else if !isAnimatingFlip {
            performFlip(direction: -1, verticalDrift: 0)
        }
    }

    // MARK: - 2 chấm vị trí & tổng giờ làm

    private var pageDots: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(topKind == .checkIn ? Sky.onPhoto : Sky.onPhotoDotInactive)
                .frame(width: 7, height: 7)
            Circle()
                .fill(topKind == .checkOut ? Sky.onPhoto : Sky.onPhotoDotInactive)
                .frame(width: 7, height: 7)
        }
        .accessibilityHidden(true)
    }

    private func summarySection(checkIn: CheckIn) -> some View {
        let inClock = checkIn.arrivalTime.map { DayText.clock($0, calendar: store.calendar) } ?? "—"
        let arrivalNote = checkIn.arrivalTime.map {
            TodayState.arrival(StreakRules.minutesFromStart($0, data: store.data, calendar: store.calendar))
        }
        let status = checkIn.halfDayStatus
        let showsHalfDay = dayKey < todayKey || status == .missingIn
        let timeRange: String
        var accessibilityLabel: String

        if hasTwoPhotos, let checkOut = checkIn.checkOut, let worked = StreakRules.workedMinutes(checkIn) {
            let outClock = DayText.clock(checkOut.time, calendar: store.calendar)
            let workedText = DayText.duration(minutes: worked)
            timeRange = "\(inClock) → \(outClock) · \(workedText)"
            accessibilityLabel = "Vào \(inClock), ra \(outClock), làm \(workedText)"
        } else if status == .missingIn, let checkOut = checkIn.checkOut {
            let outClock = DayText.clock(checkOut.time, calendar: store.calendar)
            timeRange = "— → \(outClock)"
            accessibilityLabel = "Nửa ngày, \(HalfDayStatus.missingIn.label), ra \(outClock)"
        } else {
            timeRange = "\(inClock) → —"
            accessibilityLabel = showsHalfDay
                ? "Nửa ngày, vào \(inClock), \(HalfDayStatus.missingOut.label)"
                : "Vào \(inClock), đang làm"
        }
        if let arrivalNote {
            accessibilityLabel += ", có mặt \(arrivalNote)"
        }

        return VStack(spacing: 4) {
            Text(timeRange)
                .font(.system(.headline, design: .rounded, weight: .semibold).monospacedDigit())
                .foregroundStyle(Sky.onPhoto)
            if let arrivalNote {
                Text("Có mặt \(arrivalNote)")
                    .font(.footnote)
                    .foregroundStyle(Sky.onPhotoSecondary)
            }
            if showsHalfDay, let status {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: status.symbolName)
                        .accessibilityHidden(true)
                    Text("Nửa ngày · \(status.label)")
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(Sky.onPhotoSecondary)
                .accessibilityHidden(true)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassCard(cornerRadius: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var retakeButton: some View {
        Button {
            showsRetakeCamera = true
        } label: {
            Label("Chụp lại", systemImage: "camera")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Sky.onPhoto)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .glassCard(cornerRadius: 22)
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityHint(visibleKind == .checkOut ? "Mở camera cho mốc ra về" : "Mở camera cho mốc có mặt")
    }

    private func handleRetake(_ result: ConfirmedSelfie) {
        guard dayKey == todayKey, let checkIn else {
            if let url = result.video {
                SelfieCaptureCleanup.removeIfTemporary(url)
            }
            return
        }
        let kind: PhotoKind = result.stamp.isCheckOut ? .checkOut : .checkIn
        Task {
            defer {
                if let url = result.video {
                    SelfieCaptureCleanup.removeIfTemporary(url)
                }
            }
            do {
                // Chụp lại giữ giờ gốc của mốc đang xem.
                guard let time = kind == .checkIn ? checkIn.arrivalTime : checkIn.checkOut?.time else { return }
                try store.saveMedia(result.photo, kind: kind, at: time, video: result.video)
                isPlayingOnce = false
                swappedPhotos.remove(kind)
                ThumbnailCache.shared.bumpRevision(dayKey: dayKey, kind: kind)
                let fullKey = ThumbnailCache.shared.key(dayKey: dayKey, kind: kind, time: time, size: .full)
                let cardKey = ThumbnailCache.shared.key(dayKey: dayKey, kind: kind, time: time, size: .card)
                await ThumbnailCache.shared.prime(result.photo.photo.image, key: fullKey, size: .full)
                await ThumbnailCache.shared.prime(result.photo.photo.image, key: cardKey, size: .card)
            } catch AttendanceStoreError.checkOutBeforeCheckIn {
                let inClock = checkIn.arrivalTime.map { DayText.clock($0, calendar: store.calendar) } ?? "—"
                errorMessage = "Giờ ra phải sau giờ vào (\(inClock))."
            } catch {
                errorMessage = "Không lưu được ảnh. Thử chụp lại nhé."
            }
        }
    }

    private func stackAccessibilityLabel(checkIn: CheckIn) -> String {
        let currentBadge = slideBadge(kind: visibleKind, checkIn: checkIn)
        let facing = displayedFacing(visibleKind, checkIn: checkIn)
        let suffix = store.secondaryPhotoURL(for: dayKey, kind: visibleKind) != nil
            ? ", ảnh cả hai camera, ảnh chính \(facing.label.lowercased())"
            : checkIn.cameraAccessibilitySuffix(for: visibleKind)
        let isVideo = store.videoURL(for: dayKey, kind: visibleKind) != nil
        if hasTwoPhotos {
            let index = topKind == .checkIn ? 1 : 2
            let mediaWord = isVideo ? "video" : "ảnh"
            return "\(dateLabel), \(currentBadge), \(mediaWord) \(index) trên 2\(suffix)"
        }
        return "\(dateLabel), \(currentBadge)\(isVideo ? ", video" : "")\(suffix)"
    }
}
