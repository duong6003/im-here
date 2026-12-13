package io.github.duong6003.imhere.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

class FriendsStatsTest {
    private val zone = ZoneId.of("Asia/Ho_Chi_Minh")

    private fun instant(year: Int, month: Int, day: Int, hour: Int, minute: Int) =
        ZonedDateTime.of(year, month, day, hour, minute, 0, 0, zone).toInstant()

    @Test
    fun `groups moments by day newest first`() {
        val moments = listOf(
            FriendMomentInput("1", "u1", "Có mặt", instant(2026, 12, 11, 8, 30)),
            FriendMomentInput("2", "u1", "Ra về rồi", instant(2026, 12, 11, 17, 45)),
            FriendMomentInput("3", "u2", "Có mặt", instant(2026, 12, 10, 9, 5)),
        )

        val groups = FriendsStats.groupMomentsByDay(moments, zone) { it.createdAt }
        assertEquals(2, groups.size)
        assertEquals("Ngày 11/12/2026", groups[0].title)
        assertEquals(2, groups[0].items.size)
        assertEquals("Ngày 10/12/2026", groups[1].title)
        assertEquals(1, groups[1].items.size)
    }

    @Test
    fun `computes missing check-in, missing check-out, and absent days`() {
        val moments = listOf(
            FriendMomentInput("1", "u1", "Có mặt", instant(2026, 12, 11, 8, 30)),
            FriendMomentInput("2", "u1", "Ra về rồi", instant(2026, 12, 11, 17, 45)),
            FriendMomentInput("3", "u2", "Có mặt", instant(2026, 12, 11, 9, 5)),
            FriendMomentInput("4", "u1", "Ra về rồi", instant(2026, 12, 10, 18, 0)),
        )

        val people = listOf(
            FriendStatsPerson("u1", "An", "an"),
            FriendStatsPerson("u2", "Bình", "binh"),
        )

        val stats = FriendsStats.computeAttendanceStats(
            people = people,
            moments = moments,
            startDate = LocalDate.of(2026, 12, 10),
            endDate = LocalDate.of(2026, 12, 11),
            workdaysOnly = true,
            zone = zone,
        )

        assertEquals(1, stats[0].completeDays)
        assertEquals(listOf("10/12"), stats[0].missingCheckInDays)
        assertEquals(emptyList<String>(), stats[0].missingAllDays)

        assertEquals(0, stats[1].completeDays)
        assertEquals(listOf("10/12"), stats[1].missingAllDays)
        assertEquals(listOf("11/12"), stats[1].missingCheckOutDays)
    }

    @Test
    fun `extractInviteCode parses raw code and share link`() {
        assertEquals("ABC12345", FriendsStats.extractInviteCode("abc12345"))
        assertEquals("TEAM99", FriendsStats.extractInviteCode("imhere://join?code=team99"))
        assertEquals("CORP_1", FriendsStats.extractInviteCode("https://imin.app/join?foo=1&code=corp_1&bar=2"))
        assertEquals("imhere://join?code=ABC12345", FriendsStats.buildGroupShareLink("abc12345"))
        assertEquals(null, FriendsStats.extractInviteCode("   "))
    }

    @Test
    fun `computeLateLeaderboard ranks members by late days and total minutes`() {
        val alice = FriendStatsPerson("u1", "Alice", "alice")
        val bob = FriendStatsPerson("u2", "Bob", "bob")
        val day1 = LocalDate.of(2026, 12, 10)
        val day2 = LocalDate.of(2026, 12, 11)
        val moments = listOf(
            FriendMomentInput("m1", "u1", "Có mặt", day1.atTime(8, 45).atZone(zone).toInstant()), // +15m vs 08:30
            FriendMomentInput("m2", "u1", "Có mặt", day2.atTime(8, 40).atZone(zone).toInstant()), // +10m vs 08:30
            FriendMomentInput("m3", "u2", "Có mặt", day1.atTime(9, 0).atZone(zone).toInstant()),  // +30m vs 08:30
        )
        val ranking = FriendsStats.computeLateLeaderboard(
            people = listOf(bob, alice),
            moments = moments,
            startDate = day1,
            endDate = day2,
            workdaysOnly = true,
            workStartHour = 8,
            workStartMinute = 30,
            zone = zone,
        )
        assertEquals("u1", ranking[0].person.id)
        assertEquals(2, ranking[0].lateDaysCount)
        assertEquals(25, ranking[0].totalLateMinutes)
        assertEquals("u2", ranking[1].person.id)
        assertEquals(1, ranking[1].lateDaysCount)
        assertEquals(30, ranking[1].totalLateMinutes)
    }

    @Test
    fun `searchByDisplayName handles Vietnamese accents and fuzzy matching`() {
        val names = listOf("Trần Minh Tuấn", "Nguyễn Quang Hậu", "Lê Hoàng Nam", "Phạm Hậu")
        val byNoAccent = FriendsStats.searchByDisplayName("quang hau", names) { it }
        assertEquals(listOf("Nguyễn Quang Hậu"), byNoAccent)

        val byWordPrefix = FriendsStats.searchByDisplayName("hau", names) { it }
        assertEquals(listOf("Nguyễn Quang Hậu", "Phạm Hậu"), byWordPrefix)

        val byD = FriendsStats.searchByDisplayName("do", listOf("Đỗ Văn An", "Lê Bình")) { it }
        assertEquals(listOf("Đỗ Văn An"), byD)
    }
}
