package io.github.duong6003.imhere

import io.github.duong6003.imhere.core.AttendanceData
import io.github.duong6003.imhere.core.CheckIn
import io.github.duong6003.imhere.core.CheckOut
import io.github.duong6003.imhere.core.PhotoKind
import io.github.duong6003.imhere.core.CameraCaptureMode
import io.github.duong6003.imhere.core.CameraFacing
import io.github.duong6003.imhere.core.PiPCorner
import io.github.duong6003.imhere.core.TodayState
import java.io.File
import java.io.IOException
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir

class AttendanceStoreTest {
    @TempDir
    lateinit var directory: File

    private val zone = ZoneId.of("Asia/Ho_Chi_Minh")
    private val arrival = Instant.parse("2026-12-10T01:44:00Z")
    private val departure = Instant.parse("2026-12-10T11:05:00Z")

    @Test
    fun `overlapping writes from two store handles keep both records`() {
        val first = AttendanceStore(directory)
        val second = AttendanceStore(directory)
        val firstWriting = CountDownLatch(1)
        val secondStarted = CountDownLatch(1)
        val secondFinished = CountDownLatch(1)
        val threads = Executors.newFixedThreadPool(2)
        try {
            val a = threads.submit {
                first.record(PhotoKind.checkIn, arrival, zone) { output, _ ->
                    firstWriting.countDown()
                    assertTrue(secondStarted.await(5, TimeUnit.SECONDS))
                    secondFinished.await(500, TimeUnit.MILLISECONDS)
                    output.write(1)
                }
            }
            assertTrue(firstWriting.await(5, TimeUnit.SECONDS))
            val b = threads.submit {
                secondStarted.countDown()
                second.record(PhotoKind.checkIn, arrival.plusSeconds(86_400), zone) { output, _ -> output.write(2) }
                secondFinished.countDown()
            }
            a.get(5, TimeUnit.SECONDS)
            b.get(5, TimeUnit.SECONDS)
            assertEquals(setOf("2026-12-10", "2026-12-11"), first.read().checkins.keys)
        } finally {
            threads.shutdownNow()
        }
    }

    @Test
    fun `check in and check out persist iOS timestamps and file names`() {
        val store = AttendanceStore(directory)
        store.record(PhotoKind.checkIn, arrival, zone) { output, compact ->
            assertFalse(compact)
            output.write(1)
        }
        val saved = store.record(PhotoKind.checkOut, departure, zone) { output, _ -> output.write(2) }

        assertEquals(saved, AttendanceStore(directory).read())
        val entry = saved.checkins.getValue("2026-12-10")
        val checkout = requireNotNull(entry.checkOut)
        assertEquals("2026-12-10.jpg", entry.photoFile)
        assertEquals("2026-12-10-out.jpg", checkout.photoFile)
        assertEquals(1, store.photo(entry.photoFile)?.readBytes()?.single()?.toInt())
        assertEquals(2, store.photo(requireNotNull(checkout.photoFile))?.readBytes()?.single()?.toInt())
        val json = File(directory, "attendance.json").readText()
        val timestamps = Regex("\"time\":([^,}]+)").findAll(json).map { it.groupValues[1].toDouble() }.toList()
        val expected = listOf(arrival, departure).map { (it.epochSecond - 978_307_200L).toDouble() }
        assertEquals(expected, timestamps)
        assertEquals(TodayState.Kind.checkedOut, TodayState.make(saved, departure, zone).kind)
    }

    @Test
    fun `rejects checkout without checkin and a duplicate checkin`() {
        val store = AttendanceStore(directory)
        assertThrows(IllegalStateException::class.java) {
            store.record(PhotoKind.checkOut, departure, zone) { _, _ -> error("Unexpected photo write") }
        }
        store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        assertThrows(IllegalStateException::class.java) {
            store.record(PhotoKind.checkIn, departure, zone) { _, _ -> error("Unexpected photo write") }
        }
        assertEquals(arrival, store.read().checkins.getValue("2026-12-10").time)
    }

    @Test
    fun `checkout at the recorded arrival is placed one second after it`() {
        val store = AttendanceStore(directory)
        store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        val saved = store.record(PhotoKind.checkOut, arrival, zone) { output, _ -> output.write(2) }
        assertEquals(arrival.plusSeconds(1), saved.checkins.getValue("2026-12-10").checkOut?.time)
    }

    @Test
    fun `failed photo write leaves prior attendance intact and allows a retry`() {
        val store = AttendanceStore(directory)
        val saved = store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        assertThrows(IOException::class.java) {
            store.record(PhotoKind.checkOut, departure, zone) { output, _ ->
                output.write(2)
                throw IOException("disk full")
            }
        }
        assertEquals(saved, store.read())
        assertEquals(listOf("2026-12-10.jpg"), File(directory, "checkins").list()?.toList())
        store.record(PhotoKind.checkOut, departure, zone) { output, _ -> output.write(2) }
        assertEquals(departure, store.read().checkins.getValue("2026-12-10").checkOut?.time)
    }

    @Test
    fun `failed JSON commit removes the photo it staged`() {
        val store = AttendanceStore(directory)
        assertThrows(IOException::class.java) {
            store.record(PhotoKind.checkIn, arrival, zone) { output, _ ->
                output.write(1)
                File(directory, "attendance.json").mkdir()
            }
        }
        assertEquals(emptyList<String>(), File(directory, "checkins").list()?.toList())
    }

    @Test
    fun `persists the available day off and overtime actions`() {
        val friday = arrival.plusSeconds(86_400L)
        val saturday = arrival.plusSeconds(2 * 86_400L)
        val store = AttendanceStore(directory)
        store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        assertEquals(setOf("2026-12-12"), store.apply(TodayState.Action.markOvertime, saturday, zone).overtimeDays)
        assertTrue(store.apply(TodayState.Action.cancelOvertime, saturday, zone).overtimeDays.isEmpty())
        assertEquals(setOf("2026-12-11"), store.apply(TodayState.Action.markOff, friday, zone).offDays)
        assertTrue(store.apply(TodayState.Action.cancelOff, friday, zone).offDays.isEmpty())
    }

    @Test
    fun `retaking replaces the draft atomically and a restored session sees the commit`() {
        val day = "2026-12-10"
        val store = AttendanceStore(directory)
        store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        val saved = store.record(PhotoKind.checkOut, departure, zone) { output, _ -> output.write(2) }
        for ((kind, byte) in listOf(PhotoKind.checkIn to 3, PhotoKind.checkOut to 4)) {
            val target = CaptureTarget(kind, day, departure, zone, retake = true)
            val restored = requireNotNull(CaptureTarget.restore(target.save()))
            assertEquals(target, restored)

            val draft = File(directory, "${target.id}.jpg").apply { writeBytes(byteArrayOf(byte.toByte())) }
            val receipt = File(directory, "${target.id}.committing").apply { createNewFile() }
            assertFalse(restored.isCommitted(saved, draft, receipt))
            assertEquals(saved, store.saveCapture(target, draft, receipt) { departure })
            assertTrue(restored.isCommitted(store.read(), draft, receipt))
            assertFalse(draft.exists())
        }
        assertEquals(saved, store.read())
        assertEquals(3, store.photo("$day.jpg")?.readBytes()?.single()?.toInt())
        assertEquals(4, store.photo("$day-out.jpg")?.readBytes()?.single()?.toInt())
    }

    @Test
    fun `capture crossing midnight leaves the draft and cancels an uncommitted photo`() {
        val before = Instant.parse("2026-12-10T16:59:59Z")
        val after = before.plusSeconds(1)
        val store = AttendanceStore(directory)
        val target = CaptureTarget(PhotoKind.checkIn, "2026-12-10", before, zone, retake = false)
        val draft = File(directory, "review.jpg").apply { writeText("draft") }
        val receipt = File(directory, "review.committing")
        val times = listOf(before, after).iterator()

        assertThrows(CaptureDayChanged::class.java) { store.saveCapture(target, draft, receipt, times::next) }
        assertEquals(AttendanceData(), store.read())
        assertEquals("draft", draft.readText())
        assertNull(store.photo("2026-12-10.jpg"))

        val saved = store.saveCapture(target, draft, receipt) { before }
        assertEquals(before, saved.checkins.getValue("2026-12-10").time)
        assertTrue(target.isCommitted(store.read(), draft, receipt))
    }

    @Test
    fun `opening rolls back uncommitted photos and stages but keeps referenced media`() {
        val store = AttendanceStore(directory)
        val saved = store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        val media = File(directory, "checkins")
        val video = File(media, "2026-12-10.mp4").apply { writeText("video") }
        val linked = store.updateSettings { data ->
            data.copy(checkins = saved.checkins.mapValues { (_, entry) -> entry.copy(videoFile = video.name) })
        }
        val leftovers = listOf(
            File(directory, ".pending-json.tmp"),
            File(media, ".pending-photo.tmp"),
            File(media, "2026-12-11.jpg"),
            File(media, "2026-12-10-out.jpg"),
            File(media, "2026-12-10-out-00000000-0000-0000-0000-000000000000.mp4"),
        ).onEach { it.writeText("orphan") }

        assertEquals(linked, AttendanceStore(directory).open().data)
        assertTrue(leftovers.none(File::exists))
        assertTrue(video.isFile)
        assertEquals(1, store.photo("2026-12-10.jpg")?.readBytes()?.single()?.toInt())
    }

    @Test
    fun `a corrupt JSON and its pictures are preserved before opening a fresh store`() {
        val store = AttendanceStore(directory)
        store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        val corrupt = "{broken json"
        File(directory, "attendance.json").writeText(corrupt)

        val opened = AttendanceStore(directory).open()
        val recovery = File(directory, requireNotNull(opened.recoveryFolder))
        assertEquals(AttendanceData(), opened.data)
        assertEquals(corrupt, File(recovery, "attendance.corrupt.json").readText())
        assertEquals(1, File(recovery, "checkins/2026-12-10.jpg").readBytes().single().toInt())
        assertNull(store.photo("2026-12-10.jpg"))

        store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(2) }
        assertEquals(2, store.photo("2026-12-10.jpg")?.readBytes()?.single()?.toInt())
        assertEquals(1, File(recovery, "checkins/2026-12-10.jpg").readBytes().single().toInt())
        assertNull(store.open().recoveryFolder)
    }

    @Test
    fun `a legacy checkout without a photo can be completed on Today`() {
        val day = "2026-12-10"
        val store = AttendanceStore(directory)
        val saved = store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        val entry = saved.checkins.getValue(day).copy(checkOut = CheckOut(departure))
        val legacy = store.updateSettings { it.copy(checkins = mapOf(day to entry)) }
        assertTrue(TodayState.make(legacy, departure, zone, requiresCheckOutPhoto = true).canHoldToCheckOut)
        val completed = store.record(PhotoKind.checkOut, departure, zone) { output, _ -> output.write(2) }
        assertEquals(CheckOut(departure, "$day-out.jpg"), completed.checkins.getValue(day).checkOut)
    }

    @Test
    fun `video checkin and checkout save both files and retention removes both pairs`() {
        val day = "2026-12-10"
        val store = AttendanceStore(directory)
        val clip = File(directory, "export.mp4").apply { writeText("clip") }
        for ((kind, time) in listOf(PhotoKind.checkIn to arrival, PhotoKind.checkOut to departure)) {
            val target = CaptureTarget(kind, day, time, zone, retake = false)
            val draft = File(directory, "draft.jpg").apply { writeText("poster") }
            store.saveCapture(target, draft, File(directory, "receipt"), clip) { time }
        }
        val entry = store.open().data.checkins.getValue(day)
        assertEquals("$day.mp4", entry.videoFile)
        assertEquals("$day-out.mp4", entry.checkOut?.videoFile)
        for (stem in listOf(day, "$day-out")) {
            assertEquals("clip", store.photo("$stem.mp4")?.readText())
            assertEquals("poster", store.photo("$stem.jpg")?.readText())
        }
        store.updateSettings { it.copy(photoRetentionDays = 1) }
        val later = arrival.plusSeconds(2 * 86_400)
        assertEquals(1, store.expiredPhotoDays(1, later, zone))
        assertTrue(store.pruneExpiredPhotos(later, zone))
        val retained = store.read().checkins.getValue(day)
        assertEquals(entry.copy(videoFile = null, checkOut = entry.checkOut?.copy(videoFile = null)), retained)
        assertEquals(emptyList<String>(), File(directory, "checkins").list()?.toList())
    }

    @Test
    fun `retention keeps video and cover shared with a day still within retention`() {
        val store = AttendanceStore(directory)
        val clip = File(directory, "export.mp4").apply { writeText("clip") }
        val saved = store.record(PhotoKind.checkIn, arrival, zone, video = clip) { output, _ -> output.write(1) }
        store.record(PhotoKind.checkOut, departure, zone, video = clip) { output, _ -> output.write(2) }
        val old = saved.checkins.getValue("2026-12-10")
        val recent = CheckIn(arrival.plusSeconds(86_400), old.photoFile, old.videoFile)
        store.updateSettings {
            it.copy(checkins = it.checkins + ("2026-12-11" to recent), photoRetentionDays = 1)
        }

        val later = arrival.plusSeconds(2 * 86_400)
        assertEquals(1, store.expiredPhotoDays(1, later, zone))
        assertTrue(store.pruneExpiredPhotos(later, zone))
        assertEquals(recent, store.open().data.checkins.getValue("2026-12-11"))
        assertEquals("clip", store.photo(requireNotNull(recent.videoFile))?.readText())
        assertTrue(store.photo(recent.photoFile)?.isFile == true)
        assertNull(store.photo("2026-12-10-out.mp4"))
        assertFalse(store.pruneExpiredPhotos(later, zone))
    }

    @Test
    fun `crossing midnight during a video retake keeps the original pair and permits retry`() {
        val day = "2026-12-10"
        val store = AttendanceStore(directory)
        val original = File(directory, "original.mp4").apply { writeText("original") }
        val saved = store.record(PhotoKind.checkIn, arrival, zone, video = original) { output, _ -> output.write(1) }
        val before = Instant.parse("2026-12-10T16:59:59Z")
        val times = listOf(before, before.plusSeconds(1)).iterator()
        val target = CaptureTarget(PhotoKind.checkIn, day, before, zone, retake = true)
        val draft = File(directory, "draft.jpg").apply { writeText("new poster") }
        val receipt = File(directory, "receipt")
        val clip = File(directory, "export.mp4").apply { writeText("new video") }
        assertThrows(CaptureDayChanged::class.java) { store.saveCapture(target, draft, receipt, clip, now = times::next) }
        assertEquals(saved, store.open().data)
        assertEquals("original", store.photo("$day.mp4")?.readText())
        assertEquals(1, store.photo("$day.jpg")?.readBytes()?.single()?.toInt())
        assertTrue(draft.isFile)

        val retaken = store.saveCapture(target, draft, receipt, clip) { before }
        val entry = retaken.checkins.getValue(day)
        assertEquals(arrival, entry.time)
        assertTrue(target.isCommitted(retaken, draft, receipt))
        assertEquals("new video", store.photo(requireNotNull(entry.videoFile))?.readText())
        assertNull(store.photo("$day.mp4"))

        val photoTarget = target.copy(id = java.util.UUID.randomUUID().toString())
        draft.writeText("new photo")
        val photo = store.saveCapture(photoTarget, draft, receipt) { before }
        assertNull(photo.checkins.getValue(day).videoFile)
        assertNull(store.photo(requireNotNull(entry.videoFile)))
        assertEquals(arrival, photo.checkins.getValue(day).time)
    }

    @Test
    fun `settings persist and retention deletes only expired files`() {
        val store = AttendanceStore(directory)
        store.record(PhotoKind.checkIn, arrival, zone) { output, _ -> output.write(1) }
        store.record(PhotoKind.checkOut, departure, zone) { output, _ -> output.write(2) }
        store.record(PhotoKind.checkIn, arrival.plusSeconds(86_400), zone) { output, _ -> output.write(3) }
        val saved = store.updateSettings {
            it.copy(
                workDays = setOf(2, 4), workStartHour = 8, workStartMinute = 30,
                workEndHour = 17, workEndMinute = 45, remindersOn = false, checkoutRemindersOn = true,
                reminderRepeats = 3, reminderRepeatMinutes = 15, photoRetentionDays = 30, compactPhotos = true,
            )
        }
        val boundary = arrival.plusSeconds(30 * 86_400L)
        val later = boundary.plusSeconds(86_400)

        assertEquals(0, store.expiredPhotoDays(30, boundary, zone))
        assertFalse(store.pruneExpiredPhotos(boundary, zone))
        assertEquals(1, store.expiredPhotoDays(30, later, zone))
        assertTrue(store.pruneExpiredPhotos(later, zone))
        assertFalse(store.pruneExpiredPhotos(later, zone))
        assertNull(store.photo("2026-12-10.jpg"))
        assertNull(store.photo("2026-12-10-out.jpg"))
        assertTrue(store.photo("2026-12-11.jpg")?.exists() == true)
        assertEquals(saved, AttendanceStore(directory).read())
    }
    @Test
    fun `dual retake preserves the old pair on failure and removes it on success`() {
        val day = "2026-12-10"
        val store = AttendanceStore(directory)
        val pip = File(directory, "secondary.jpg").apply { writeText("secondary") }
        store.record(PhotoKind.checkIn, arrival, zone, secondary = pip,
            layout = CaptureLayout(CameraFacing.back, PiPCorner.bottomTrailing)) { output, _ -> output.write(1) }
        val saved = store.read().checkins.getValue(day)
        assertEquals("$day-pip.jpg", saved.secondaryPhotoFile)
        assertFalse(saved.isBackCameraOnly)

        val target = CaptureTarget(PhotoKind.checkIn, day, arrival, zone, retake = true)
        val draft = File(directory, "retake.jpg").apply { writeText("rear") }
        val receipt = File(directory, "receipt")
        var clockReads = 0
        assertThrows(CaptureDayChanged::class.java) {
            store.saveCapture(target, draft, receipt, null, layout = CaptureLayout(CameraFacing.back)) {
                if (clockReads++ == 0) arrival else arrival.plusSeconds(86_400)
            }
        }
        assertEquals(saved, store.read().checkins.getValue(day))
        assertEquals("secondary", store.photo("$day-pip.jpg")?.readText())
        val updated = store.saveCapture(target, draft, receipt, null, layout = CaptureLayout(CameraFacing.back)) {
            arrival
        }.checkins.getValue(day)
        assertEquals(CameraCaptureMode.back, updated.cameraMode)
        assertTrue(updated.isBackCameraOnly)
        assertNull(updated.secondaryPhotoFile)
        assertNull(store.photo("$day-pip.jpg"))
        assertEquals("rear", store.photo(updated.photoFile)?.readText())
    }

    @Test
    fun `composite clip keeps the dual layout with just one poster and video`() {
        val day = "2026-12-10"
        val store = AttendanceStore(directory)
        val video = File(directory, "composite.mp4").apply { writeText("composited frames") }
        val data = store.record(PhotoKind.checkIn, arrival, zone, video = video,
            layout = CaptureLayout(CameraFacing.back, PiPCorner.bottomTrailing, compositeVideo = true),
        ) { output, _ -> output.write(1) }
        val saved = store.read().checkins.getValue(day)
        assertEquals(data.checkins.getValue(day), saved)
        assertEquals(CameraCaptureMode.dual, saved.cameraMode)
        assertEquals(CameraFacing.back, saved.primaryCamera)
        assertEquals(PiPCorner.bottomTrailing, saved.pipCorner)
        assertNull(saved.secondaryPhotoFile)
        assertFalse(saved.isBackCameraOnly)
        assertEquals("composited frames", store.photo("$day.mp4")?.readText())
    }

    @Test
    fun `expiry deletes both dual photos and keeps the attendance metadata`() {
        val day = "2026-12-10"
        val store = AttendanceStore(directory)
        val pip = File(directory, "secondary.jpg").apply { writeText("secondary") }
        store.record(PhotoKind.checkIn, arrival, zone, secondary = pip,
            layout = CaptureLayout(CameraFacing.front, PiPCorner.topLeading)) { output, _ -> output.write(1) }
        val saved = store.updateSettings { it.copy(photoRetentionDays = 7) }
        assertTrue(store.pruneExpiredPhotos(arrival.plusSeconds(8 * 86_400), zone))
        assertEquals(saved, store.read())
        assertNull(store.photo("$day.jpg"))
        assertNull(store.photo("$day-pip.jpg"))
    }
}
