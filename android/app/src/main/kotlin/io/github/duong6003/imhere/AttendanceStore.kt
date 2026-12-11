package io.github.duong6003.imhere

import io.github.duong6003.imhere.core.AttendanceBackup
import io.github.duong6003.imhere.core.AttendanceData
import io.github.duong6003.imhere.core.AttendanceJson
import io.github.duong6003.imhere.core.BackupException
import io.github.duong6003.imhere.core.BackupPreferences
import io.github.duong6003.imhere.core.BackupSummary
import io.github.duong6003.imhere.core.CameraCaptureMode
import io.github.duong6003.imhere.core.CheckIn
import io.github.duong6003.imhere.core.CheckOut
import io.github.duong6003.imhere.core.DayKey
import io.github.duong6003.imhere.core.PhotoKind
import io.github.duong6003.imhere.core.TodayState
import io.github.duong6003.imhere.core.date
import io.github.duong6003.imhere.core.dayKey
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.nio.charset.CharacterCodingException
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.nio.file.Path
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.time.Instant
import java.time.ZoneId
import java.util.UUID

internal class AttendanceStore(
    private val directory: File,
    private val restoreVisual: (BackupPreferences) -> Unit = {},
) {
    private companion object {
        // The application owns one store. Reopened handles also share the transaction lock.
        val lock = Any()
        val revisions = mutableMapOf<Path, Long>()
        val managedMedia = Regex("""\d{4}-\d{2}-\d{2}(-out)?(-[a-f0-9-]{36})?(-pip)?\.(jpg|mp4)""")
    }
    private val json = File(directory, "attendance.json")
    private val photos = File(directory, "checkins")
    private val restoreJournal = File(directory, ".attendance-restore")
    private val storePath = directory.toPath().toAbsolutePath().normalize()
    private var revision: Long
        get() = revisions[storePath] ?: 0
        set(value) { revisions[storePath] = value }

    data class Opened(val data: AttendanceData, val recoveryFolder: String? = null)

    fun open(): Opened = synchronized(lock) {
        val data = try {
            read()
        } catch (error: Exception) {
            if (error !is IllegalArgumentException && error !is CharacterCodingException) throw error
            // Preserve the original media too, since the unreadable JSON cannot identify its owners.
            val recovery = File(directory, "attendance-recovery-${UUID.randomUUID()}")
            Files.createDirectory(recovery.toPath())
            File(recovery, "attendance.corrupt.json").writeAtomically { output ->
                json.inputStream().use { it.copyTo(output) }
            }
            if (photos.isDirectory) Files.move(photos.toPath(), File(recovery, photos.name).toPath(), ATOMIC_MOVE)
            Files.delete(json.toPath())
            revision++
            cleanPending(directory)
            return Opened(AttendanceData(), recovery.name)
        }
        val referenced = data.checkins.values.flatMapTo(mutableSetOf()) { it.mediaNames() }
        cleanPending(directory)
        cleanPending(photos)
        photos.listFiles()?.forEach { file ->
            if (managedMedia.matches(file.name) && file.name !in referenced && file.isFile && file.delete()) revision++
        }
        val stale = Instant.now().minusSeconds(86_400).toEpochMilli()
        directory.listFiles()?.filter { file ->
            file.name.startsWith(".restore-cleanup-") ||
                (file.name.startsWith(".pending-restore-") && file.lastModified() < stale)
        }?.forEach(File::deleteRecursively)
        Opened(data)
    }

    private fun cleanPending(folder: File) {
        folder.listFiles()?.forEach { file ->
            if (file.name.startsWith(".pending-") && file.name.endsWith(".tmp") && file.isFile) file.delete()
        }
    }

    fun read(): AttendanceData = synchronized(lock) {
        recoverRestore()
        val bytes = try {
            Files.readAllBytes(json.toPath())
        } catch (_: NoSuchFileException) {
            return AttendanceData()
        }
        AttendanceJson.decode(bytes.decodeToString(throwOnInvalidSequence = true))
    }

    // Construct paths without a disk read. Callers resolve/decode them on the I/O dispatcher.
    fun photoPath(name: String): File? = File(photos, name).takeIf {
        name.isNotEmpty() && name != "." && name != ".." && File(name).name == name
    }

    internal fun photo(name: String): File? = synchronized(lock) { photoPath(name)?.takeIf { it.isFile } }

    fun record(
        kind: PhotoKind,
        time: Instant,
        zone: ZoneId,
        beforeCommit: () -> Unit = {},
        video: File? = null,
        secondary: File? = null,
        layout: CaptureLayout = CaptureLayout(),
        writeJpeg: (FileOutputStream, compact: Boolean) -> Unit,
    ): AttendanceData = synchronized(lock) {
        val data = read()
        val state = TodayState.make(data, time, zone, requiresCheckOutPhoto = true)
        val key = zone.dayKey(time)
        val stem = if (kind == PhotoKind.checkIn) key else "$key-out"
        val name = "$stem.jpg"
        val videoName = video?.let { "$stem.mp4" }
        val secondaryName = secondary?.let { "$stem-pip.jpg" }
        check(layout.hasSeparatePhoto == (secondary != null))
        check(!layout.compositeVideo || video != null && layout.corner != null)
        val entry = when (kind) {
            PhotoKind.checkIn -> {
                check(state.canHoldToCheckIn)
                CheckIn(time, name, videoName, secondaryPhotoFile = secondaryName,
                    cameraMode = layout.mode, primaryCamera = layout.primary.takeIf { layout.mode != null }, pipCorner = layout.corner)
            }
            PhotoKind.checkOut -> {
                check(state.canHoldToCheckOut)
                val checkIn = data.checkins.getValue(key)
                val arrival = checkNotNull(checkIn.arrivalTime)
                val checkOutTime = if (time > arrival) time else arrival.plusSeconds(1)
                if (zone.dayKey(checkOutTime) != key) throw CaptureDayChanged()
                checkIn.copy(checkOut = CheckOut(checkOutTime, name, videoName, secondaryName,
                    layout.mode, layout.primary.takeIf { layout.mode != null }, layout.corner))
            }
        }

        val updated = data.copy(checkins = data.checkins + (key to entry))
        commitMedia(name, videoName, video, secondaryName, secondary, updated, beforeCommit) { writeJpeg(it, data.compactPhotos) }
        return updated
    }

    fun saveCapture(target: CaptureTarget, draft: File, receipt: File, now: () -> Instant = Instant::now): AttendanceData =
        saveCapture(target, draft, receipt, null, now = now)

    fun saveCapture(
        target: CaptureTarget, draft: File, receipt: File, video: File?,
        secondary: File? = null, layout: CaptureLayout = CaptureLayout(), now: () -> Instant = Instant::now,
    ): AttendanceData =
        synchronized(lock) {
            target.checkDay(now())
            check(layout.hasSeparatePhoto == (secondary != null))
            check(!layout.compositeVideo || video != null && layout.corner != null)
            if (target.retake) {
                val data = read()
                val photo = retakePath(data, target.day, target.kind)
                val entry = data.checkins.getValue(target.day)
                val oldVideo = if (target.kind == PhotoKind.checkIn) entry.videoFile else entry.checkOut?.videoFile
                val oldSecondary = entry.secondaryFile(target.kind)
                val sharedPhoto = data.checkins.values.sumOf { day -> day.mediaNames().count { it == photo.name } } > 1
                if (video != null || oldVideo != null || oldSecondary != null || sharedPhoto ||
                    layout.mode != null || entry.mode(target.kind) != CameraCaptureMode.front) {
                    return@synchronized replaceCapture(target, draft, video, secondary, layout, now, data, entry,
                        listOfNotNull(photo.name, oldVideo, oldSecondary))
                }
                Files.createDirectories(photos.toPath())
                // If a restored session has a receipt but no draft, the atomic retake finished.
                receipt.writeAtomically {}
                target.checkDay(now())
                Files.move(draft.toPath(), photo.toPath(), ATOMIC_MOVE)
                revision++
                data
            } else {
                record(target.kind, target.time, target.zone, beforeCommit = { target.checkDay(now()) },
                    video = video, secondary = secondary, layout = layout) { output, _ ->
                    draft.inputStream().use { it.copyTo(output) }
                }.also { draft.delete() }
            }
        }

    private fun replaceCapture(
        target: CaptureTarget, draft: File, video: File?, secondary: File?, layout: CaptureLayout,
        now: () -> Instant, data: AttendanceData, entry: CheckIn, oldNames: List<String>,
    ): AttendanceData {
        // New names keep the old pair usable if the process stops before the JSON commit.
        val name = "${target.retakeStem}.jpg"
        val videoName = video?.let { "${target.retakeStem}.mp4" }
        val secondaryName = secondary?.let { "${target.retakeStem}-pip.jpg" }
        val facing = layout.primary.takeIf { layout.mode != null }
        val replacement = when (target.kind) {
            PhotoKind.checkIn -> entry.copy(photoFile = name, videoFile = videoName, secondaryPhotoFile = secondaryName,
                cameraMode = layout.mode, primaryCamera = facing, pipCorner = layout.corner)
            PhotoKind.checkOut -> entry.copy(checkOut = checkNotNull(entry.checkOut).copy(
                photoFile = name, videoFile = videoName, secondaryPhotoFile = secondaryName,
                cameraMode = layout.mode, primaryCamera = facing, pipCorner = layout.corner,
            ))
        }
        val updated = data.copy(checkins = data.checkins + (target.day to replacement))
        commitMedia(name, videoName, video, secondaryName, secondary, updated, { target.checkDay(now()) }) { output ->
            draft.inputStream().use { it.copyTo(output) }
        }
        draft.delete()
        val retained = updated.checkins.values.flatMapTo(mutableSetOf()) { it.mediaNames() }
        oldNames.filterNot { it in retained }.mapNotNull(::photoPath).forEach(File::delete)
        return updated
    }

    private fun commitMedia(
        name: String, videoName: String?, video: File?, secondaryName: String?, secondary: File?, updated: AttendanceData,
        beforeCommit: () -> Unit, writeJpeg: (FileOutputStream) -> Unit,
    ) {
        Files.createDirectories(photos.toPath())
        val poster = File(photos, name)
        val clip = videoName?.let { File(photos, it) }
        val pip = secondaryName?.let { File(photos, it) }
        poster.writeAtomically(writeJpeg)
        try {
            if (pip != null && secondary != null) pip.writeAtomically { output -> secondary.inputStream().use { it.copyTo(output) } }
            if (clip != null && video != null) clip.writeAtomically { output -> video.inputStream().use { it.copyTo(output) } }
            beforeCommit()
            write(updated)
        } catch (error: Exception) {
            poster.delete()
            clip?.delete()
            pip?.delete()
            throw error
        }
    }

    private fun retakePath(data: AttendanceData, day: DayKey, kind: PhotoKind): File {
        val entry = data.checkins.getValue(day)
        val name = when (kind) {
            PhotoKind.checkIn -> entry.photoFile
            PhotoKind.checkOut -> checkNotNull(entry.checkOut?.photoFile)
        }
        return checkNotNull(photoPath(name))
    }

    fun updateSettings(update: (AttendanceData) -> AttendanceData): AttendanceData = synchronized(lock) {
        update(read()).also(::write)
    }

    fun expiredPhotoDays(retentionDays: Int, now: Instant, zone: ZoneId): Int = synchronized(lock) {
        expiredMedia(read(), retentionDays, now, zone).values.count { it.isNotEmpty() }
    }

    fun pruneExpiredPhotos(now: Instant, zone: ZoneId): Boolean = synchronized(lock) {
        val data = read()
        val retention = data.photoRetentionDays ?: return false
        val mediaByDay = expiredMedia(data, retention, now, zone)
        val expired = mediaByDay.values.flatten().distinct()
        val failures = expired.count { !it.delete() && it.exists() }
        if (expired.isNotEmpty()) revision++
        val updated = data.copy(checkins = data.checkins.mapValues { (key, entry) ->
            if (key !in mediaByDay) entry else {
                val checkOut = entry.checkOut
                entry.copy(
                    videoFile = entry.videoFile?.takeIf { photo(it) != null },
                    checkOut = checkOut?.copy(videoFile = checkOut.videoFile?.takeIf { photo(it) != null }),
                )
            }
        })
        if (updated != data) write(updated)
        if (failures > 0) throw IOException("Could not delete $failures expired media files")
        return expired.isNotEmpty() || updated != data
    }

    private fun expiredMedia(data: AttendanceData, retention: Int, now: Instant, zone: ZoneId): Map<DayKey, List<File>> {
        if (retention <= 0) return emptyMap()
        val cutoff = now.atZone(zone).toLocalDate().minusDays(retention.toLong())
        val (expired, kept) = data.checkins.entries.partition { (key, _) ->
            zone.date(key)?.atZone(zone)?.toLocalDate()?.isBefore(cutoff) == true
        }
        val referenced = kept.flatMapTo(mutableSetOf()) { it.value.mediaNames() }
        return expired.associate { (key, entry) ->
            key to entry.mediaNames().filterNot { it in referenced }.mapNotNull(::photo)
        }
    }

    fun apply(action: TodayState.Action, now: Instant, zone: ZoneId): AttendanceData = synchronized(lock) {
        val data = read()
        if (TodayState.make(data, now, zone).action != action) return data
        val key = zone.dayKey(now)
        val updated = when (action) {
            TodayState.Action.markOff -> data.copy(offDays = data.offDays + key, overtimeDays = data.overtimeDays - key)
            TodayState.Action.cancelOff -> data.copy(offDays = data.offDays - key)
            TodayState.Action.markOvertime -> data.copy(overtimeDays = data.overtimeDays + key, offDays = data.offDays - key)
            TodayState.Action.cancelOvertime -> data.copy(overtimeDays = data.overtimeDays - key)
        }
        write(updated)
        return updated
    }

    fun createBackup(file: File, preferences: BackupPreferences) {
        val (data, before) = synchronized(lock) { read() to revision }
        try {
            file.outputStream().buffered().use { AttendanceBackup.write(it, data, preferences, photos) }
        } finally {
            synchronized(lock) { checkRevision(before) }
        }
    }

    fun restoreBackup(
        summary: BackupSummary,
        oldPreferences: BackupPreferences,
        openInput: () -> InputStream,
    ): AttendanceBackup.Restored {
        val before = synchronized(lock) {
            recoverRestore()
            revision
        }
        val staging = Files.createTempDirectory(directory.toPath(), ".pending-restore-").toFile()
        try {
            val restored = openInput().buffered().use {
                AttendanceBackup.stage(it, summary, File(staging, json.name), File(staging, photos.name))
            }
            File(staging, "previous-visual").writeAtomically {
                it.write("${oldPreferences.skyMode}\n${oldPreferences.companion}".encodeToByteArray())
            }
            synchronized(lock) {
                checkRevision(before)
                Files.move(staging.toPath(), restoreJournal.toPath(), ATOMIC_MOVE)
                try {
                    if (photos.exists()) Files.move(photos.toPath(), previousMedia().toPath(), ATOMIC_MOVE)
                    Files.move(File(restoreJournal, photos.name).toPath(), photos.toPath(), ATOMIC_MOVE)
                    restoreVisual(restored.preferences)
                    // Replacing attendance.json is the commit point. Before it, recovery rolls back.
                    Files.move(File(restoreJournal, json.name).toPath(), json.toPath(), ATOMIC_MOVE)
                } catch (error: Exception) {
                    recoverRestore()
                    throw BackupException(BackupException.Reason.CannotRestore, error)
                }
                revision++
                // The committed journal is also safe to clear on the next open.
                tryClearCommittedJournal()
            }
            return restored
        } finally {
            staging.deleteRecursively()
        }
    }

    private fun checkRevision(before: Long) {
        if (before != revision) throw BackupException(BackupException.Reason.DataChanged)
    }

    private fun previousMedia() = File(restoreJournal, "previous-media")

    private fun recoverRestore() {
        if (!restoreJournal.exists()) return
        try {
            if (!File(restoreJournal, json.name).exists()) {
                tryClearCommittedJournal()
                return
            }
            val stagedMedia = File(restoreJournal, photos.name)
            val previous = previousMedia()
            if (!stagedMedia.exists()) Files.move(photos.toPath(), stagedMedia.toPath(), ATOMIC_MOVE)
            if (previous.exists()) Files.move(previous.toPath(), photos.toPath(), ATOMIC_MOVE)
            val (sky, companion) = File(restoreJournal, "previous-visual").readLines()
            restoreVisual(BackupPreferences(sky, companion))
            clearJournal()
        } catch (error: Exception) {
            throw BackupException(BackupException.Reason.RollbackFailed, error)
        }
    }

    private fun tryClearCommittedJournal() {
        try {
            clearJournal()
        } catch (_: IOException) {
            // Live data has already been replaced. Leave the old media for cleanup on a later open.
        }
    }

    private fun clearJournal() {
        // Move the journal out of the recovery path before deleting its contents.
        val garbage = File(directory, ".restore-cleanup-${UUID.randomUUID()}")
        Files.move(restoreJournal.toPath(), garbage.toPath(), ATOMIC_MOVE)
        garbage.deleteRecursively()
    }

    private fun write(data: AttendanceData) {
        json.writeAtomically { it.write(AttendanceJson.encode(data).encodeToByteArray()) }
        revision++
    }
}

internal fun File.writeAtomically(write: (FileOutputStream) -> Unit) {
    val staged = Files.createTempFile(toPath().parent, ".pending-", ".tmp").toFile()
    try {
        FileOutputStream(staged).use {
            write(it)
            it.fd.sync()
        }
        Files.move(staged.toPath(), toPath(), ATOMIC_MOVE)
    } finally {
        staged.delete()
    }
}
