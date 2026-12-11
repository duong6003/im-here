#if DEBUG
import Foundation

/// Dữ liệu mẫu cho chế độ `-demoData YES` (DEBUG): lưu trong thư mục tạm riêng, không đụng dữ liệu thật.
@MainActor
enum DemoData {
    /// Trạng thái hôm nay khi truyền `-demoToday in|out|empty`.
    enum TodayMode: String, Sendable {
        case none
        case empty
        case checkedIn = "in"
        case checkedOut = "out"

        init(argument: String?) {
            self = argument.flatMap(Self.init(rawValue:)) ?? .none
        }
    }

    private static let arrivalTimes: [(hour: Int, minute: Int)] = [
        (8, 31), (8, 42), (8, 52), (8, 37), (9, 04),
        (8, 28), (8, 45), (8, 58), (8, 25), (9, 10),
        (8, 34), (8, 49), (8, 40), (9, 02), (8, 36),
        (8, 47), (8, 29), (8, 55), (8, 38), (9, 06),
        (8, 44), (8, 33), (8, 51), (8, 27), (8, 46),
        (9, 01),
    ]

    private static let departureTimes: [(hour: Int, minute: Int)] = [
        (17, 45), (18, 12), (17, 25), (18, 05), (18, 32),
        (17, 18), (17, 54), (18, 22), (17, 36), (18, 40),
        (17, 10), (18, 02), (17, 48), (18, 15), (17, 29),
        (18, 28), (17, 41), (18, 08), (17, 52), (18, 35),
        (17, 20), (17, 58), (18, 18), (17, 33), (18, 04),
        (17, 46),
    ]

    /// Vị trí của 2 ngày quên ra về, tính từ ngày làm gần nhất.
    private static let forgotCheckOutIndices: Set<Int> = [2, 10]

    /// Trước hôm nay có 26 ngày check-in: 24 ngày đủ ảnh vào và ra, 2 ngày quên ra về.
    /// Có thêm 1 ngày nghỉ, 1 ngày vắng. Kỷ lục là 21 ngày, chuỗi hiện tại là 5 ngày.
    static func makeStore(
        now: Date,
        todayMode: TodayMode = .none,
        calendar: Calendar = .current,
        backupDefaults: UserDefaults? = nil
    ) -> AttendanceStore {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "ImHereDemo-\(UUID().uuidString)", directoryHint: .isDirectory)
        let store = AttendanceStore(rootDirectory: directory, calendar: calendar, backupDefaults: backupDefaults)
        if todayMode == .empty { return store }
        let todayStart = calendar.startOfDay(for: now)

        // Thu thập 28 ngày làm việc gần nhất trước hôm nay (mới → cũ).
        var recentWorkDays: [Date] = []
        var offset = 1
        while recentWorkDays.count < 28 && offset < 120 {
            if let day = calendar.date(byAdding: .day, value: -offset, to: todayStart),
               store.data.workDays.contains(calendar.component(.weekday, from: day))
            {
                recentWorkDays.append(day)
            }
            offset += 1
        }

        // Bố trí từ gần nhất về trước:
        // index 0: có mặt + ra về có ảnh (streak = 1)
        // index 1: nghỉ (không đứt streak)
        // index 2...5: 4 ngày có mặt (streak = 5)
        // index 6: vắng (ngắt streak hiện tại)
        // index 7...27: 21 ngày có mặt liên tiếp (kỷ lục = 21)
        var timeIndex = 0
        for (index, day) in recentWorkDays.enumerated().reversed() {
            if index == 1 {
                store.toggleOff(day)
                continue
            }
            if index == 6 {
                continue
            }
            let inSlot = arrivalTimes[timeIndex % arrivalTimes.count]
            let outSlot = departureTimes[timeIndex % departureTimes.count]
            timeIndex += 1

            let checkInTime = calendar.date(
                bySettingHour: inSlot.hour,
                minute: inSlot.minute,
                second: 0,
                of: day
            ) ?? day
            let inPhoto = SimulatorSelfie.make(at: checkInTime, isCheckOut: false)
            try? store.checkIn(photo: inPhoto, at: checkInTime)

            guard !forgotCheckOutIndices.contains(index) else { continue }

            let checkOutTime = calendar.date(
                bySettingHour: outSlot.hour,
                minute: outSlot.minute,
                second: 0,
                of: day
            ) ?? checkInTime.addingTimeInterval(9 * 3600)

            let outPhoto = SimulatorSelfie.make(at: checkOutTime, isCheckOut: true)
            try? store.checkOut(photo: outPhoto, at: checkOutTime)
        }

        switch todayMode {
        case .none, .empty:
            break
        case .checkedIn:
            let inTime = calendar.date(bySettingHour: 8, minute: 12, second: 0, of: todayStart) ?? now
            let photo = SimulatorSelfie.make(at: inTime, isCheckOut: false)
            try? store.checkIn(photo: photo, at: inTime)
        case .checkedOut:
            let inTime = calendar.date(bySettingHour: 8, minute: 12, second: 0, of: todayStart) ?? now
            let outTime = calendar.date(bySettingHour: 17, minute: 45, second: 0, of: todayStart)
                ?? inTime.addingTimeInterval(9 * 3600 + 33 * 60)
            let inPhoto = SimulatorSelfie.make(at: inTime, isCheckOut: false)
            let outPhoto = SimulatorSelfie.make(at: outTime, isCheckOut: true)
            try? store.checkIn(photo: inPhoto, at: inTime)
            try? store.checkOut(photo: outPhoto, at: outTime)
        }

        return store
    }

    /// Sinh clip 5 giây bằng `AVAssetWriter` cho ngày làm gần nhất (hôm qua) và vài ngày gần đây
    /// khi chạy cờ `-demoVideo YES` trên simulator.
    static func populateDemoVideos(in store: AttendanceStore, now: Date) async {
        let calendar = store.calendar
        let todayStart = calendar.startOfDay(for: now)

        // Thu thập các ngày có mặt gần nhất trước hôm nay (mới → cũ).
        let sortedPastKeys = store.data.checkins.keys
            .compactMap { key -> (key: DayKey, date: Date)? in
                guard let day = calendar.date(for: key), day < todayStart else { return nil }
                return (key, day)
            }
            .sorted { $0.date > $1.date }
            .map(\.key)

        // Gắn video cho hôm qua (gần nhất) và vài ngày gần đây để thấy rõ trên cả cuộn phim lẫn lưới Lịch sử.
        let targetIndices = [0, 1, 3]
        let targetKeys = targetIndices.compactMap { index in
            sortedPastKeys.indices.contains(index) ? sortedPastKeys[index] : nil
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ImHereDemoVideos-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let morningClip = tempDir.appending(path: "morning.mp4", directoryHint: .notDirectory)
        let goldenClip = tempDir.appending(path: "golden.mp4", directoryHint: .notDirectory)
        let eveningClip = tempDir.appending(path: "evening.mp4", directoryHint: .notDirectory)

        do {
            try await SimulatorVideo.makeClip(to: morningClip, palette: SimulatorVideo.warmMorning)
            try await SimulatorVideo.makeClip(to: goldenClip, palette: SimulatorVideo.goldenDay)
            try await SimulatorVideo.makeClip(to: eveningClip, palette: SimulatorVideo.eveningIndigo)
        } catch {
            return
        }

        var updatedKeys: [DayKey] = []
        for (offset, key) in targetKeys.enumerated() {
            guard let existing = store.data.checkins[key] else { continue }
            let inClip = offset == 0 ? morningClip : goldenClip
            if let arrival = existing.arrivalTime, (try? await store.checkIn(video: inClip, at: arrival)) != nil {
                updatedKeys.append(key)
            }
            if offset == 0, let checkOut = existing.checkOut, checkOut.photoFile != nil {
                _ = try? await store.checkOut(video: eveningClip, at: checkOut.time)
            }
        }

        // Nếu demoToday đã có mặt/ra về thì gắn video cho hôm nay luôn.
        let todayKey = calendar.dayKey(for: todayStart)
        if let todayCheckIn = store.data.checkins[todayKey] {
            if let arrival = todayCheckIn.arrivalTime, (try? await store.checkIn(video: morningClip, at: arrival)) != nil {
                updatedKeys.append(todayKey)
            }
            if let checkOut = todayCheckIn.checkOut, checkOut.photoFile != nil {
                _ = try? await store.checkOut(video: eveningClip, at: checkOut.time)
            }
        }

        ThumbnailCache.shared.forget(updatedKeys)
    }
}
#endif
