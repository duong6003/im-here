import SwiftUI
import UIKit

/// Màn Hôm nay: ngày, giờ lớn đổi theo trạng thái, dòng trạng thái, cuộn phim, streak và hành động phụ.
/// Chỉ riêng màn này đọc đồng hồ theo phút (P2-23).
struct TodayView: View {
    @Environment(AttendanceStore.self) private var store
    @Environment(SupabaseFriendsService.self) private var friendsService
    @Environment(\.sky) private var sky
    @Environment(\.todayStart) private var todayStart
    @Environment(\.clock) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SharedStorage.dismissedCareKey) private var dismissedCareDays = ""

    /// Tăng khi app được mở từ widget: mở camera như khi giữ thẻ đủ 1 giây.
    var captureRequest = 0
    var onFirstCheckIn: () -> Void = {}

    @Namespace private var detailNamespace
    @Namespace private var cameraNamespace

    private enum CaptureMode {
        case checkIn
        case checkOut
    }

    // Trạng thái giữ 1 giây (M1, P1-1)
    @State private var holdProgress: CGFloat = 0
    @State private var holdBorderOpacity: Double = 1
    @State private var holdBorderLineWidth: CGFloat = 5
    @State private var isHolding = false
    @State private var holdLightHapticCount = 0
    @State private var holdCompletedCount = 0
    @State private var holdLightHapticTask: Task<Void, Never>?

    // Camera & ra về sớm
    @State private var showsCamera = false
    @State private var captureMode: CaptureMode = .checkIn
    @State private var earlyCheckOutTime: Date?

    // Nhịp M4 (ảnh → trạng thái → streak tăng → xin quyền thông báo) & M13 (icon nghỉ)
    @State private var displayedStreakOverride: Int?
    @State private var displayedFlameOverride: StreakFlameState?
    @State private var displayedStatusOverride: String?
    @State private var flameBounceCount = 0
    @State private var captureSuccessCount = 0
    @State private var secondaryActionCount = 0
    @State private var offBounceTrigger = 0
    @State private var careDismissCount = 0

    // Ra về: giữ ảnh mới trên đỉnh 0.8s rồi chia bài lùi ra sau
    @State private var checkOutPhotoOnTop = false
    @State private var checkOutInFrontZIndex = false
    @State private var checkOutDealTrigger = 0

    // Phản hồi có mặt / ra về (Sunburst Ripple + Companion Hop, ≤ 1.1s)
    @State private var celebrationTrigger = 0
    @State private var isCelebratingCapture = false
    @State private var celebrationJoyTask: Task<Void, Never>?

    // Xem lớn & lỗi
    @State private var selectedDay: DaySelection?
    @State private var errorMessage: String?

    private var todayKey: DayKey { store.calendar.dayKey(for: todayStart) }
    private var todayCheckIn: CheckIn? { store.data.checkins[todayKey] }
    private var items: [FilmItem] { FilmStripPlan.items(data: store.data, today: todayStart, calendar: store.calendar) }
    private var liveStreak: Int { store.streak(today: todayStart) }
    private var shownStreak: Int { displayedStreakOverride ?? liveStreak }
    private var liveFlame: StreakFlameState {
        StreakRules.flameState(store.data, today: todayStart, calendar: store.calendar)
    }
    private var bestStreak: Int { store.bestStreak(today: todayStart) }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = clock.adjust(context.date, calendar: store.calendar)
            let state = stateForPhotos(at: now)
            content(now: now, state: state)
        }
        .selfieCapture(
            isPresented: $showsCamera,
            isCheckOut: captureMode == .checkOut,
            zoomSource: CameraZoomSource(id: FilmItem.todayID, namespace: cameraNamespace),
            onCapture: handleCapture,
            onCancel: resetHoldBorderAfterCancel
        )
        .dayDetailSheet($selectedDay, namespace: detailNamespace)
        .onChange(of: captureRequest) { openCameraFromWidget() }
        .confirmationDialog(
            earlyCheckOutDialogTitle,
            isPresented: earlyCheckOutBinding,
            titleVisibility: .visible
        ) {
            Button("Ra về") {
                earlyCheckOutTime = nil
                captureMode = .checkOut
                showsCamera = true
            }
            Button("Huỷ", role: .cancel) {
                earlyCheckOutTime = nil
                resetHoldBorderAfterCancel()
            }
        }
        .alert("Không lưu được", isPresented: errorAlertBinding) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sensoryFeedback(.impact(weight: .light), trigger: holdLightHapticCount)
        .sensoryFeedback(.impact(weight: .medium), trigger: holdCompletedCount)
        .sensoryFeedback(.success, trigger: captureSuccessCount)
        .sensoryFeedback(.selection, trigger: secondaryActionCount)
        .sensoryFeedback(.selection, trigger: careDismissCount)
    }

    private func stateForPhotos(at now: Date) -> TodayState {
        TodayState.make(data: store.data, now: now, calendar: store.calendar, requiresCheckOutPhoto: true)
    }

    private func content(now: Date, state: TodayState) -> some View {
        let rhythmMetrics = WorkdayRhythmMetrics.make(
            data: store.data,
            state: state,
            todayCheckIn: todayCheckIn,
            now: now,
            calendar: store.calendar
        )
        let statusText = displayedStatusOverride ?? state.rhythmStatus(data: store.data, now: now, calendar: store.calendar)
        let care = CarePrompt.make(
            data: store.data, dismissedKeys: CarePrompt.dismissedKeys(in: dismissedCareDays),
            today: now, calendar: store.calendar
        )

        return ZStack {
            SkyBackground(showsCelestialShowcase: true)
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        topBar(now: now)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)

                        WorkdayRhythmCard(
                            state: state,
                            statusText: statusText,
                            metrics: rhythmMetrics
                        )
                        .padding(.horizontal, 16)
                        .padding(.top, 12)

                        if let care {
                            GentleCarePill(prompt: care) {
                                dismissedCareDays = CarePrompt.dismiss(
                                    care.dayKey, in: dismissedCareDays, today: now, calendar: store.calendar
                                )
                                careDismissCount += 1
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                        }

                        Spacer(minLength: care == nil ? 38 : 14)

                        FilmStrip(
                            items: items,
                            todayKey: todayKey,
                            todayCheckIn: todayCheckIn,
                            todayState: state,
                            holdProgress: holdProgress,
                            holdBorderOpacity: holdBorderOpacity,
                            holdBorderLineWidth: holdBorderLineWidth,
                            isHolding: isHolding,
                            offBounceTrigger: offBounceTrigger,
                            checkOutPhotoOnTop: checkOutPhotoOnTop,
                            checkOutInFrontZIndex: checkOutInFrontZIndex,
                            checkOutDealTrigger: checkOutDealTrigger,
                            celebrationTrigger: celebrationTrigger,
                            isCelebratingCapture: isCelebratingCapture,
                            detailNamespace: detailNamespace,
                            cameraNamespace: cameraNamespace,
                            onPressing: handlePressing,
                            onComplete: { completeHold(now: now, state: state) },
                            onSelectPhoto: { selectedDay = $0 }
                        )

                        Spacer(minLength: 16)

                        footerSection(state: state)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 16)
                    }
                    .frame(minHeight: geo.size.height)
                    .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.3), value: care != nil)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            SunburstMotesOverlay(trigger: celebrationTrigger)
        }
    }

    private var earlyCheckOutDialogTitle: String {
        guard let time = earlyCheckOutTime else { return "Ra về bây giờ?" }
        return "Ra về lúc \(DayText.clock(time, calendar: store.calendar))?"
    }

    private var earlyCheckOutBinding: Binding<Bool> {
        Binding(
            get: { earlyCheckOutTime != nil },
            set: { if !$0 { earlyCheckOutTime = nil } }
        )
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func topBar(now: Date) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))

        return layout {
            Text(DayText.long(now, calendar: store.calendar))
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(sky.ink)
                .fixedSize(horizontal: false, vertical: true)

            if !typeSize.isAccessibilitySize {
                Spacer(minLength: 8)
            }

            StreakPill(
                streak: shownStreak,
                flame: displayedFlameOverride ?? liveFlame,
                bounceCount: flameBounceCount
            )
        }
        if !friendsService.approvedGroups.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    workspaceChip(id: nil, title: "Cá nhân")
                    ForEach(friendsService.approvedGroups) { group in
                        workspaceChip(id: group.id, title: group.name)
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private func workspaceChip(id: String?, title: String) -> some View {
        let selected = friendsService.activeWorkspaceGroupId == id
        return Button(title) {
            friendsService.selectWorkspaceGroup(id)
            let schedule = friendsService.activeCompanyGroup.map {
                ($0.workStartHour, $0.workStartMinute, $0.workEndHour, $0.workEndMinute)
            }
            store.switchWorkspace(groupId: id, companySchedule: schedule)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(selected ? Sky.onPhoto : sky.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(selected ? AnyShapeStyle(sky.accent) : AnyShapeStyle(.clear))
        .clipShape(Capsule())
        .glassPill()
    }

    private func footerSection(state: TodayState) -> some View {
        let minutesFromStart = todayCheckIn?.arrivalTime.map {
            StreakRules.minutesFromStart($0, data: store.data, calendar: store.calendar)
        }
        let praise = TodayFooterCopy.praise(state: state, minutesFromStart: minutesFromStart)
        let leadText = praise ?? sky.greeting
        let symbolName = praise != nil ? "sparkles" : sky.symbolName
        let accessibilityText = TodayFooterCopy.footerLine(
            state: state,
            minutesFromStart: minutesFromStart,
            sky: sky,
            bestStreak: bestStreak
        )

        return Group {
            if let action = state.action {
                Button {
                    perform(action)
                } label: {
                    Text(action.title)
                        .contentTransition(.opacity)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(sky.ink)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                        .contentShape(.capsule)
                        .glassPill(interactive: true)
                }
                .buttonStyle(PressScaleButtonStyle())
            } else {
                HStack(spacing: 7) {
                    Image(systemName: symbolName)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(sky.isDark ? sky.accentText : sky.accent)
                        .accessibilityHidden(true)

                    footerPillText(lead: leadText, isPraise: praise != nil)
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassPill()
                .frame(minHeight: 44)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func footerPillText(lead: String, isPraise: Bool) -> Text {
        let leadPart = Text(lead)
            .fontWeight(isPraise ? .semibold : .medium)
            .foregroundStyle(isPraise ? sky.ink : sky.inkSecondary)
        guard bestStreak > 0 else { return leadPart }
        let recordPart = Text(" · Kỷ lục \(bestStreak) ngày")
            .fontWeight(isPraise ? .medium : .semibold)
            .foregroundStyle(isPraise ? sky.inkSecondary : sky.ink)
        return Text("\(leadPart)\(recordPart)")
    }

    // MARK: - Giữ 1 giây (M1, P1-1)

    private func handlePressing(_ pressing: Bool) {
        if pressing {
            isHolding = true
            holdBorderOpacity = 1
            holdBorderLineWidth = 5
            withAnimation(Motion.hold) {
                holdProgress = 1
            }
            holdLightHapticTask?.cancel()
            holdLightHapticTask = Task {
                try? await Task.sleep(for: Motion.holdLightHapticDelay)
                guard !Task.isCancelled, isHolding else { return }
                holdLightHapticCount += 1
            }
        } else {
            holdLightHapticTask?.cancel()
            holdLightHapticTask = nil
            isHolding = false
            if !showsCamera && earlyCheckOutTime == nil {
                resetHoldBorderAfterCancel()
            }
        }
    }

    private func completeHold(now: Date, state: TodayState) {
        holdLightHapticTask?.cancel()
        holdLightHapticTask = nil
        holdCompletedCount += 1

        // M1: đủ 1s thì nét 5→7pt, thẻ bật về 1.0 trước khi mở camera.
        withAnimation(reduceMotion ? nil : Motion.holdPop) {
            isHolding = false
            holdBorderLineWidth = 7
        }

        if state.canHoldToCheckIn {
            captureMode = .checkIn
            showsCamera = true
        } else if state.canHoldToCheckOut {
            if state.isNearWorkEnd {
                captureMode = .checkOut
                showsCamera = true
            } else {
                earlyCheckOutTime = now
            }
        }
    }

    /// Cùng luật với `completeHold` (ra sớm vẫn hỏi xác nhận), không rung và không hiệu ứng giữ.
    private func openCameraFromWidget() {
        let now = clock.now(calendar: store.calendar)
        let state = stateForPhotos(at: now)
        guard !showsCamera else { return }
        selectedDay = nil
        if state.canHoldToCheckIn {
            captureMode = .checkIn
            showsCamera = true
        } else if state.canHoldToCheckOut {
            if state.isNearWorkEnd {
                captureMode = .checkOut
                showsCamera = true
            } else {
                earlyCheckOutTime = now
            }
        }
    }

    private func resetHoldBorderAfterCancel() {
        isHolding = false
        withAnimation(Motion.release) {
            holdProgress = 0
            holdBorderLineWidth = 5
        }
    }

    /// P1-1: chụp thành công thì viền cam mờ đi trong 0.2s rồi đặt trim = 0 không animate.
    private func fadeOutHoldBorderOnSuccess() {
        withAnimation(Motion.borderFade) {
            holdBorderOpacity = 0
        } completion: {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                holdProgress = 0
                holdBorderLineWidth = 5
                holdBorderOpacity = 1
            }
        }
    }

    // MARK: - Lưu ảnh / video có mặt / ra về (P1-2, P1-3, M3, M4, chia bài)

    private func handleCapture(_ result: ConfirmedSelfie) {
        if result.stamp.isCheckOut {
            handleCheckOutCapture(result)
        } else {
            handleCheckInCapture(result)
        }
    }

    private func handleCheckInCapture(_ result: ConfirmedSelfie) {
        let captureTime = result.stamp.time
        let dayKey = store.calendar.dayKey(for: captureTime)
        let wasFirstCheckIn = store.data.checkins.isEmpty
        let previousStreak = liveStreak
        let previousFlame = liveFlame
        let previousStatus = stateForPhotos(at: captureTime)
            .rhythmStatus(data: store.data, now: captureTime, calendar: store.calendar)

        Task {
            defer {
                if let url = result.video {
                    SelfieCaptureCleanup.removeIfTemporary(url)
                }
            }

            // Giữ trạng thái và streak cũ để xếp nhịp M4: ảnh (0s) → dòng trạng thái (0.15s) → streak + .success (0.35s).
            displayedStreakOverride = previousStreak
            displayedFlameOverride = previousFlame
            displayedStatusOverride = previousStatus

            do {
                try withAnimation(Motion.reveal(reduceMotion: reduceMotion)) {
                    try store.saveMedia(result.photo, kind: .checkIn, at: captureTime, video: result.video)
                }

                // Lưu xong mới nạp cache để không hiện ảnh/khung hình chưa được ghi.
                ThumbnailCache.shared.bumpRevision(dayKey: dayKey, kind: .checkIn)
                let savedTime = store.data.checkins[dayKey]?.time ?? captureTime
                let cacheKey = ThumbnailCache.shared.key(dayKey: dayKey, kind: .checkIn, time: savedTime, size: .card)
                await ThumbnailCache.shared.prime(result.photo.photo.image, key: cacheKey, size: .card)

                fadeOutHoldBorderOnSuccess()
                triggerCaptureCelebration()

                let isVideoCapture: Bool = {
                    if case .video = media { return true }
                    return false
                }()
                let sharedURL = isVideoCapture
                    ? store.videoURL(for: dayKey, kind: .checkIn)
                    : store.photoURL(for: dayKey)
                if let sharedURL {
                    Task { await friendsService.autoShareCapture(fileURL: sharedURL, isVideo: isVideoCapture, kind: .checkIn, caption: result.caption) }
                }
            } catch {
                displayedStreakOverride = nil
                displayedFlameOverride = nil
                displayedStatusOverride = nil
                resetHoldBorderAfterCancel()
                errorMessage = "Không lưu được ảnh. Thử chụp lại nhé."
                return
            }

            try? await Task.sleep(for: Motion.statusDelay)
            withAnimation(Motion.reveal(reduceMotion: reduceMotion)) {
                displayedStatusOverride = nil
            }

            try? await Task.sleep(for: Motion.streakDelayFromStatus)
            withAnimation(reduceMotion ? Motion.reducedReveal : Motion.streakIncrement) {
                displayedStreakOverride = nil
                displayedFlameOverride = nil
                if !reduceMotion, liveStreak > previousStreak {
                    flameBounceCount += 1
                }
            } completion: {
                if wasFirstCheckIn {
                    Task {
                        // P1-3: chờ chuỗi animation xong + ~1.2s rồi mới xin quyền thông báo.
                        try? await Task.sleep(for: Motion.firstCheckInPromptDelay)
                        onFirstCheckIn()
                    }
                }
            }
            captureSuccessCount += 1
        }
    }

    private func handleCheckOutCapture(_ result: ConfirmedSelfie) {
        let now = result.stamp.time
        let dayKey = store.calendar.dayKey(for: now)
        let previousFlame = liveFlame
        let fillsFlame = previousFlame == .half(.missingOut, isToday: true)
        // Tránh lỗi checkOutBeforeCheckIn nếu người dùng vừa có mặt chưa đầy 1 giây (nhất là trên simulator).
        let captureTime: Date = {
            if let arrival = store.data.checkins[dayKey]?.arrivalTime, now <= arrival {
                return arrival.addingTimeInterval(1)
            }
            return now
        }()

        Task {
            defer {
                if let url = result.video {
                    SelfieCaptureCleanup.removeIfTemporary(url)
                }
            }

            checkOutPhotoOnTop = true
            checkOutInFrontZIndex = true
            if fillsFlame {
                displayedFlameOverride = previousFlame
            }
            let revealStart: ContinuousClock.Instant
            do {
                try withAnimation(Motion.reveal(reduceMotion: reduceMotion)) {
                    try store.saveMedia(result.photo, kind: .checkOut, at: captureTime, video: result.video)
                }

                revealStart = .now
                fadeOutHoldBorderOnSuccess()
                if fillsFlame {
                    triggerCaptureCelebration()
                }

                // Lưu xong mới nạp cache để không hiện ảnh/khung hình chưa được ghi.
                ThumbnailCache.shared.bumpRevision(dayKey: dayKey, kind: .checkOut)
                let cacheKey = ThumbnailCache.shared.key(dayKey: dayKey, kind: .checkOut, time: captureTime, size: .card)
                await ThumbnailCache.shared.prime(result.photo.photo.image, key: cacheKey, size: .card)

                let isVideoCapture: Bool = {
                    if case .video = media { return true }
                    return false
                }()
                let sharedURL = isVideoCapture
                    ? store.videoURL(for: dayKey, kind: .checkOut)
                    : store.checkOutPhotoURL(for: dayKey)
                if let sharedURL {
                    Task { await friendsService.autoShareCapture(fileURL: sharedURL, isVideo: isVideoCapture, kind: .checkOut, caption: result.caption) }
                }
            } catch {
                displayedFlameOverride = nil
                checkOutPhotoOnTop = false
                checkOutInFrontZIndex = false
                resetHoldBorderAfterCancel()
                errorMessage = "Không lưu được ảnh ra về. Thử chụp lại nhé."
                return
            }

            if fillsFlame {
                try? await Task.sleep(until: revealStart + Motion.flameFillDelay, clock: .continuous)
                withAnimation(reduceMotion ? Motion.reducedFlameFill : Motion.flameFill) {
                    displayedFlameOverride = nil
                    if !reduceMotion {
                        flameBounceCount += 1
                    }
                }
            }
            captureSuccessCount += 1

            // Giữ ảnh ra về trên đỉnh 0.8s rồi chia bài lùi xuống sau ảnh vào; zIndex đổi ở đỉnh quỹ đạo (0.25s).
            try? await Task.sleep(until: revealStart + Motion.checkOutPreviewHold, clock: .continuous)
            if reduceMotion {
                withAnimation(Motion.reducedCheckOutSwap) {
                    checkOutPhotoOnTop = false
                    checkOutInFrontZIndex = false
                }
            } else {
                checkOutPhotoOnTop = false
                checkOutDealTrigger += 1
                try? await Task.sleep(for: .seconds(Motion.checkOutDealOutDuration))
                checkOutInFrontZIndex = false
            }
        }
    }

    private func triggerCaptureCelebration() {
        celebrationTrigger += 1
        isCelebratingCapture = true
        celebrationJoyTask?.cancel()
        celebrationJoyTask = Task {
            try? await Task.sleep(for: Motion.companionJoyHold)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.reducedReveal) {
                isCelebratingCapture = false
            }
        }
    }

    private func perform(_ action: TodayState.Action) {
        withAnimation(Motion.stateChange(reduceMotion: reduceMotion)) {
            switch action {
            case .markOff, .cancelOff:
                store.toggleOff(todayStart)
                if action == .markOff {
                    offBounceTrigger += 1
                }
            case .markOvertime, .cancelOvertime:
                store.toggleOvertime(todayStart)
            }
        }
        secondaryActionCount += 1
    }
}
