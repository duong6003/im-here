import SwiftUI

/// Ảnh selfie của một ngày (vào hoặc ra), đọc qua `ThumbnailCache`. Lấp đầy khung (scaledToFill) — khung cha tự cắt.
struct SelfieImage<Missing: View>: View {
    @Environment(AttendanceStore.self) private var store
    let dayKey: DayKey
    var kind: PhotoKind = .checkIn
    let checkIn: CheckIn
    let size: ThumbnailCache.Size
    var secondary = false
    @ViewBuilder var missing: Missing

    /// Kết quả lần đọc gần nhất, gắn với key để không hiện nhầm ảnh cũ.
    @State private var loaded: Loaded?

    private struct Loaded {
        let key: String
        let image: UIImage?
    }

    private var photoURL: URL? {
        if secondary { return store.secondaryPhotoURL(for: dayKey, kind: kind) }
        return kind == .checkIn ? store.photoURL(for: dayKey) : store.checkOutPhotoURL(for: dayKey)
    }

    var body: some View {
        let cache = ThumbnailCache.shared
        let photoTime = (kind == .checkIn ? checkIn.arrivalTime : checkIn.checkOut?.time) ?? .distantPast
        let key = cache.key(dayKey: dayKey, kind: kind, time: photoTime, size: size, secondary: secondary)
        let result = loaded?.key == key ? loaded : nil
        Group {
            if let image = cache.cached(key) ?? result?.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if result != nil {
                missing
            } else {
                Color.clear
            }
        }
        .task(id: key) {
            guard let url = photoURL else {
                loaded = Loaded(key: key, image: nil)
                return
            }
            let image = await cache.image(at: url, key: key, size: size)
            guard !Task.isCancelled else { return }
            loaded = Loaded(key: key, image: image)
        }
    }
}

extension View {
    func savedPhotoPiP(
        store: AttendanceStore, dayKey: DayKey, kind: PhotoKind, checkIn: CheckIn, style: PhotoPiPStyle
    ) -> some View {
        overlay {
            if store.secondaryPhotoURL(for: dayKey, kind: kind) != nil {
                PlacedPhotoPiP(style: style, corner: checkIn.corner(for: kind)) {
                    SelfieImage(dayKey: dayKey, kind: kind, checkIn: checkIn, size: .cell, secondary: true) {
                        MissingPhoto()
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

/// Nền thay thế khi thiếu file ảnh: tối như khung ngắm để chữ trắng vẫn đọc được.
struct MissingPhoto: View {
    @Environment(\.sky) private var sky

    var body: some View {
        RadialGradient(
            colors: [sky.viewfinderTop, sky.viewfinderBottom],
            center: .top, startRadius: 10, endRadius: 360
        )
        .overlay {
            Image(systemName: "photo")
                .font(.title)
                .foregroundStyle(Sky.onPhoto.opacity(0.45))
                .accessibilityHidden(true)
        }
    }
}

/// Thẻ ảnh trong cuộn phim (ngày cũ): xếp chồng ảnh ra phía sau nếu có, ghi "8:12 → 17:45" hoặc "8:12 → —".
struct PhotoCard: View {
    let dayKey: DayKey
    let checkIn: CheckIn
    let label: String
    var size: ThumbnailCache.Size = .card

    @Environment(AttendanceStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.todayStart) private var todayStart

    private var todayKey: DayKey { store.calendar.dayKey(for: todayStart) }

    private var hasVideo: Bool {
        store.hasVideo(for: dayKey)
    }

    private var timeRangeText: String {
        let inClock = checkIn.arrivalTime.map { DayText.clock($0, calendar: store.calendar) } ?? "—"
        if let checkOut = checkIn.checkOut, checkIn.halfDayStatus != .missingOut {
            return "\(inClock) → \(DayText.clock(checkOut.time, calendar: store.calendar))"
        }
        return "\(inClock) → —"
    }

    var body: some View {
        ZStack {
            if checkIn.halfDayStatus == nil {
                backCard
            }
            frontCard
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isImage)
    }

    private var backCard: some View {
        Color.clear
            .overlay {
                SelfieImage(dayKey: dayKey, kind: .checkOut, checkIn: checkIn, size: size) { MissingPhoto() }
            }
            .clipped()
            .savedPhotoPiP(store: store, dayKey: dayKey, kind: .checkOut, checkIn: checkIn, style: .card)
            .clipShape(.rect(cornerRadius: Metrics.cardCorner))
            .shadow(color: Sky.shadow.opacity(0.18), radius: 18, y: 10)
            .scaleEffect(reduceMotion ? 1 : Metrics.stackCardScale)
            .rotationEffect(.degrees(reduceMotion ? 0 : Metrics.stackCardRotation))
            .offset(reduceMotion ? Metrics.stackCardReducedOffset : Metrics.stackCardOffset)
            .accessibilityHidden(true)
    }

    private var frontCard: some View {
        let kind = checkIn.coverKind
        return Color.clear
            .overlay {
                SelfieImage(dayKey: dayKey, kind: kind, checkIn: checkIn, size: size) { MissingPhoto() }
            }
            .clipped()
            .savedPhotoPiP(store: store, dayKey: dayKey, kind: kind, checkIn: checkIn, style: .card)
            .overlay(alignment: .topLeading) {
                if dayKey < todayKey, let status = checkIn.halfDayStatus {
                    let belowPiP = checkIn.corner(for: kind) == .topLeading
                        && store.secondaryPhotoURL(for: dayKey, kind: kind) != nil
                    HalfDayBadge(status: status, style: .card)
                        .padding(.top, belowPiP ? 112 : 14)
                        .padding(.leading, 14)
                }
            }
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 4) {
                    if checkIn.isBackCameraOnly { BackCameraBadge() }
                    if hasVideo { VideoBadge(style: .card) }
                }
                .padding(.top, checkIn.corner(for: kind) == .topTrailing
                    && store.secondaryPhotoURL(for: dayKey, kind: kind) != nil ? 112 : 14)
                .padding(.trailing, 14)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(timeRangeText)
                        .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(label)
                        .font(.footnote.weight(.semibold))
                        .opacity(0.85)
                }
                .foregroundStyle(Sky.onPhoto)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Sky.bottomTextScrim
                )
            }
            .clipShape(.rect(cornerRadius: Metrics.cardCorner))
            .shadow(color: Sky.shadow.opacity(0.18), radius: 18, y: 10)
    }

    private var accessibilityLabel: String {
        let date = store.calendar.date(for: dayKey).map { DayText.long($0, calendar: store.calendar) } ?? label
        let details = checkIn.photoAccessibilityDetails(calendar: store.calendar, dayKey: dayKey, todayKey: todayKey)
        let videoSuffix = hasVideo ? ", video" : ""
        return "\(date), \(details)\(videoSuffix)\(checkIn.cameraAccessibilitySuffix(for: checkIn.coverKind))"
    }
}
