import Foundation

/// Một ngày trong lưới lịch sử.
struct HistoryDay: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case photo(CheckIn)
        case off
        case missed
        case nonWork
        case today
        case future
    }

    let key: DayKey
    let day: Int
    let kind: Kind

    var id: DayKey { key }
}

/// Một tháng trong màn Lịch sử, kèm số ô trống đầu tháng (tuần bắt đầu Thứ Hai) và tỉ lệ đi làm tháng đó.
struct HistoryMonth: Identifiable, Equatable, Sendable {
    let year: Int
    let month: Int
    let title: String
    let leadingBlanks: Int
    let days: [HistoryDay]
    let presentDays: Int
    let requiredDays: Int
    let isCurrentMonth: Bool

    var id: String { "\(year)-\(month)" }

    /// Tỉ lệ hoàn thành tháng kẹp trong 0…1.
    var attendanceRatio: Double {
        if requiredDays > 0 {
            return min(1, Double(presentDays) / Double(requiredDays))
        }
        return presentDays > 0 ? 1 : 0
    }

    /// Hiện tem "Trọn tháng" phủ các ô trống hàng đầu: tháng đã qua, đủ 100% ngày làm và trống ≥ 4 ô đầu.
    var showsFullMonthStamp: Bool {
        !isCurrentMonth && leadingBlanks >= 4 && requiredDays > 0 && presentDays == requiredDays
    }
}

/// Tóm tắt nhịp tháng hiện tại cho thẻ đầu màn Lịch sử.
struct HistorySummary: Equatable, Sendable {
    let month: Int
    let presentDays: Int
    let requiredDays: Int
    let completeDays: Int
    let pastHalfDays: [HalfDayStatus: Int]
    let averageArrivalHour: Int?
    let averageArrivalMinute: Int?
    let averageWorkedMinutes: Int?
    /// Số phút đến sớm trung bình so với giờ vào; chỉ có giá trị khi đến sớm hơn giờ vào (muộn/đúng giờ là `nil`).
    let earlyAverageMinutes: Int?

    var attendanceRatio: Double {
        if requiredDays > 0 {
            return min(1, Double(presentDays) / Double(requiredDays))
        }
        return presentDays > 0 ? 1 : 0
    }

    var averageArrivalText: String {
        guard let hour = averageArrivalHour, let minute = averageArrivalMinute else { return "—" }
        return DayText.clock(hour: hour, minute: minute)
    }

    var averageArrivalTotalMinutes: Int? {
        guard let hour = averageArrivalHour, let minute = averageArrivalMinute else { return nil }
        return hour * 60 + minute
    }

    var averageWorkedText: String {
        guard let minutes = averageWorkedMinutes else { return "—" }
        return DayText.clock(hour: minutes / 60, minute: minutes % 60)
    }

    var earlyBadgeText: String? {
        guard let early = earlyAverageMinutes, early > 0 else { return nil }
        return "Sớm TB \(DayText.shortDuration(minutes: early))"
    }
}

/// Dựng dữ liệu lưới lịch sử theo tháng — hàm thuần.
enum HistoryPlan {
    static let maxMonths = 120

    /// Tóm tắt nhịp tháng hiện tại (chứa `today`).
    static func summary(data: AttendanceData, today: Date, calendar: Calendar) -> HistorySummary {
        let todayStart = calendar.startOfDay(for: today)
        let month = calendar.component(.month, from: todayStart)
        let attendance = StreakRules.monthAttendance(data, monthOf: todayStart, today: todayStart, calendar: calendar)
        let averageArrival = StreakRules.averageArrival(data, inMonthOf: todayStart, calendar: calendar)
        let averageWorked = StreakRules.averageWorkedMinutes(data, inMonthOf: todayStart, calendar: calendar)
        let monthStart = calendar.dateInterval(of: .month, for: todayStart)?.start ?? todayStart
        var completeDays = 0
        var pastHalfDays: [HalfDayStatus: Int] = [:]
        for (key, checkIn) in data.checkins {
            guard let day = calendar.date(for: key), monthStart <= day, day <= todayStart,
                  StreakRules.isDue(data, day: day, calendar: calendar)
            else { continue }
            if let status = checkIn.halfDayStatus {
                if day < todayStart {
                    pastHalfDays[status, default: 0] += 1
                }
            } else {
                completeDays += 1
            }
        }

        let earlyAverageMinutes: Int? = {
            guard let averageArrival else { return nil }
            let startMinutes = data.workStartHour * 60 + data.workStartMinute
            let arrivalMinutes = averageArrival.hour * 60 + averageArrival.minute
            let diff = startMinutes - arrivalMinutes
            return diff > 0 ? diff : nil
        }()

        return HistorySummary(
            month: month,
            presentDays: attendance.present,
            requiredDays: attendance.required,
            completeDays: completeDays,
            pastHalfDays: pastHalfDays,
            averageArrivalHour: averageArrival?.hour,
            averageArrivalMinute: averageArrival?.minute,
            averageWorkedMinutes: averageWorked,
            earlyAverageMinutes: earlyAverageMinutes
        )
    }

    /// Danh sách tháng từ tháng có check-in đầu tiên tới tháng hiện tại (mới nhất trên cùng).
    /// Rỗng nếu chưa có check-in nào. Tháng hiện tại chỉ hiện tới hết tuần hiện tại (Thứ Hai…Chủ Nhật).
    static func months(data: AttendanceData, today: Date, calendar: Calendar) -> [HistoryMonth] {
        let todayStart = calendar.startOfDay(for: today)
        let validDates = data.checkins.keys
            .compactMap { calendar.date(for: $0) }
            .filter { $0 <= todayStart }
        guard let earliest = validDates.min() else { return [] }

        let currentParts = calendar.dateComponents([.year, .month, .day], from: todayStart)
        let earliestParts = calendar.dateComponents([.year, .month], from: earliest)
        guard let currentYear = currentParts.year,
              let currentMonth = currentParts.month,
              let todayDay = currentParts.day,
              let earliestYear = earliestParts.year,
              let earliestMonth = earliestParts.month
        else { return [] }

        var result: [HistoryMonth] = []
        var year = currentYear
        var month = currentMonth

        while !Task.isCancelled, result.count < maxMonths,
              year > earliestYear || (year == earliestYear && month >= earliestMonth) {
            if let built = buildMonth(
                year: year,
                month: month,
                currentYear: currentYear,
                isCurrentMonth: year == currentYear && month == currentMonth,
                todayStart: todayStart,
                todayDay: todayDay,
                earliest: earliest,
                data: data,
                calendar: calendar
            ) {
                result.append(built)
            }
            if month == 1 {
                year -= 1
                month = 12
            } else {
                month -= 1
            }
        }
        return result
    }

    private static func buildMonth(
        year: Int,
        month: Int,
        currentYear: Int,
        isCurrentMonth: Bool,
        todayStart: Date,
        todayDay: Int,
        earliest: Date,
        data: AttendanceData,
        calendar: Calendar
    ) -> HistoryMonth? {
        guard let firstOfMonth = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let dayRange = calendar.range(of: .day, in: .month, for: firstOfMonth)
        else { return nil }

        let daysInMonth = dayRange.count
        let leadingBlanks = mondayBasedColumn(for: firstOfMonth, calendar: calendar)
        let lastDay: Int
        if isCurrentMonth {
            let todayCol = mondayBasedColumn(for: todayStart, calendar: calendar)
            lastDay = min(daysInMonth, todayDay + (6 - todayCol))
        } else {
            lastDay = daysInMonth
        }

        var days: [HistoryDay] = []
        days.reserveCapacity(lastDay)
        for day in 1...lastDay {
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
                continue
            }
            let key = calendar.dayKey(for: date)
            let kind = dayKind(
                date: date,
                key: key,
                todayStart: todayStart,
                earliest: earliest,
                data: data,
                calendar: calendar
            )
            days.append(HistoryDay(key: key, day: day, kind: kind))
        }

        let attendance = StreakRules.monthAttendance(
            data,
            monthOf: firstOfMonth,
            todayStart: todayStart,
            earliest: earliest,
            calendar: calendar
        )

        return HistoryMonth(
            year: year,
            month: month,
            title: DayText.monthTitle(year: year, month: month, currentYear: currentYear),
            leadingBlanks: leadingBlanks,
            days: days,
            presentDays: attendance.present,
            requiredDays: attendance.required,
            isCurrentMonth: isCurrentMonth
        )
    }

    private static func dayKind(
        date: Date,
        key: DayKey,
        todayStart: Date,
        earliest: Date,
        data: AttendanceData,
        calendar: Calendar
    ) -> HistoryDay.Kind {
        if let checkIn = data.checkins[key] {
            return .photo(checkIn)
        }
        if date > todayStart {
            return .future
        }
        if data.offDays.contains(key) {
            return .off
        }
        if date == todayStart {
            return StreakRules.isDue(data, day: date, calendar: calendar) ? .today : .nonWork
        }
        if date >= earliest, StreakRules.isDue(data, day: date, calendar: calendar) {
            return .missed
        }
        return .nonWork
    }

    /// 0 = Thứ Hai … 6 = Chủ Nhật.
    private static func mondayBasedColumn(for date: Date, calendar: Calendar) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }
}
