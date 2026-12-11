import Foundation

struct HomeWidgetContent: Equatable, Sendable {
    enum Destination: Equatable, Sendable {
        case today, checkIn, checkOut
    }

    let headline: String
    let detail: String
    let mood: CompanionMood
    var destination: Destination = .today
    var isRestDay = false

    var accessibilityHint: String {
        switch destination {
        case .today: "Chạm để mở ứng dụng"
        case .checkIn: "Chạm để mở camera có mặt"
        case .checkOut: "Chạm để mở camera ra về"
        }
    }

    static func make(
        data: AttendanceData, now: Date, calendar: Calendar, sky: Sky, dismissedKeys: [DayKey]
    ) -> Self {
        let state = TodayState.make(data: data, now: now, calendar: calendar, requiresCheckOutPhoto: true)
        let waiting = CompanionMood.forWaiting(sky: sky)
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let isAfterWork = minutes >= data.workEndHour * 60 + data.workEndMinute

        switch state.kind {
        case .checkedOut:
            let checkIn = data.checkins[calendar.dayKey(for: now)]
            let arrival = checkIn?.arrivalTime.map { DayText.clock($0, calendar: calendar) } ?? "—"
            let leave = checkIn?.checkOut.map { DayText.clock($0.time, calendar: calendar) } ?? "—"
            return Self(headline: "Đã ra về", detail: "\(arrival) → \(leave)", mood: sky.isDark ? .sleeping : .joy)
        case .checkedIn:
            let headline = "Vào \(state.bigDisplay)"
            if isAfterWork {
                return Self(headline: headline, detail: "Nhớ chụp ra về nhé", mood: waiting, destination: .checkOut)
            }
            let end = DayText.clock(hour: data.workEndHour, minute: data.workEndMinute)
            return Self(headline: headline, detail: "Tan làm lúc \(end)", mood: .happy)
        case .off:
            return Self(headline: "Hôm nay nghỉ", detail: "Nghỉ ngơi nhé", mood: .sleeping, isRestDay: true)
        case .notWorkDay:
            return Self(headline: "Ngày nghỉ", detail: "Hôm nay được nghỉ", mood: .sleeping, isRestDay: true)
        case .beforeStart, .late, .firstDay:
            guard minutes < data.workStartHour * 60 + data.workStartMinute else {
                return Self(
                    headline: "Chưa có mặt", detail: isAfterWork ? "Kịp trước nửa đêm" : "Vẫn kịp · Chạm chụp",
                    mood: waiting, destination: .checkIn
                )
            }
            let headline = "Vào lúc \(DayText.clock(hour: data.workStartHour, minute: data.workStartMinute))"
            if let care = CarePrompt.make(data: data, dismissedKeys: dismissedKeys, today: now, calendar: calendar) {
                return Self(
                    headline: care.kind == .missed ? "Chào ngày mới" : headline, detail: care.widgetMessage, mood: waiting
                )
            }
            return Self(headline: headline, detail: "Chạm để có mặt", mood: waiting, destination: .checkIn)
        }
    }

    static func timelineDates(data: AttendanceData, now: Date, calendar: Calendar, skyMode: Sky.Mode = .auto) -> [Date] {
        let end = now.addingTimeInterval(24 * 3600)
        let nextHour = calendar.dateInterval(of: .hour, for: now)?.end ?? now.addingTimeInterval(3600)
        let hours = (0..<24).map { nextHour.addingTimeInterval(Double($0) * 3600) }
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.dateInterval(of: .day, for: now)?.end
        var dates = Set(hours)
        let workTimes = [(data.workStartHour, data.workStartMinute), (data.workEndHour, data.workEndMinute)]
        let eventTimes = workTimes + (skyMode == .auto ? Sky.settledTransitionTimes : [])

        // Dùng lịch địa phương để vẫn đúng khi ngày đổi giờ mùa hè không dài 24 giờ.
        for day in [today, tomorrow].compactMap({ $0 }) {
            dates.insert(day)
            for (hour, minute) in eventTimes {
                if let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                   calendar.isDate(date, inSameDayAs: day) {
                    dates.insert(date)
                }
            }
        }
        return [now] + dates.filter { now < $0 && $0 <= end }.sorted()
    }
}
