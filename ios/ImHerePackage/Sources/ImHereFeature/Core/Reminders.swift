import Foundation
import UserNotifications
import AlarmKit
import SwiftUI
import os

/// Một lời nhắc đã lên kế hoạch (chưa gửi cho hệ thống).
public struct PlannedReminder: Equatable, Sendable {
    public let id: String
    public let fireDate: Date
    public let body: String
    public let usesAlarm: Bool

    public init(id: String, fireDate: Date, body: String, usesAlarm: Bool = false) {
        self.id = id
        self.fireDate = fireDate
        self.body = body
        self.usesAlarm = usesAlarm
    }
}

/// Lên kế hoạch nhắc nhở — hàm thuần, không đụng tới hệ thống.
public enum ReminderPlanner {
    /// Tiền tố id của mọi lời nhắc do app đặt.
    public static let idPrefix = "imhere.reminder."

    /// Các lời nhắc cho `days` ngày tính từ hôm nay:
    /// - Nhắc vào (nếu `remindersOn`): ngày phải có mặt, chưa check-in.
    /// - Nhắc ra về (nếu `checkoutRemindersOn`): chỉ hôm nay, khi đã check-in mà chưa ra về.
    /// Mỗi mốc gồm lời nhắc đúng giờ và các lần nhắc lại còn ở sau `now`.
    /// Kết quả sắp xếp theo thời gian.
    /// Tối đa 14 ngày × (1 + 3) = 56 lời nhắc. Hôm nay chỉ có thể nhắc một trong hai mốc.
    public static let maxRepeats = 3

    public static func plan(
        _ data: AttendanceData,
        now: Date,
        calendar: Calendar,
        days: Int = 14
    ) -> [PlannedReminder] {
        guard days > 0 else { return [] }

        let todayStart = calendar.startOfDay(for: now)
        var reminders: [PlannedReminder] = []
        let repeats = min(max(data.reminderRepeats, 0), maxRepeats)
        let interval = TimeInterval(max(1, data.reminderRepeatMinutes)) * 60

        func appendReminders(id: String, at time: Date, body: String) {
            for index in 0...repeats {
                let fireDate = time.addingTimeInterval(TimeInterval(index) * interval)
                guard fireDate > now else { continue }
                let suffix = index == 0 ? "" : ".\(index)"
                reminders.append(
                    PlannedReminder(
                        id: idPrefix + id + suffix,
                        fireDate: fireDate,
                        body: body,
                        usesAlarm: index > 0 && data.alarmRemindersOn
                    )
                )
            }
        }

        if data.remindersOn {
            let streak = StreakRules.streak(data, today: now, calendar: calendar)
            let body = streak > 0
                ? "Streak \(streak) ngày đang chờ bạn đó."
                : "Chưa thấy bạn đâu, giữ thẻ để có mặt nhé."

            for offset in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: offset, to: todayStart) else { continue }
                let key = calendar.dayKey(for: day)
                guard StreakRules.isDue(data, day: day, calendar: calendar),
                      data.checkins[key] == nil,
                      let start = calendar.date(
                        bySettingHour: data.workStartHour,
                        minute: data.workStartMinute,
                        second: 0,
                        of: day
                      )
                else { continue }
                appendReminders(id: key, at: start, body: body)
            }
        }

        if data.checkoutRemindersOn {
            let todayKey = calendar.dayKey(for: now)
            if let todayCheckIn = data.checkins[todayKey],
               todayCheckIn.checkOut == nil,
               let end = calendar.date(
                bySettingHour: data.workEndHour,
                minute: data.workEndMinute,
                second: 0,
                of: todayStart
               )
            {
                appendReminders(
                    id: "out." + todayKey,
                    at: end,
                    body: "Tới giờ về rồi, giữ thẻ để ra về nhé."
                )
            }
        }

        return reminders.sorted { $0.fireDate < $1.fireDate }
    }
}

/// Đặt / xoá thông báo cục bộ theo kế hoạch của `ReminderPlanner`.
@MainActor
public final class ReminderService {
    private static let logger = Logger(subsystem: "io.github.duong6003.imhere", category: "ReminderService")

    private let center: UNUserNotificationCenter
    private var pendingSchedule: (reminders: [PlannedReminder], calendar: Calendar)?
    private var isRescheduling = false

    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    /// Xin quyền thông báo (alert + sound). Lỗi thì trả `false`.
    public func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            Self.logger.error("Không xin được quyền thông báo: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Đồng bộ những lời nhắc đang chờ với dữ liệu hiện tại.
    /// Không xin quyền ở đây: chưa có quyền thì hệ thống tự bỏ qua.
    public func reschedule(
        for data: AttendanceData,
        now: Date = .now,
        calendar: Calendar = .current
    ) async {
        self.pendingSchedule = (ReminderPlanner.plan(data, now: now, calendar: calendar), calendar)
        guard !self.isRescheduling else { return }
        self.isRescheduling = true
        defer { self.isRescheduling = false }

        // Chỉ một lượt được thay lịch hệ thống tại một thời điểm để ảnh vừa chụp luôn được tính sau cùng.
        while let schedule = self.pendingSchedule {
            self.pendingSchedule = nil
            await self.replaceSchedule(with: schedule.reminders, calendar: schedule.calendar)
        }
    }

    private func replaceSchedule(with reminders: [PlannedReminder], calendar: Calendar) async {
        let pending = await center.pendingNotificationRequests()
        let desired = Set(reminders.map(\.id))
        let existing = Dictionary(uniqueKeysWithValues: pending
            .filter { $0.identifier.hasPrefix(ReminderPlanner.idPrefix) }
            .map { ($0.identifier, $0) })
        let stale = existing.keys.filter { !desired.contains($0) }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }

        let alarmIDs: Set<String>
        if #available(iOS 26.1, *) {
            alarmIDs = await ReminderAlarms.reschedule(reminders.filter(\.usesAlarm))
        } else {
            alarmIDs = []
        }
        let replacedByAlarms = alarmIDs.filter { existing[$0] != nil }
        if !replacedByAlarms.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: Array(replacedByAlarms))
        }

        for reminder in reminders where !alarmIDs.contains(reminder.id) {
            guard self.pendingSchedule == nil else { break }
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
            if let request = existing[reminder.id],
               let trigger = request.trigger as? UNCalendarNotificationTrigger,
               !trigger.repeats, trigger.dateComponents == parts,
               request.content.title == "imin", request.content.body == reminder.body,
               request.content.sound != nil {
                continue
            }

            let content = UNMutableNotificationContent()
            content.title = "imin"
            content.body = reminder.body
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            let request = UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
            do {
                try await center.add(request)
            } catch {
                Self.logger.error("Không đặt được nhắc \(reminder.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

extension PlannedReminder {
    /// Nhắc có mặt (kể cả nhắc lại); nhắc ra về có id dạng `…out.<ngày>`.
    var isCheckIn: Bool { !id.hasPrefix(ReminderPlanner.idPrefix + "out.") }
}

/// Nhắc lại bằng báo thức hệ thống, kể cả khi máy để im lặng.
@available(iOS 26.1, *)
@MainActor
public enum ReminderAlarms {
    private struct Metadata: AlarmMetadata {}
    private static let logger = Logger(subsystem: "io.github.duong6003.imhere", category: "ReminderAlarms")

    /// Hỏi quyền báo thức. `true` nếu được phép.
    public static func requestAuthorization() async -> Bool {
        do {
            let state = try await AlarmManager.shared.requestAuthorization()
            logger.info("Quyền báo thức: \(String(describing: state), privacy: .public)")
            return state == .authorized
        } catch {
            logger.error("Không xin được quyền báo thức: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Huỷ báo thức cũ và trả về ID của những lời nhắc đã đặt được bằng báo thức.
    static func reschedule(_ reminders: [PlannedReminder]) async -> Set<String> {
        let manager = AlarmManager.shared
        for alarm in (try? manager.alarms) ?? [] {
            try? manager.cancel(id: alarm.id)
        }
        guard !reminders.isEmpty, manager.authorizationState == .authorized else { return [] }

        var scheduled: Set<String> = []
        for reminder in reminders {
            let title: LocalizedStringResource = reminder.isCheckIn ? "Tới giờ có mặt rồi" : "Tới giờ ra về rồi"
            let attributes = AlarmAttributes<Metadata>(
                presentation: AlarmPresentation(alert: .init(title: title)),
                tintColor: .orange
            )
            do {
                _ = try await manager.schedule(
                    id: UUID(),
                    configuration: .alarm(schedule: .fixed(reminder.fireDate), attributes: attributes)
                )
                scheduled.insert(reminder.id)
            } catch {
                logger.error("Không đặt được báo thức \(reminder.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        return scheduled
    }
}
