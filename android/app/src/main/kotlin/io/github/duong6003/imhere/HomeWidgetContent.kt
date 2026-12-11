package io.github.duong6003.imhere

import io.github.duong6003.imhere.core.AttendanceData
import io.github.duong6003.imhere.core.CarePrompt
import io.github.duong6003.imhere.core.DayText
import io.github.duong6003.imhere.core.TodayState
import io.github.duong6003.imhere.core.dayKey
import io.github.duong6003.imhere.ui.CompanionMood
import io.github.duong6003.imhere.ui.Sky
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit

internal data class HomeWidgetContent(
    val headline: String,
    val detail: String,
    val mood: CompanionMood,
    val destination: Destination = Destination.Today,
    val isRestDay: Boolean = false,
    val workProgress: Float? = null,
) {
    enum class Destination(val hint: String) {
        Today("Chạm để mở ứng dụng"),
        CheckIn("Chạm để mở camera có mặt"),
        CheckOut("Chạm để mở camera ra về"),
    }

    companion object {
        fun make(data: AttendanceData, now: Instant, zone: ZoneId, sky: Sky, dismissed: Collection<String>): HomeWidgetContent {
            val state = TodayState.make(data, now, zone, requiresCheckOutPhoto = true)
            val waiting = CompanionMood.forWaiting(sky)
            val local = now.atZone(zone)
            val minutes = local.hour * 60 + local.minute
            val afterWork = minutes >= data.workEndHour * 60 + data.workEndMinute
            return when (state.kind) {
                TodayState.Kind.checkedOut -> {
                    val entry = data.checkins[zone.dayKey(now)]
                    val arrival = entry?.arrivalTime?.let { DayText.clock(it, zone) } ?: "—"
                    val leave = entry?.checkOut?.time?.let { DayText.clock(it, zone) } ?: "—"
                    HomeWidgetContent("Đã ra về", "$arrival → $leave", if (sky.isDark) CompanionMood.Sleeping else CompanionMood.Joy,
                        workProgress = 1f)
                }
                TodayState.Kind.checkedIn -> {
                    val headline = "Vào ${state.bigDisplay}"
                    val arrival = data.checkins[zone.dayKey(now)]?.arrivalTime ?: now
                    val end = local.toLocalDate().atTime(data.workEndHour, data.workEndMinute).atZone(zone).toInstant()
                    val shiftSeconds = Duration.between(arrival, end).seconds
                    val progress = if (shiftSeconds <= 0) 1f else
                        (Duration.between(arrival, now).seconds.toFloat() / shiftSeconds).coerceIn(0f, 1f)
                    if (afterWork) HomeWidgetContent(headline, "Nhớ chụp ra về nhé", waiting, Destination.CheckOut,
                        workProgress = progress)
                    else HomeWidgetContent(headline, "Tan làm lúc ${DayText.clock(data.workEndHour, data.workEndMinute)}",
                        CompanionMood.Happy, workProgress = progress)
                }
                TodayState.Kind.off -> HomeWidgetContent("Hôm nay nghỉ", "Nghỉ ngơi nhé", CompanionMood.Sleeping, isRestDay = true)
                TodayState.Kind.notWorkDay -> HomeWidgetContent("Ngày nghỉ", "Hôm nay được nghỉ", CompanionMood.Sleeping, isRestDay = true)
                TodayState.Kind.beforeStart, TodayState.Kind.late, TodayState.Kind.firstDay -> {
                    if (minutes >= data.workStartHour * 60 + data.workStartMinute) {
                        HomeWidgetContent("Chưa có mặt", if (afterWork) "Kịp trước nửa đêm" else "Vẫn kịp · Chạm chụp",
                            waiting, Destination.CheckIn)
                    } else {
                        val headline = "Vào lúc ${DayText.clock(data.workStartHour, data.workStartMinute)}"
                        val care = CarePrompt.make(data, dismissed, now, zone)
                        if (care != null) HomeWidgetContent(if (care.kind == CarePrompt.Kind.Missed) "Chào ngày mới" else headline, care.widgetMessage, waiting)
                        else HomeWidgetContent(headline, "Chạm để có mặt", waiting, Destination.CheckIn)
                    }
                }
            }
        }

        fun nextUpdate(data: AttendanceData, now: Instant, zone: ZoneId): Instant {
            val local = now.atZone(zone)
            val nextHour = local.truncatedTo(ChronoUnit.HOURS).plusHours(1).toInstant()
            val midnight = local.toLocalDate().plusDays(1).atStartOfDay(zone).toInstant()
            val workTimes = listOf(data.workStartHour to data.workStartMinute, data.workEndHour to data.workEndMinute)
            return buildList {
                add(nextHour)
                add(midnight)
                for ((hour, minute) in workTimes + listOf(5 to 23, 10 to 23, 16 to 23, 19 to 23)) {
                    if (hour in 0..23 && minute in 0..59) {
                        val time = local.toLocalDate().atTime(hour, minute)
                        val instant = zone.rules.getTransition(time)?.takeIf { it.isGap }?.instant ?: time.atZone(zone).toInstant()
                        if (instant > now) add(instant)
                    }
                }
            }.min()
        }

    }
}
