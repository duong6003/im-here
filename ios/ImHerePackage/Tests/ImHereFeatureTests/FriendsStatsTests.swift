import Foundation
import Testing
@testable import ImHereFeature

@Suite("FriendsStats")
struct FriendsStatsTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        return cal
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test("groups moments by day newest first")
    func groupMomentsByDay() {
        let moments = [
            FriendMomentInput(id: "1", senderId: "u1", caption: "Có mặt", createdAt: date(2026, 12, 11, 8, 30)),
            FriendMomentInput(id: "2", senderId: "u1", caption: "Ra về rồi", createdAt: date(2026, 12, 11, 17, 45)),
            FriendMomentInput(id: "3", senderId: "u2", caption: "Có mặt", createdAt: date(2026, 12, 10, 9, 5)),
        ]

        let groups = FriendsStats.groupMomentsByDay(moments, calendar: calendar) { $0.createdAt }
        #expect(groups.count == 2)
        #expect(groups[0].title == "Ngày 11/12/2026")
        #expect(groups[0].items.count == 2)
        #expect(groups[1].title == "Ngày 10/12/2026")
        #expect(groups[1].items.count == 1)
    }

    @Test("computes missing check-in, missing check-out, and absent days")
    func computeStats() {
        let moments = [
            FriendMomentInput(id: "1", senderId: "u1", caption: "Có mặt", createdAt: date(2026, 12, 11, 8, 30)),
            FriendMomentInput(id: "2", senderId: "u1", caption: "Ra về rồi", createdAt: date(2026, 12, 11, 17, 45)),
            FriendMomentInput(id: "3", senderId: "u2", caption: "Có mặt", createdAt: date(2026, 12, 11, 9, 5)),
            FriendMomentInput(id: "4", senderId: "u1", caption: "Ra về rồi", createdAt: date(2026, 12, 10, 18, 0)),
        ]

        let people = [
            FriendStatsPerson(id: "u1", displayName: "An", username: "an"),
            FriendStatsPerson(id: "u2", displayName: "Bình", username: "binh"),
        ]

        let stats = FriendsStats.computeAttendanceStats(
            people: people,
            moments: moments,
            startDate: date(2026, 12, 10),
            endDate: date(2026, 12, 11),
            workdaysOnly: true,
            calendar: calendar
        )

        #expect(stats[0].completeDays == 1)
        #expect(stats[0].missingCheckInDays == ["10/12"])
        #expect(stats[0].missingAllDays.isEmpty)

        #expect(stats[1].completeDays == 0)
        #expect(stats[1].missingAllDays == ["10/12"])
        #expect(stats[1].missingCheckOutDays == ["11/12"])
    }

    @Test func extractInviteCodeParsesRawAndLink() {
        #expect(FriendsStats.extractInviteCode(from: "abc12345") == "ABC12345")
        #expect(FriendsStats.extractInviteCode(from: "imhere://join?code=team99") == "TEAM99")
        #expect(FriendsStats.buildGroupShareLink(inviteCode: "abc12345") == "imhere://join?code=ABC12345")
        #expect(FriendsStats.extractInviteCode(from: "   ") == nil)
    }

    @Test func computeLateLeaderboardRanksByDaysAndMinutes() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .current
        let alice = FriendStatsPerson(id: "u1", displayName: "Alice", username: "alice")
        let bob = FriendStatsPerson(id: "u2", displayName: "Bob", username: "bob")
        let d1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 8, minute: 45))!
        let d2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 8, minute: 40))!
        let b1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9, minute: 0))!
        let moments = [
            FriendMomentInput(id: "m1", senderId: "u1", caption: "Có mặt", createdAt: d1),
            FriendMomentInput(id: "m2", senderId: "u1", caption: "Có mặt", createdAt: d2),
            FriendMomentInput(id: "m3", senderId: "u2", caption: "Có mặt", createdAt: b1),
        ]
        let ranking = FriendsStats.computeLateLeaderboard(
            people: [bob, alice],
            moments: moments,
            startDate: d1,
            endDate: d2,
            workdaysOnly: true,
            workStartHour: 8,
            workStartMinute: 30,
            calendar: cal
        )
        #expect(ranking[0].person.id == "u1")
        #expect(ranking[0].lateDaysCount == 2)
        #expect(ranking[0].totalLateMinutes == 25)
        #expect(ranking[1].person.id == "u2")
        #expect(ranking[1].lateDaysCount == 1)
        #expect(ranking[1].totalLateMinutes == 30)
    }

    @Test func searchByDisplayNameHandlesVietnameseAccents() {
        let names = ["Trần Minh Tuấn", "Nguyễn Quang Hậu", "Lê Hoàng Nam", "Phạm Hậu"]
        let res = FriendsStats.searchByDisplayName(query: "quang hau", items: names) { $0 }
        #expect(res == ["Nguyễn Quang Hậu"])

        let wordPrefix = FriendsStats.searchByDisplayName(query: "hau", items: names) { $0 }
        #expect(wordPrefix == ["Nguyễn Quang Hậu", "Phạm Hậu"])

        let dRes = FriendsStats.searchByDisplayName(query: "do", items: ["Đỗ Văn An", "Lê Bình"]) { $0 }
        #expect(dRes == ["Đỗ Văn An"])
    }
}
