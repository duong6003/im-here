package io.github.duong6003.imhere.core

import java.text.Normalizer
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter

data class FriendStatsPerson(
    val id: String,
    val displayName: String,
    val username: String,
)

data class FriendMomentInput(
    val id: String,
    val senderId: String,
    val caption: String,
    val createdAt: Instant,
)

data class FriendDayGroup<T>(
    val dayKey: DayKey,
    val title: String,
    val items: List<T>,
)

data class FriendAttendanceSummary(
    val person: FriendStatsPerson,
    val totalDays: Int,
    val completeDays: Int,
    val missingAllDays: List<String>,
    val missingCheckInDays: List<String>,
    val missingCheckOutDays: List<String>,
)

data class LateDayDetail(
    val label: String,
    val lateMinutes: Int,
)

data class LateRankingEntry(
    val person: FriendStatsPerson,
    val lateDaysCount: Int,
    val totalLateMinutes: Int,
    val details: List<LateDayDetail>,
)

object FriendsStats {
    private val bannerFormatter = DateTimeFormatter.ofPattern("dd/MM/yyyy")
    private val shortFormatter = DateTimeFormatter.ofPattern("dd/MM")

    fun formatDayBanner(date: LocalDate): String = "Ngày ${date.format(bannerFormatter)}"

    fun formatShortDayMonth(date: LocalDate): String = date.format(shortFormatter)

    fun <T> groupMomentsByDay(
        items: List<T>,
        zone: ZoneId,
        createdAt: (T) -> Instant,
    ): List<FriendDayGroup<T>> {
        val grouped = linkedMapOf<DayKey, Pair<LocalDate, MutableList<T>>>()
        for (item in items) {
            val zdt = createdAt(item).atZone(zone)
            val localDate = zdt.toLocalDate()
            val key = zdt.dayKey()
            val bucket = grouped[key]
            if (bucket != null) {
                bucket.second.add(item)
            } else {
                grouped[key] = localDate to mutableListOf(item)
            }
        }
        return grouped.entries
            .sortedByDescending { it.key }
            .map { (key, pair) ->
                FriendDayGroup(
                    dayKey = key,
                    title = formatDayBanner(pair.first),
                    items = pair.second,
                )
            }
    }

    fun computeAttendanceStats(
        people: List<FriendStatsPerson>,
        moments: List<FriendMomentInput>,
        startDate: LocalDate,
        endDate: LocalDate,
        workdaysOnly: Boolean,
        zone: ZoneId,
    ): List<FriendAttendanceSummary> {
        if (endDate.isBefore(startDate)) return emptyList()

        val daysToCheck = buildList<Pair<DayKey, String>> {
            var cur = startDate
            while (!cur.isAfter(endDate)) {
                val wd = cur.dayOfWeek.value // 1=Mon .. 7=Sun
                if (!workdaysOnly || wd in 1..5) {
                    add(cur.atStartOfDay(zone).dayKey() to formatShortDayMonth(cur))
                }
                cur = cur.plusDays(1)
            }
        }

        val byUserDay = moments.groupBy { m ->
            val key = zone.dayKey(m.createdAt)
            "${m.senderId}::$key"
        }

        return people.map { person ->
            var completeDays = 0
            val missingAll = mutableListOf<String>()
            val missingIn = mutableListOf<String>()
            val missingOut = mutableListOf<String>()

            for ((dayKey, label) in daysToCheck) {
                val list = byUserDay["${person.id}::$dayKey"].orEmpty()
                when {
                    list.isEmpty() -> missingAll.add(label)
                    list.size == 1 -> {
                        val cap = list.first().caption.trim().lowercase()
                        if (cap.contains("ra về")) {
                            missingIn.add(label)
                        } else {
                            missingOut.add(label)
                        }
                    }
                    else -> completeDays += 1
                }
            }

            FriendAttendanceSummary(
                person = person,
                totalDays = daysToCheck.size,
                completeDays = completeDays,
                missingAllDays = missingAll,
                missingCheckInDays = missingIn,
                missingCheckOutDays = missingOut,
            )
        }
    }

    fun computeLateLeaderboard(
        people: List<FriendStatsPerson>,
        moments: List<FriendMomentInput>,
        startDate: LocalDate,
        endDate: LocalDate,
        workdaysOnly: Boolean,
        workStartHour: Int,
        workStartMinute: Int,
        zone: ZoneId,
    ): List<LateRankingEntry> {
        if (endDate.isBefore(startDate)) return emptyList()
        val startMinutes = workStartHour * 60 + workStartMinute
        val daysToCheck = buildList<Pair<DayKey, String>> {
            var cur = startDate
            while (!cur.isAfter(endDate)) {
                val wd = cur.dayOfWeek.value
                if (!workdaysOnly || wd in 1..5) {
                    add(cur.atStartOfDay(zone).dayKey() to formatShortDayMonth(cur))
                }
                cur = cur.plusDays(1)
            }
        }
        val byUserDay = moments.groupBy { m -> "${m.senderId}::${zone.dayKey(m.createdAt)}" }

        return people.map { person ->
            val details = mutableListOf<LateDayDetail>()
            for ((dayKey, label) in daysToCheck) {
                val checkIn = byUserDay["${person.id}::$dayKey"].orEmpty()
                    .filterNot { it.caption.trim().lowercase().contains("ra về") }
                    .minByOrNull { it.createdAt }
                    ?: continue
                val local = checkIn.createdAt.atZone(zone).toLocalTime()
                val late = (local.hour * 60 + local.minute) - startMinutes
                if (late > 0) details.add(LateDayDetail(label, late))
            }
            LateRankingEntry(
                person = person,
                lateDaysCount = details.size,
                totalLateMinutes = details.sumOf { it.lateMinutes },
                details = details,
            )
        }.sortedWith(
            compareByDescending<LateRankingEntry> { it.lateDaysCount }
                .thenByDescending { it.totalLateMinutes }
                .thenBy { it.person.displayName.lowercase() },
        )
    }

    fun buildGroupShareLink(inviteCode: String): String =
        "imhere://join?code=${inviteCode.trim().uppercase()}"

    fun extractInviteCode(input: String): String? {
        val trimmed = input.trim()
        if (trimmed.isEmpty()) return null
        val match = Regex("""[?&]code=([A-Za-z0-9_-]{4,24})""", RegexOption.IGNORE_CASE).find(trimmed)
        val raw = match?.groupValues?.getOrNull(1) ?: trimmed
        val clean = raw.trim().uppercase()
        return clean.takeIf { Regex("""^[A-Z0-9_-]{4,24}$""").matches(it) }
    }

    fun normalizeVietnamese(input: String): String {
        val replaced = input.replace('đ', 'd').replace('Đ', 'D')
        val decomposed = Normalizer.normalize(replaced, Normalizer.Form.NFD)
        return decomposed
            .replace(Regex("""\p{InCombiningDiacriticalMarks}+"""), "")
            .lowercase()
            .replace(Regex("""\s+"""), " ")
            .trim()
    }

    fun generateUsernameFromDisplayName(displayName: String, suffix: String): String {
        val base = normalizeVietnamese(displayName)
            .replace(Regex("""[^a-z0-9]+"""), "_")
            .trim('_')
            .take(18)
            .ifEmpty { "user" }
        val cleanSuffix = suffix.lowercase().replace(Regex("""[^a-z0-9]"""), "").take(5).ifEmpty { "01" }
        return "${base}_$cleanSuffix".take(24)
    }

    fun <T> searchByDisplayName(
        query: String,
        items: List<T>,
        displayName: (T) -> String,
    ): List<T> {
        val q = normalizeVietnamese(query)
        if (q.isEmpty()) return items
        val tokens = q.split(' ').filter { it.isNotEmpty() }

        return items.mapNotNull { item ->
            val rawName = displayName(item)
            val norm = normalizeVietnamese(rawName)
            val words = norm.split(' ').filter { it.isNotEmpty() }
            val score = when {
                norm == q -> 100
                norm.startsWith(q) -> 85
                words.any { it.startsWith(q) } -> 75
                tokens.size > 1 && tokens.all { t -> words.any { it.startsWith(t) } } -> 70
                norm.contains(q) -> 55
                tokens.all { t -> norm.contains(t) } -> 45
                isFuzzySubsequence(q, norm) || words.any { levenshtein(q, it) <= 1 } -> 25
                else -> 0
            }
            if (score > 0) item to score else null
        }
            .sortedWith(compareByDescending<Pair<T, Int>> { it.second }.thenBy { normalizeVietnamese(displayName(it.first)) })
            .map { it.first }
    }

    private fun isFuzzySubsequence(query: String, target: String): Boolean {
        if (query.length < 2) return false
        var qi = 0
        for (ch in target) {
            if (ch == query[qi]) {
                qi++
                if (qi == query.length) return true
            }
        }
        return false
    }

    private fun levenshtein(a: String, b: String): Int {
        if (kotlin.math.abs(a.length - b.length) > 2) return 99
        val dp = IntArray(b.length + 1) { it }
        for (i in 1..a.length) {
            var prev = dp[0]
            dp[0] = i
            for (j in 1..b.length) {
                val temp = dp[j]
                dp[j] = if (a[i - 1] == b[j - 1]) prev else 1 + minOf(prev, dp[j], dp[j - 1])
                prev = temp
            }
        }
        return dp[b.length]
    }
}
