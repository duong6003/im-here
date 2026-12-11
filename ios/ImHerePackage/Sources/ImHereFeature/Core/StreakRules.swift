import Foundation

public enum StreakFlameState: Hashable, Sendable {
    case empty
    case half(HalfDayStatus, isToday: Bool)
    case full
}

/// Quy tắc streak — hàm thuần, port từ `src/streak.ts`.
public enum StreakRules {
    /// Số ngày tối đa đi lùi khi tính streak.
    static let maxLookbackDays = 3650

    /// Ngày này có phải ngày phải có mặt không: không nghỉ, và là ngày làm hoặc tăng ca đã đánh dấu.
    public static func isDue(_ data: AttendanceData, day: Date, calendar: Calendar) -> Bool {
        let key = calendar.dayKey(for: day)
        if data.offDays.contains(key) { return false }
        return data.workDays.contains(calendar.component(.weekday, from: day))
            || data.overtimeDays.contains(key)
    }

    /// Đi lùi từ hôm nay: có mặt +1; vắng ở ngày phải làm (không tính hôm nay) thì dừng; còn lại bỏ qua.
    public static func streak(_ data: AttendanceData, today: Date, calendar: Calendar) -> Int {
        let todayStart = calendar.startOfDay(for: today)
        var count = 0
        for offset in 0..<maxLookbackDays {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) else { break }
            if data.checkins[calendar.dayKey(for: day)] != nil {
                count += 1
            } else if offset > 0, isDue(data, day: day, calendar: calendar) {
                break
            }
        }
        return count
    }

    /// Trạng thái của ngày có mặt gần nhất trong chuỗi hiện tại.
    public static func flameState(_ data: AttendanceData, today: Date, calendar: Calendar) -> StreakFlameState {
        guard !data.checkins.isEmpty else { return .empty }
        let todayStart = calendar.startOfDay(for: today)
        for offset in 0..<maxLookbackDays {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) else { break }
            if let checkIn = data.checkins[calendar.dayKey(for: day)] {
                if let status = checkIn.halfDayStatus {
                    return .half(status, isToday: offset == 0)
                }
                return .full
            }
            if offset > 0, isDue(data, day: day, calendar: calendar) { break }
        }
        return .empty
    }

    /// Streak dài nhất theo cùng quy tắc, trong cùng cửa sổ 3650 ngày tính đến hôm nay
    /// (nên luôn ≥ `streak`). Check-in sau hôm nay bị bỏ qua.
    public static func bestStreak(_ data: AttendanceData, today: Date, calendar: Calendar) -> Int {
        let todayStart = calendar.startOfDay(for: today)
        let earliest = data.checkins.keys.compactMap { calendar.date(for: $0) }.min()
        guard let earliest,
              let span = calendar.dateComponents([.day], from: earliest, to: todayStart).day
        else { return 0 }

        var best = 0
        var run = 0
        for offset in stride(from: min(span, maxLookbackDays - 1), through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) else { continue }
            if data.checkins[calendar.dayKey(for: day)] != nil {
                run += 1
                best = max(best, run)
            } else if offset > 0, isDue(data, day: day, calendar: calendar) {
                run = 0
            }
        }
        return best
    }

    /// Số phút so với giờ vào làm của cùng ngày (theo giờ:phút, bỏ qua giây). Âm = sớm, dương = muộn.
    public static func minutesFromStart(_ time: Date, data: AttendanceData, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        let minuteOfDay = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return minuteOfDay - (data.workStartHour * 60 + data.workStartMinute)
    }

    /// Giờ có mặt trung bình trong tháng chứa `inMonthOf`; `nil` nếu tháng chưa có ngày nào.
    public static func averageArrival(
        _ data: AttendanceData,
        inMonthOf reference: Date,
        calendar: Calendar
    ) -> (hour: Int, minute: Int)? {
        let month = calendar.dateComponents([.year, .month], from: reference)
        var total = 0
        var count = 0
        for (key, checkIn) in data.checkins {
            guard let day = calendar.date(for: key),
                  calendar.dateComponents([.year, .month], from: day) == month,
                  let arrival = checkIn.arrivalTime
            else { continue }
            let parts = calendar.dateComponents([.hour, .minute], from: arrival)
            total += (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            count += 1
        }
        guard count > 0 else { return nil }
        let average = Int((Double(total) / Double(count)).rounded())
        return (hour: average / 60, minute: average % 60)
    }

    /// Số phút làm việc giữa giờ vào và giờ ra; `nil` nếu thiếu một trong hai mốc.
    public static func workedMinutes(_ checkIn: CheckIn) -> Int? {
        guard let arrival = checkIn.arrivalTime, let checkOut = checkIn.checkOut else { return nil }
        return max(0, Int(checkOut.time.timeIntervalSince(arrival) / 60))
    }

    /// Số phút làm việc trung bình trong tháng chứa `inMonthOf` (chỉ tính ngày có cả vào và ra);
    /// `nil` nếu tháng chưa có ngày nào có giờ ra.
    public static func averageWorkedMinutes(
        _ data: AttendanceData,
        inMonthOf reference: Date,
        calendar: Calendar
    ) -> Int? {
        let month = calendar.dateComponents([.year, .month], from: reference)
        var total = 0
        var count = 0
        for (key, checkIn) in data.checkins {
            guard let day = calendar.date(for: key),
                  calendar.dateComponents([.year, .month], from: day) == month,
                  let minutes = workedMinutes(checkIn)
            else { continue }
            total += minutes
            count += 1
        }
        guard count > 0 else { return nil }
        return Int((Double(total) / Double(count)).rounded())
    }

    /// Tổng số phút làm việc trong tuần (bắt đầu Thứ Hai) chứa `weekOf`.
    /// Ngày đã ra lấy theo `workedMinutes`; ngày hôm nay đang làm chưa ra tính tới `now`;
    /// ngày cũ quên ra hoặc ngày tương lai không cộng.
    public static func weekWorkedMinutes(
        _ data: AttendanceData,
        weekOf reference: Date,
        now: Date,
        calendar: Calendar
    ) -> Int {
        let referenceStart = calendar.startOfDay(for: reference)
        let todayStart = calendar.startOfDay(for: now)
        let mondayOffset = (calendar.component(.weekday, from: referenceStart) + 5) % 7
        guard let weekStart = calendar.date(byAdding: .day, value: -mondayOffset, to: referenceStart) else {
            return 0
        }

        var total = 0
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: weekStart) else { continue }
            if day > todayStart { break }
            let key = calendar.dayKey(for: day)
            guard let checkIn = data.checkins[key] else { continue }
            if let worked = workedMinutes(checkIn) {
                total += worked
            } else if day == todayStart, let arrival = checkIn.arrivalTime {
                total += max(0, Int(now.timeIntervalSince(arrival) / 60))
            }
        }
        return total
    }

    /// Tỉ lệ đi làm trong tháng chứa `monthOf` tính tới `today`:
    /// - `present`: số ngày phải làm mà đã có mặt (tính tới hôm nay); có mặt ngày không phải làm không tính.
    /// - `required`: số ngày phải làm (`isDue`) từ lần có mặt đầu tiên tới hôm nay;
    ///   không tính hôm nay nếu hôm nay chưa có mặt.
    public static func monthAttendance(
        _ data: AttendanceData,
        monthOf reference: Date,
        today: Date,
        calendar: Calendar
    ) -> (present: Int, required: Int) {
        let todayStart = calendar.startOfDay(for: today)
        let earliest = data.checkins.keys
            .compactMap { calendar.date(for: $0) }
            .filter { $0 <= todayStart }
            .min()
        guard let earliest else { return (present: 0, required: 0) }

        return monthAttendance(data, monthOf: reference, todayStart: todayStart, earliest: earliest, calendar: calendar)
    }

    static func monthAttendance(
        _ data: AttendanceData,
        monthOf reference: Date,
        todayStart: Date,
        earliest: Date,
        calendar: Calendar
    ) -> (present: Int, required: Int) {
        let parts = calendar.dateComponents([.year, .month], from: reference)
        guard let year = parts.year,
              let month = parts.month,
              let firstOfMonth = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let dayRange = calendar.range(of: .day, in: .month, for: firstOfMonth)
        else { return (present: 0, required: 0) }

        var present = 0
        var required = 0
        for day in dayRange {
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
                continue
            }
            if date > todayStart { break }
            guard date >= earliest, isDue(data, day: date, calendar: calendar) else { continue }
            // Chỉ đếm ngày phải làm, để "có mặt" không bao giờ vượt "phải làm" (vd có mặt thứ Bảy chưa đánh dấu tăng ca).
            let isPresent = data.checkins[calendar.dayKey(for: date)] != nil
            if date == todayStart, !isPresent { continue }
            required += 1
            if isPresent { present += 1 }
        }
        return (present: present, required: required)
    }
}
