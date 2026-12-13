import Foundation

public struct FriendStatsPerson: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let username: String

    public init(id: String, displayName: String, username: String) {
        self.id = id
        self.displayName = displayName
        self.username = username
    }
}

public struct FriendMomentInput: Identifiable, Equatable, Sendable {
    public let id: String
    public let senderId: String
    public let caption: String
    public let createdAt: Date

    public init(id: String, senderId: String, caption: String, createdAt: Date) {
        self.id = id
        self.senderId = senderId
        self.caption = caption
        self.createdAt = createdAt
    }
}

public struct FriendDayGroup<Item: Identifiable & Sendable>: Identifiable, Sendable {
    public let dayKey: DayKey
    public let title: String
    public let items: [Item]

    public var id: DayKey { dayKey }
}

public struct FriendAttendanceSummary: Identifiable, Equatable, Sendable {
    public let person: FriendStatsPerson
    public let totalDays: Int
    public let completeDays: Int
    public let missingAllDays: [String]
    public let missingCheckInDays: [String]
    public let missingCheckOutDays: [String]

    public var id: String { person.id }
}

public struct LateDayDetail: Equatable, Sendable {
    public let label: String
    public let lateMinutes: Int
}

public struct LateRankingEntry: Identifiable, Equatable, Sendable {
    public let person: FriendStatsPerson
    public let lateDaysCount: Int
    public let totalLateMinutes: Int
    public let details: [LateDayDetail]

    public var id: String { person.id }
}

public enum FriendsStats {
    public static func formatDayBanner(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "Ngày %02d/%02d/%04d", parts.day ?? 1, parts.month ?? 1, parts.year ?? 2026)
    }

    public static func formatShortDayMonth(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return String(format: "%02d/%02d", parts.day ?? 1, parts.month ?? 1)
    }

    public static func groupMomentsByDay<Item: Identifiable & Sendable>(
        _ items: [Item],
        calendar: Calendar,
        createdAt: (Item) -> Date
    ) -> [FriendDayGroup<Item>] {
        var grouped: [DayKey: (date: Date, items: [Item])] = [:]
        for item in items {
            let date = createdAt(item)
            let key = calendar.dayKey(for: date)
            if var existing = grouped[key] {
                existing.items.append(item)
                grouped[key] = existing
            } else {
                grouped[key] = (date: calendar.startOfDay(for: date), items: [item])
            }
        }

        return grouped
            .sorted { $0.key > $1.key }
            .map { key, value in
                FriendDayGroup(
                    dayKey: key,
                    title: formatDayBanner(value.date, calendar: calendar),
                    items: value.items
                )
            }
    }

    public static func computeAttendanceStats(
        people: [FriendStatsPerson],
        moments: [FriendMomentInput],
        startDate: Date,
        endDate: Date,
        workdaysOnly: Bool,
        calendar: Calendar
    ) -> [FriendAttendanceSummary] {
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        guard end >= start else { return [] }

        var daysToCheck: [(key: DayKey, label: String)] = []
        var cursor = start
        while cursor <= end {
            let weekday = calendar.component(.weekday, from: cursor) // 1=Sun, 2=Mon..6=Fri, 7=Sat
            if !workdaysOnly || (2...6).contains(weekday) {
                daysToCheck.append((calendar.dayKey(for: cursor), formatShortDayMonth(cursor, calendar: calendar)))
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        let byUserDay = Dictionary(grouping: moments) { moment in
            "\(moment.senderId)::\(calendar.dayKey(for: moment.createdAt))"
        }

        return people.map { person in
            var completeDays = 0
            var missingAll: [String] = []
            var missingIn: [String] = []
            var missingOut: [String] = []

            for day in daysToCheck {
                let list = byUserDay["\(person.id)::\(day.key)"] ?? []
                if list.isEmpty {
                    missingAll.append(day.label)
                } else if list.count == 1 {
                    let cap = list[0].caption.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if cap.contains("ra về") {
                        missingIn.append(day.label)
                    } else {
                        missingOut.append(day.label)
                    }
                } else {
                    completeDays += 1
                }
            }

            return FriendAttendanceSummary(
                person: person,
                totalDays: daysToCheck.count,
                completeDays: completeDays,
                missingAllDays: missingAll,
                missingCheckInDays: missingIn,
                missingCheckOutDays: missingOut
            )
        }
    }

    public static func computeLateLeaderboard(
        people: [FriendStatsPerson],
        moments: [FriendMomentInput],
        startDate: Date,
        endDate: Date,
        workdaysOnly: Bool,
        workStartHour: Int,
        workStartMinute: Int,
        calendar: Calendar
    ) -> [LateRankingEntry] {
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        guard end >= start else { return [] }
        let startMinutes = workStartHour * 60 + workStartMinute

        var daysToCheck: [(key: DayKey, label: String)] = []
        var cursor = start
        while cursor <= end {
            let weekday = calendar.component(.weekday, from: cursor)
            if !workdaysOnly || (2...6).contains(weekday) {
                daysToCheck.append((calendar.dayKey(for: cursor), formatShortDayMonth(cursor, calendar: calendar)))
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        let byUserDay = Dictionary(grouping: moments) { moment in
            "\(moment.senderId)::\(calendar.dayKey(for: moment.createdAt))"
        }

        return people.map { person in
            var details: [LateDayDetail] = []
            for day in daysToCheck {
                let checkIn = (byUserDay["\(person.id)::\(day.key)"] ?? [])
                    .filter { !$0.caption.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().contains("ra về") }
                    .min(by: { $0.createdAt < $1.createdAt })
                guard let checkIn else { continue }
                let comps = calendar.dateComponents([.hour, .minute], from: checkIn.createdAt)
                let minuteOfDay = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
                let late = minuteOfDay - startMinutes
                if late > 0 {
                    details.append(LateDayDetail(label: day.label, lateMinutes: late))
                }
            }
            let total = details.reduce(0) { $0 + $1.lateMinutes }
            return LateRankingEntry(
                person: person,
                lateDaysCount: details.count,
                totalLateMinutes: total,
                details: details
            )
        }
        .sorted { a, b in
            if a.lateDaysCount != b.lateDaysCount { return a.lateDaysCount > b.lateDaysCount }
            if a.totalLateMinutes != b.totalLateMinutes { return a.totalLateMinutes > b.totalLateMinutes }
            return a.person.displayName.localizedCaseInsensitiveCompare(b.person.displayName) == .orderedAscending
        }
    }

    public static func buildGroupShareLink(inviteCode: String) -> String {
        "imhere://join?code=\(inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())"
    }

    public static func extractInviteCode(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let components = URLComponents(string: trimmed),
           let code = components.queryItems?.first(where: { $0.name.lowercased() == "code" })?.value {
            let clean = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if clean.range(of: "^[A-Z0-9_-]{4,24}$", options: .regularExpression) != nil {
                return clean
            }
        }
        let clean = trimmed.uppercased()
        if clean.range(of: "^[A-Z0-9_-]{4,24}$", options: .regularExpression) != nil {
            return clean
        }
        return nil
    }

    public static func normalizeVietnamese(_ input: String) -> String {
        let replaced = input.replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
        let folded = replaced.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return folded
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func generateUsername(fromDisplayName displayName: String, suffix: String) -> String {
        let norm = normalizeVietnamese(displayName)
        let mapped = norm.map { ch -> Character in
            (ch.isASCII && (ch.isLetter || ch.isNumber)) ? ch : "_"
        }
        let collapsed = String(mapped)
            .components(separatedBy: "_")
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        let base = String((collapsed.isEmpty ? "user" : collapsed).prefix(18))
        let cleanSuffix = String(suffix.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(5))
        return String("\(base)_\(cleanSuffix.isEmpty ? "01" : cleanSuffix)".prefix(24))
    }

    public static func searchByDisplayName<T>(
        query: String,
        items: [T],
        displayName: (T) -> String
    ) -> [T] {
        let q = normalizeVietnamese(query)
        guard !q.isEmpty else { return items }
        let tokens = q.split(separator: " ").map(String.init)

        return items.compactMap { item -> (T, Int)? in
            let norm = normalizeVietnamese(displayName(item))
            let words = norm.split(separator: " ").map(String.init)
            let score: Int
            if norm == q {
                score = 100
            } else if norm.hasPrefix(q) {
                score = 85
            } else if words.contains(where: { $0.hasPrefix(q) }) {
                score = 75
            } else if tokens.count > 1 && tokens.allSatisfy({ t in words.contains(where: { $0.hasPrefix(t) }) }) {
                score = 70
            } else if norm.contains(q) {
                score = 55
            } else if tokens.allSatisfy({ norm.contains($0) }) {
                score = 45
            } else if isFuzzySubsequence(query: q, target: norm) {
                score = 25
            } else {
                score = 0
            }
            return score > 0 ? (item, score) : nil
        }
        .sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            return normalizeVietnamese(displayName(a.0)) < normalizeVietnamese(displayName(b.0))
        }
        .map(\.0)
    }

    private static func isFuzzySubsequence(query: String, target: String) -> Bool {
        guard query.count >= 2 else { return false }
        var idx = query.startIndex
        for ch in target {
            if ch == query[idx] {
                idx = query.index(after: idx)
                if idx == query.endIndex { return true }
            }
        }
        return false
    }
}
