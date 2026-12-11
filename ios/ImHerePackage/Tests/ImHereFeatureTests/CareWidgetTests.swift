import Foundation
import Testing
@testable import ImHereFeature

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
    return calendar
}()

private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? .distantPast
}

private func checkIn(_ day: Int, outPhoto: Bool = false) -> CheckIn {
    CheckIn(
        time: date(day, 8, 44), photoFile: "in.jpg",
        checkOut: outPhoto ? CheckOut(time: date(day, 18, 2), photoFile: "out.jpg") : nil
    )
}

@Suite("Hỏi thăm")
struct CarePromptTests {
    private func prompt(_ data: AttendanceData, _ now: Date, dismissed: [DayKey] = []) -> CarePrompt? {
        CarePrompt.make(data: data, dismissedKeys: dismissed, today: now, calendar: calendar)
    }

    @Test func noPromptBeforeFirstCheckInOrOnDaysOff() {
        var data = AttendanceData()
        #expect(prompt(data, date(9)) == nil)
        data.checkins["2026-12-09"] = checkIn(9)
        #expect(prompt(data, date(9, 10)) == nil)
        #expect(prompt(data, date(12)) == nil)
        data.offDays = ["2026-12-10"]
        #expect(prompt(data, date(10)) == nil)
    }

    @Test func previousDueDayAcrossWeekendAndThreeDayLimit() throws {
        var data = AttendanceData()
        data.checkins["2026-12-10"] = checkIn(10, outPhoto: true)
        let monday = try #require(prompt(data, date(14)))
        #expect(monday.dayKey == "2026-12-11")
        #expect(monday.daysAgo == 3)
        #expect(monday.kind == .missed)
        #expect(monday.widgetMessage == "Thứ Sáu có ổn không?")
        data.offDays = ["2026-12-11"]
        #expect(prompt(data, date(14)) == nil)

        data.overtimeDays = ["2026-12-13"]
        let sundayOvertime = try #require(prompt(data, date(14)))
        #expect(sundayOvertime.dayKey == "2026-12-13")
    }

    @Test func legacyTimeOnlyPromptsUntilCompleteAndCopyIsStable() throws {
        var data = AttendanceData()
        data.checkins["2026-12-09"] = checkIn(9)
        data.checkins["2026-12-09"]?.checkOut = CheckOut(time: date(9, 18))
        let morning = try #require(prompt(data, date(10, 8)))
        #expect(morning.kind == .forgotCheckOut)
        #expect(morning.widgetMessage == "Qua quên chụp ra nhỉ?")
        #expect(prompt(data, date(10, 8, 1))?.message == morning.message)
        data.checkins["2026-12-10"] = checkIn(10)
        #expect(prompt(data, date(10, 11)) == morning)
        data.checkins["2026-12-10"] = checkIn(10, outPhoto: true)
        #expect(prompt(data, date(10, 19)) == nil)
        #expect(prompt(data, date(11, 8)) == nil)
    }

    @Test func dismissesOnlyThatDueDayAndDoesNotFallBackToOlderDays() throws {
        var data = AttendanceData()
        data.checkins["2026-12-08"] = checkIn(8)
        let today = date(10, 8)
        let missed = try #require(prompt(data, today))
        #expect(missed.dayKey == "2026-12-09")
        let stored = CarePrompt.dismiss(missed.dayKey, in: "2026-12-01,2026-12-08", today: today, calendar: calendar)
        let dismissed = CarePrompt.dismissedKeys(in: stored)
        #expect(dismissed == ["2026-12-08", "2026-12-09"])
        #expect(prompt(data, today, dismissed: dismissed) == nil)
        #expect(prompt(data, date(11, 8), dismissed: dismissed)?.dayKey == "2026-12-10")
    }
}

@Suite("Widget màn hình chính")
struct HomeWidgetContentTests {
    private func content(_ data: AttendanceData, _ now: Date, sky: Sky = .day, dismissed: [DayKey] = []) -> HomeWidgetContent {
        HomeWidgetContent.make(data: data, now: now, calendar: calendar, sky: sky, dismissedKeys: dismissed)
    }

    @Test func careGivesWayAtExactStartAndDismissalAllowsCapture() {
        var data = AttendanceData()
        data.workStartMinute = 30
        data.checkins["2026-12-08"] = checkIn(8, outPhoto: true)

        let care = content(data, date(10, 9, 29))
        #expect(care.headline == "Chào ngày mới")
        #expect(care.destination == .today)

        data.checkins["2026-12-09"] = checkIn(9)
        let forgot = content(data, date(10, 9, 29))
        #expect(forgot.headline == "Vào lúc 9:30")
        #expect(forgot.detail == "Qua quên chụp ra nhỉ?")
        #expect(content(data, date(10, 9, 29), dismissed: ["2026-12-09"]).destination == .checkIn)

        let start = content(data, date(10, 9, 30))
        #expect(start.headline == "Chưa có mặt")
        #expect(start.destination == .checkIn)
        #expect(content(data, date(10, 18)).detail == "Kịp trước nửa đêm")
    }

    @Test func checkoutAtExactEndAndMidnightRecompute() {
        var data = AttendanceData()
        data.workEndHour = 17
        data.workEndMinute = 45
        data.checkins["2026-12-10"] = checkIn(10)

        let working = content(data, date(10, 17, 44))
        #expect(working.detail == "Tan làm lúc 17:45")
        #expect(working.mood == .happy)
        #expect(working.destination == .today)

        let end = content(data, date(10, 17, 45), sky: .night)
        #expect(end.detail == "Nhớ chụp ra về nhé")
        #expect(end.destination == .checkOut)
        #expect(end.mood == .sleeping)
        #expect(content(data, date(11)).detail == "Qua quên chụp ra nhỉ?")

        data.checkins["2026-12-10"]?.checkOut = CheckOut(time: date(10, 17, 50))
        #expect(content(data, date(10, 18)).destination == .checkOut)
        data.checkins["2026-12-10"] = checkIn(10, outPhoto: true)
        let completed = content(data, date(10, 19))
        #expect(completed.detail == "8:44 → 18:02")
        #expect(completed.destination == .today)
        #expect(completed.mood == .joy)
        #expect(content(data, date(10, 19), sky: .night).mood == .sleeping)
    }

    @Test func restAndFirstDay() {
        var data = AttendanceData()
        #expect(content(data, date(10, 8)).detail == "Chạm để có mặt")
        let weekend = content(data, date(12, 8))
        #expect(weekend.headline == "Ngày nghỉ")
        #expect(weekend.isRestDay)
        #expect(weekend.destination == .today)
        #expect(weekend.mood == .sleeping)
        data.offDays.insert("2026-12-10")
        #expect(content(data, date(10, 8)).headline == "Hôm nay nghỉ")
    }

    @Test func timelineIncludesBothDaysExactWorkTimesAndSkyHours() {
        var data = AttendanceData()
        data.workStartMinute = 30
        data.workEndMinute = 45
        let now = date(10, 19)
        let dates = HomeWidgetContent.timelineDates(data: data, now: now, calendar: calendar)
        #expect(dates.first == now)
        #expect(dates == Set(dates).sorted())
        #expect(dates.last == date(11, 19))
        for boundary in [date(11), date(11, 5), date(11, 9, 30), date(11, 10), date(11, 16), date(11, 18, 45)] {
            #expect(dates.contains(boundary))
        }
        #expect(dates.contains(date(11, 5, 23)))
        let fixed = HomeWidgetContent.timelineDates(data: data, now: now, calendar: calendar, skyMode: .night)
        #expect(!fixed.contains(date(11, 5, 23)))
        let morning = HomeWidgetContent.timelineDates(data: data, now: date(10, 8), calendar: calendar)
        #expect(morning.contains(date(10, 9, 30)))
        #expect(morning.contains(date(10, 18, 45)))
    }
}
