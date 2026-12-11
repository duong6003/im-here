package io.github.duong6003.imhere

import io.github.duong6003.imhere.core.AttendanceData
import io.github.duong6003.imhere.core.CameraCaptureMode
import io.github.duong6003.imhere.core.CameraFacing
import io.github.duong6003.imhere.core.PiPCorner
import io.github.duong6003.imhere.core.CheckIn
import io.github.duong6003.imhere.core.CheckOut
import io.github.duong6003.imhere.core.PhotoKind
import io.github.duong6003.imhere.ui.CompanionMood
import io.github.duong6003.imhere.ui.Sky
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class ReminderAndWidgetTest {
    private val zone = ZoneId.of("Asia/Ho_Chi_Minh")
    private val day = "2026-12-11"
    private val arrival = CheckIn(at(day, "09:02"), "$day.jpg")
    private val departure = CheckOut(at(day, "18:04"), "$day-out.jpg")
    private val settings = AttendanceData(checkoutRemindersOn = true, alarmRemindersOn = true)
    private val checkedIn = settings.copy(checkins = mapOf(day to arrival))
    private val checkedOut = checkedIn.copy(checkins = mapOf(day to arrival.copy(checkOut = departure)))

    @Test
    fun `delivery rechecks each attendance milestone and retains the right repeats`() {
        val morning = remindersForDelivery(settings, at(day, "09:10"), zone)
        assertEquals(listOf(at(day, "09:00"), at(day, "09:10")), morning.map { it.fireDate })
        assertEquals(listOf(false, true), morning.map { it.usesAlarm })
        assertTrue(morning.none { it.isCheckout })

        val leaving = remindersForDelivery(checkedIn, at(day, "18:10"), zone)
        assertEquals(listOf(at(day, "18:00"), at(day, "18:10")), leaving.map { it.fireDate })
        assertTrue(leaving.all { it.isCheckout })
        assertTrue(remindersForDelivery(checkedOut, at(day, "18:10"), zone).isEmpty())
        assertTrue(remindersForDelivery(settings.copy(offDays = setOf(day)), at(day, "09:10"), zone).isEmpty())
    }

    @Test
    fun `delivery allows midnight arrival but rejects reminders from a previous day`() {
        val data = settings.copy(workStartHour = 0, workEndHour = 23, workEndMinute = 59, workDays = (1..7).toSet())
        assertEquals(at(day, "00:00"), remindersForDelivery(data, at(day, "00:00"), zone).first().fireDate)
        val nextDay = "2026-12-12"
        val entries = data.copy(checkins = checkedIn.checkins)
        assertTrue(remindersForDelivery(entries, at(nextDay, "00:10"), zone).all {
            it.attendanceDay == nextDay && !it.isCheckout
        })
    }

    @Test
    fun `capture links and holds share early checkout and completed day rules`() {
        val before = TodayCapture.make(checkedIn, at(day, "16:59"), zone)!!
        val boundary = TodayCapture.make(checkedIn, at(day, "17:00"), zone)!!
        assertEquals(PhotoKind.checkOut, before.target.kind)
        assertTrue(before.needsConfirmation)
        assertFalse(boundary.needsConfirmation)
        assertEquals(PhotoKind.checkIn, TodayCapture.make(settings, at(day, "09:30"), zone)?.target?.kind)
        assertNull(TodayCapture.make(settings.copy(offDays = setOf(day)), at(day, "09:30"), zone))
        assertNull(TodayCapture.make(checkedOut, at(day, "20:00"), zone))
    }

    @Test
    fun `widget changes action on work boundaries and on each saved capture`() {
        fun home(data: AttendanceData, time: String, sky: Sky = Sky.Day) =
            HomeWidgetContent.make(data, at(day, time), zone, sky, emptySet())
        assertEquals("Vào lúc 9:00", home(settings, "08:59").headline)
        assertEquals("Chưa có mặt", home(settings, "09:00").headline)
        assertEquals(HomeWidgetContent.Destination.CheckIn, home(settings, "17:59").destination)
        assertEquals("Kịp trước nửa đêm", home(settings, "18:00").detail)
        assertEquals(HomeWidgetContent.Destination.Today, home(checkedIn, "17:59").destination)
        assertEquals(HomeWidgetContent.Destination.CheckOut, home(checkedIn, "18:00").destination)
        val dual = arrival.copy(secondaryPhotoFile = "$day-pip.jpg", cameraMode = CameraCaptureMode.dual,
            primaryCamera = CameraFacing.back, pipCorner = PiPCorner.bottomLeading)
        assertEquals(home(checkedIn, "18:00"), home(checkedIn.copy(checkins = mapOf(day to dual)), "18:00"))
        assertEquals("9:02 → 18:04", home(checkedOut, "18:04").detail)
        assertEquals(CompanionMood.Sleeping, home(checkedOut, "20:00", Sky.Night).mood)
        assertTrue(home(settings.copy(offDays = setOf(day)), "10:00").isRestDay)
    }

    @Test
    fun `widget progress measures the actual shift and clamps outside it`() {
        fun progress(data: AttendanceData, time: String) =
            HomeWidgetContent.make(data, at(day, time), zone, Sky.Day, emptySet()).workProgress

        assertNull(progress(settings, "12:00"))
        assertEquals(0f, progress(checkedIn, "09:02"))
        assertEquals(0.5f, progress(checkedIn, "13:31"))
        assertEquals(1f, progress(checkedIn, "18:30"))
        assertEquals(1f, progress(checkedOut, "18:20"))
        val lateArrival = checkedIn.copy(checkins = mapOf(day to arrival.copy(time = at(day, "18:03"))))
        assertEquals(1f, progress(lateArrival, "18:10"))
    }

    @Test
    fun `widget uses shared care and respects dismissal before start`() {
        val earlier = "2026-12-09"
        val yesterday = "2026-12-10"
        val data = settings.copy(checkins = mapOf(earlier to CheckIn(at(earlier, "09:00"), "$earlier.jpg")))
        val now = at(day, "08:00")
        val care = HomeWidgetContent.make(data, now, zone, Sky.Dawn, emptySet())
        assertEquals("Chào ngày mới", care.headline)
        assertEquals("Hôm qua ổn không?", care.detail)
        assertEquals(HomeWidgetContent.Destination.Today, care.destination)
        assertEquals(HomeWidgetContent.Destination.CheckIn,
            HomeWidgetContent.make(data, now, zone, Sky.Dawn, setOf(yesterday)).destination)
    }

    @Test
    fun `widget timeline includes off-hour schedule times and follows the local date`() {
        val data = settings.copy(workStartMinute = 30, workEndMinute = 15)
        assertEquals(at(day, "09:30"), HomeWidgetContent.nextUpdate(data, at(day, "09:29"), zone))
        assertEquals(at(day, "18:15"), HomeWidgetContent.nextUpdate(data, at(day, "18:14"), zone))
        assertEquals(at("2026-12-12", "00:00"), HomeWidgetContent.nextUpdate(data, at(day, "23:58"), zone))
    }

    @Test
    fun `last backup label uses calendar dates after one minute`() {
        val last = at(day, "23:59")
        assertEquals("Chưa sao lưu lần nào", lastBackupLabel(null, last, zone))
        assertEquals("Vừa xong", lastBackupLabel(last, last.plusSeconds(30), zone))
        assertEquals("Hôm qua", lastBackupLabel(last, last.plusSeconds(60), zone))
        assertEquals("2 ngày trước", lastBackupLabel(last, at("2026-12-13", "00:00"), zone))
        assertEquals("11/12/2026", lastBackupLabel(last, at("2027-12-11", "00:00"), zone))
    }

    private fun at(date: String, time: String): Instant = LocalDateTime.parse("${date}T$time").atZone(zone).toInstant()
}
