package io.github.duong6003.imhere

import android.app.Application
import android.graphics.Bitmap
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.core.graphics.scale
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import io.github.duong6003.imhere.core.AttendanceData
import io.github.duong6003.imhere.core.CameraCaptureMode
import io.github.duong6003.imhere.core.CameraFacing
import io.github.duong6003.imhere.core.PiPCorner
import io.github.duong6003.imhere.core.DayKey
import io.github.duong6003.imhere.core.PhotoKind
import java.io.File
import java.io.IOException
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal data class CaptureFeedback(val day: DayKey, val kind: PhotoKind, val previousData: AttendanceData? = null) {
    val saved get() = previousData != null
}

internal data class ReviewImages(val primary: ImageBitmap, val secondary: ImageBitmap? = null)

private data class DraftReview(val images: ReviewImages, val video: SelfieVideo? = null)

internal class AttendanceViewModel(
    application: Application,
    private val savedState: SavedStateHandle,
) : AndroidViewModel(application) {
    private val app = application as ImHereApplication
    var store by mutableStateOf(app.attendanceStore)
        private set
    private val workspacePrefs = application.getSharedPreferences("friends_workspace", 0)
    var activeWorkspaceId by mutableStateOf(workspacePrefs.getString("active_group_id", null))
        private set
    private val drafts = File(application.filesDir, "capture-drafts")

    var data by mutableStateOf<AttendanceData?>(null)
        private set
    var canWrite by mutableStateOf(false)
        private set
    var recoveryMessage by mutableStateOf<String?>(null)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    var saving by mutableStateOf(false)
        private set
    var destination by mutableStateOf(savedState.get<String>("destination")?.let(AppDestination::valueOf))
        private set
    val thumbnailNamespace = Any()
    var captureFeedback by mutableStateOf<CaptureFeedback?>(null)
        private set
    var mediaRevision by mutableIntStateOf(0)
        private set
    var onCaptureSaved: ((File, Boolean, PhotoKind, String) -> Unit)? = null

    var capture by mutableStateOf(CaptureTarget.restore(savedState["capture"]))
        private set
    var earlyCheckout by mutableStateOf(CaptureTarget.restore(savedState["earlyCheckout"]))
        private set
    var review by mutableStateOf<File?>(null)
        private set
    var reviewVideo by mutableStateOf<SelfieVideo?>(null)
        private set
    var reviewImages by mutableStateOf<ReviewImages?>(null)
        private set
    var reviewLayout by mutableStateOf(CaptureLayout())
        private set
    var reviewWarning by mutableStateOf(false)
        private set
    fun reviewSecondary(target: CaptureTarget): File? =
        secondaryDraft(target).takeIf { reviewLayout.hasSeparatePhoto }

    private val cameraPreferences = application.getSharedPreferences("camera", 0)
    var preferredCameraMode: CameraCaptureMode?
        get() {
            val name = cameraPreferences.getString("mode", null)
            return CameraCaptureMode.entries.firstOrNull { it.name == name }
        }
        set(value) {
            cameraPreferences.edit().putString("mode", value?.name).apply()
        }

    val preferredPiPCorner get() = PiPCorner.entries.firstOrNull {
        it.name == cameraPreferences.getString("pipCorner", null)
    } ?: PiPCorner.topLeading

    var takingPhoto by mutableStateOf(false)
        private set
    var captureError by mutableStateOf(false)
        private set
    private var pendingShot: AtomicBoolean? = null
    val backup = BackupWorkflow(app, viewModelScope) { restored ->
        data = restored.data
        mediaRevision++
        confirmEarlyCheckout(null)
        captureFeedback = null
        app.attendanceChanged()
    }

    init {
        val initialId = activeWorkspaceId
        if (initialId != null) {
            store = AttendanceStore(File(app.filesDir, "workspaces/$initialId"))
        }
        load()
    }

    fun switchWorkspace(groupId: String?) {
        if (saving || activeWorkspaceId == groupId) return
        activeWorkspaceId = groupId
        store = if (groupId == null) {
            app.attendanceStore
        } else {
            AttendanceStore(File(app.filesDir, "workspaces/$groupId"))
        }
        captureFeedback = null
        mediaRevision++
        load()
    }

    fun requestDestination(value: AppDestination?) {
        destination = value
        savedState["destination"] = value?.name
    }

    fun load() {
        if (saving) return
        saving = true
        val target = capture
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val opened = store.open()
                    // Keep recent drafts for other restorable activities and the active draft regardless of age.
                    val stale = System.currentTimeMillis() - 86_400_000L
                    drafts.listFiles()?.filter { it.name.substringBefore('.') != target?.id && it.lastModified() < stale }
                        ?.forEach { it.delete() }
                    val photo = target?.let(::draft)?.takeIf { it.isFile }
                    val done = target != null && target.isCommitted(opened.data, draft(target), receipt(target))
                    val video = if (!done && target != null && photo != null) videoDraft(target).takeIf { it.isFile }?.let {
                        runCatching { SelfieVideo.read(it) }.getOrNull()
                    } else null
                    Triple(opened, Triple(photo, video, target?.takeIf { photo != null }?.let(::readLayout)), done)
                }
            }
            saving = false
            result.onSuccess { (opened, media, done) ->
                data = opened.data
                app.attendanceChanged()
                canWrite = true
                recoveryMessage = opened.recoveryFolder?.let {
                    "Dữ liệu chấm công bị hỏng. Bản gốc và ảnh cũ được giữ trong $it. Ứng dụng đã mở kho mới."
                }
                when {
                    done || opened.recoveryFolder != null -> closeCapture()
                    target != null -> {
                        review = media.first
                        reviewVideo = media.second
                        reviewLayout = media.third ?: CaptureLayout()
                        checkCaptureDay(target)
                    }
                }
            }.onFailure {
                data = AttendanceData()
                canWrite = false
                recoveryMessage = "Không mở được kho chấm công. Dữ liệu gốc vẫn được giữ. Thử mở lại để tiếp tục chấm công."
            }
        }
    }

    fun openCapture(target: CaptureTarget) {
        if (!canWrite || saving || !checkCaptureDay(target)) return
        updateCapture(target)
    }

    fun confirmEarlyCheckout(target: CaptureTarget?) {
        earlyCheckout = target
        savedState["earlyCheckout"] = target?.save()
    }

    fun cancelEarlyCheckout() {
        earlyCheckout?.let { captureFeedback = CaptureFeedback(it.day, it.kind) }
        confirmEarlyCheckout(null)
    }

    private fun checkCaptureDay(target: CaptureTarget): Boolean {
        try {
            target.checkDay(Instant.now())
            return true
        } catch (_: CaptureDayChanged) {
            if (capture == target) closeCapture()
            error = "Đã sang ngày mới. Hãy mở lại Hôm nay để chấm công cho ngày hiện tại."
            return false
        }
    }

    fun beginPhoto(): AtomicBoolean? {
        val target = capture ?: return null
        if (takingPhoto || saving || review != null || !checkCaptureDay(target)) return null
        takingPhoto = true
        captureError = false
        return AtomicBoolean(true).also { pendingShot = it }
    }

    fun receivePhoto(
        shot: AtomicBoolean, bitmap: Bitmap?, secondary: Bitmap? = null,
        layout: CaptureLayout = CaptureLayout(), warning: Boolean = false,
    ) {
        val target = capture
        if (target == null || pendingShot !== shot || bitmap == null) {
            bitmap?.recycle()
            secondary?.recycle()
            if (pendingShot === shot) {
                pendingShot = null
                takingPhoto = false
                captureError = true
            }
            return
        }
        receiveMedia(target, shot, layout, warning) { file, compact ->
            try {
                videoDraft(target).delete()
                if (secondary != null) secondaryDraft(target).writePortrait(secondary, compact)
                file.writePortrait(bitmap, compact)
                DraftReview(ReviewImages(bitmap.asImageBitmap(), secondary?.asImageBitmap()))
            } catch (error: Exception) {
                bitmap.recycle()
                secondary?.recycle()
                throw error
            }
        }
    }

    private fun File.writePortrait(bitmap: Bitmap, compact: Boolean) {
        val stored = if (compact && bitmap.height > 800) bitmap.scale(560, 800) else bitmap
        try {
            writeJpeg(stored, compact)
        } finally {
            if (stored !== bitmap) stored.recycle()
        }
    }

    fun receiveVideo(raw: File, layout: CaptureLayout) {
        val target = capture
        val shot = beginPhoto()
        if (target == null || shot == null) {
            raw.delete()
            return
        }
        receiveMedia(target, shot, layout) { file, compact ->
            val video = videoDraft(target)
            try {
                val clip = SelfieVideo.read(raw)
                val poster = clip.poster(compact)
                try {
                    video.writeAtomically { output -> raw.inputStream().use { it.copyTo(output) } }
                    file.writeJpeg(poster, compact)
                    DraftReview(ReviewImages(poster.asImageBitmap()), clip.copy(file = video))
                } catch (error: Exception) {
                    poster.recycle()
                    throw error
                }
            } finally {
                raw.delete()
            }
        }
    }

    private fun receiveMedia(
        target: CaptureTarget, shot: AtomicBoolean, layout: CaptureLayout, warning: Boolean = false,
        write: (File, Boolean) -> DraftReview,
    ) {
        val compact = data?.compactPhotos == true
        val file = draft(target)
        viewModelScope.launch {
            val written = withContext(Dispatchers.IO) {
                val result = runCatching {
                    drafts.mkdirs()
                    layoutDraft(target).writeAtomically { output ->
                        output.write("${layout.primary.name}\n${layout.corner?.name.orEmpty()}\n${layout.compositeVideo}".encodeToByteArray())
                    }
                    write(file, compact)
                }
                if (!shot.get() || result.isFailure) deleteDraft(target)
                result
            }
            if (pendingShot !== shot) return@launch
            pendingShot = null
            takingPhoto = false
            if (written.isSuccess && checkCaptureDay(target)) {
                val draft = written.getOrThrow()
                reviewImages = draft.images
                reviewVideo = draft.video
                reviewLayout = layout
                reviewWarning = warning
                review = file
            } else {
                captureError = written.isFailure
            }
        }
    }

    private fun File.writeJpeg(bitmap: Bitmap, compact: Boolean) = writeAtomically { output ->
        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, if (compact) 60 else 80, output)) {
            throw IOException("JPEG compression failed")
        }
    }

    fun discardReview() {
        if (saving) return
        if (review == null) return
        val previous = capture ?: return
        review = null
        reviewVideo = null
        reviewImages = null
        reviewLayout = CaptureLayout()
        reviewWarning = false
        captureError = false
        // A new target ID prevents a slow discard or late camera callback from touching the next draft.
        capture?.let { target ->
            updateCapture(CaptureTarget(target.kind, target.day, target.time, target.zone, target.retake))
        }
        viewModelScope.launch(Dispatchers.IO) { deleteDraft(previous) }
    }

    fun cancelCapture() {
        if (saving) return
        capture?.takeUnless { it.retake }?.let { captureFeedback = CaptureFeedback(it.day, it.kind) }
        closeCapture()
    }

    private fun closeCapture() {
        if (saving) return
        pendingShot?.set(false)
        pendingShot = null
        takingPhoto = false
        captureError = false
        val target = capture
        review = null
        reviewVideo = null
        reviewImages = null
        reviewLayout = CaptureLayout()
        reviewWarning = false
        updateCapture(null)
        if (target != null) viewModelScope.launch(Dispatchers.IO) { deleteDraft(target) }
    }

    fun usePhoto(caption: String = "") {
        val target = capture ?: return
        val file = review ?: return
        if (!checkCaptureDay(target)) return
        val previous = data ?: return
        val video = reviewVideo
        val layout = reviewLayout
        val secondary = reviewSecondary(target)
        val context = getApplication<Application>()
        val label = if (video == null) "ảnh" else "video"
        save("Không lưu được $label. Thử lại nhé.", {
            if (video == null) {
                store.saveCapture(target, file, receipt(target), null, secondary, layout)
            } else {
                val output = File.createTempFile("selfie-export-", ".mp4", context.cacheDir)
                try {
                    video.export(context, output, previous.compactPhotos)
                    store.saveCapture(target, file, receipt(target), output, layout = layout)
                } finally {
                    output.delete()
                }
            }
        }) {
            layout.corner?.let { cameraPreferences.edit().putString("pipCorner", it.name).apply() }
            val savedFileName = buildString {
                append(target.day)
                if (target.kind == PhotoKind.checkOut) append("-out")
                append(if (video == null) ".jpg" else ".mp4")
            }
            store.photoPath(savedFileName)?.let { savedFile ->
                onCaptureSaved?.invoke(savedFile, video != null, target.kind, caption)
            }
            if (target.retake) mediaRevision++ else captureFeedback = CaptureFeedback(target.day, target.kind, previous)
            closeCapture()
        }
    }

    fun save(message: String, operation: suspend () -> AttendanceData, onSuccess: () -> Unit = {}) {
        if (saving || !canWrite) return
        saving = true
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                try {
                    Result.success(operation())
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (error: Exception) {
                    Result.failure(error)
                }
            }
            saving = false
            result.onSuccess {
                data = it
                app.attendanceChanged()
                onSuccess()
            }.onFailure {
                if (it is CaptureDayChanged) {
                    closeCapture()
                    error = "Đã sang ngày mới. Hãy mở lại Hôm nay để chấm công cho ngày hiện tại."
                } else error = message
            }
        }
    }

    fun prune(now: Instant, zone: ZoneId) {
        val previous = data
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching { if (store.pruneExpiredPhotos(now, zone)) store.read() else null }
            }
            result.onSuccess { pruned ->
                if (pruned != null) {
                    if (data === previous && !saving) data = pruned
                    mediaRevision++
                }
            }.onFailure {
                mediaRevision++
                error = "Không xoá được một số ảnh cũ."
            }
        }
    }

    fun finishCaptureAnimation() {
        captureFeedback = null
    }

    fun reportError(message: String) {
        error = message
    }

    fun dismissError() {
        error = null
    }

    fun dismissRecovery() {
        recoveryMessage = null
    }

    override fun onCleared() {
        pendingShot?.set(false)
    }

    private fun draft(target: CaptureTarget) = File(drafts, "${target.id}.jpg")
    private fun secondaryDraft(target: CaptureTarget) = File(drafts, "${target.id}.pip.jpg")
    private fun layoutDraft(target: CaptureTarget) = File(drafts, "${target.id}.layout")

    private fun readLayout(target: CaptureTarget): CaptureLayout {
        val file = layoutDraft(target)
        if (!file.isFile) return CaptureLayout()
        val lines = file.readLines()
        val primary = CameraFacing.entries.firstOrNull { it.name == lines.firstOrNull() } ?: CameraFacing.front
        val composite = lines.getOrNull(2) == "true" && videoDraft(target).isFile
        val corner = PiPCorner.entries.firstOrNull {
            it.name == lines.getOrNull(1) && (composite || secondaryDraft(target).isFile)
        }
        return CaptureLayout(primary, corner, composite && corner != null)
    }

    private fun videoDraft(target: CaptureTarget) = File(drafts, "${target.id}.mp4")
    private fun receipt(target: CaptureTarget) = File(drafts, "${target.id}.committing")

    private fun deleteDraft(target: CaptureTarget) {
        draft(target).delete()
        videoDraft(target).delete()
        secondaryDraft(target).delete()
        layoutDraft(target).delete()
    }

    private fun updateCapture(target: CaptureTarget?) {
        capture = target
        savedState["capture"] = target?.save()
    }
}
