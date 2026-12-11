package io.github.duong6003.imhere

import android.Manifest
import android.app.Activity
import android.graphics.Bitmap
import android.app.admin.DevicePolicyManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.ActivityCompat
import androidx.camera.core.ImageCapture
import androidx.camera.video.FileOutputOptions
import androidx.camera.video.Recording
import androidx.camera.video.VideoRecordEvent
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import io.github.duong6003.imhere.core.CameraCaptureMode
import io.github.duong6003.imhere.core.CameraFacing
import io.github.duong6003.imhere.core.PiPCorner
import io.github.duong6003.imhere.core.DayText
import io.github.duong6003.imhere.core.PhotoKind
import io.github.duong6003.imhere.ui.GlassAction
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.LocalPhotoTransition
import io.github.duong6003.imhere.ui.LocalReduceMotion
import io.github.duong6003.imhere.ui.Motion
import io.github.duong6003.imhere.ui.photoBounds
import io.github.duong6003.imhere.ui.SkyText
import io.github.duong6003.imhere.ui.skyCard
import io.github.duong6003.imhere.ui.skyPill
import java.time.Instant
import java.io.File
import kotlin.math.PI
import kotlin.math.cos
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

@Composable
internal fun SelfieScreen(
    target: CaptureTarget,
    attendance: AttendanceViewModel,
    active: Boolean,
    originalTime: Instant?,
) {
    val context = LocalContext.current
    val sky = LocalSky.current
    val scope = rememberCoroutineScope()
    val owner = LocalLifecycleOwner.current
    val reduced = LocalReduceMotion.current
    val haptic = LocalHapticFeedback.current
    val cameraKey = LocalPhotoTransition.current?.cameraKey
    val resumed = owner.lifecycle.currentStateAsState().value.isAtLeast(Lifecycle.State.RESUMED)
    val activeNow by rememberUpdatedState(active)
    val flash = remember { Animatable(0f) }
    var flashTrigger by remember { mutableIntStateOf(0) }
    LaunchedEffect(flashTrigger, reduced) {
        if (flashTrigger > 0) {
            flash.snapTo(if (reduced) .18f else .35f)
            delay(24)
            flash.animateTo(0f, tween(if (reduced) 150 else 180, easing = Motion.easeOut))
        }
    }
    val saving = attendance.saving
    val onClose = attendance::cancelCapture
    val permission = Manifest.permission.CAMERA
    val frontCamera = remember(context) { context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_FRONT) }
    val backCamera = remember(context) { context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA) }
    val hasCamera = frontCamera || backCamera
    val bothCameras = frontCamera && backCamera
    val hasMicrophone = remember(context) { context.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE) }
    var mode by rememberSaveable {
        val preferred = attendance.preferredCameraMode
        val initialMode = when {
            bothCameras && preferred != null -> preferred
            frontCamera -> CameraCaptureMode.front
            else -> CameraCaptureMode.back
        }
        mutableStateOf(initialMode)
    }
    var primary by rememberSaveable {
        mutableStateOf(if (mode == CameraCaptureMode.back) CameraFacing.back else CameraFacing.front)
    }
    var corner by rememberSaveable { mutableStateOf(attendance.preferredPiPCorner) }
    var forcedFacing by remember { mutableStateOf<CameraFacing?>(null) }
    var videoOnly by remember { mutableStateOf(false) }
    var parallelAvailable by remember { mutableStateOf(true) }
    var dualVideoUnavailable by remember { mutableStateOf(false) }
    var dragging by remember { mutableStateOf(false) }
    var previewSnapshot by remember { mutableStateOf<(() -> Bitmap?)?>(null) }
    var outgoingPreview by remember { mutableStateOf<ImageBitmap?>(null) }
    var swapCount by remember { mutableIntStateOf(0) }
    val previewFade = remember { Animatable(0f) }
    val dual = mode == CameraCaptureMode.dual
    val main = forcedFacing ?: primary
    val concurrent = dual && parallelAvailable && forcedFacing == null
    val canComposeVideo = dual && parallelAvailable && !dualVideoUnavailable
    val composedCorner = corner.takeIf { videoOnly && concurrent }
    var announcement by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(announcement) {
        if (announcement != null) {
            delay(1_200)
            announcement = null
        }
    }
    fun hasPermission() = ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED
    fun cameraDisabled(): Boolean = try {
        context.getSystemService(DevicePolicyManager::class.java)?.getCameraDisabled(null) == true
    } catch (_: SecurityException) {
        false // CameraX also reports when device policy blocks opening the camera.
    }

    var allowed by remember { mutableStateOf(hasPermission()) }
    var restricted by remember { mutableStateOf(cameraDisabled()) }
    var microphoneEnabled by rememberSaveable(target.id) { mutableStateOf(false) }
    var requestingMicrophone by remember { mutableStateOf(false) }
    var showMicrophoneSettings by remember { mutableStateOf(false) }
    var requested by rememberSaveable { mutableStateOf(false) }
    var requesting by remember { mutableStateOf(false) }
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        allowed = it
        requesting = false
    }
    val microphonePermission = Manifest.permission.RECORD_AUDIO
    val requestMicrophone = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        requestingMicrophone = false
        microphoneEnabled = granted && activeNow
        if (!granted && activeNow) {
            val activity = context as? Activity
            if (activity != null && ActivityCompat.shouldShowRequestPermissionRationale(activity, microphonePermission)) {
                announcement = "Chưa cấp quyền mic. Chạm nút mic để thử lại."
            } else {
                showMicrophoneSettings = true
            }
        }
    }

    fun toggleMicrophone() {
        if (microphoneEnabled) {
            microphoneEnabled = false
        } else if (ContextCompat.checkSelfPermission(context, microphonePermission) == PackageManager.PERMISSION_GRANTED) {
            microphoneEnabled = true
        } else {
            requestingMicrophone = true
            requestMicrophone.launch(microphonePermission)
        }
    }
    DisposableEffect(owner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                allowed = hasPermission()
                restricted = cameraDisabled()
            }
        }
        owner.lifecycle.addObserver(observer)
        onDispose { owner.lifecycle.removeObserver(observer) }
    }
    var lastPhoto by remember { mutableStateOf<File?>(null) }
    var lastVideo by remember { mutableStateOf<SelfieVideo?>(null) }
    var lastReviewImages by remember { mutableStateOf<ReviewImages?>(null) }
    var lastSecondary by remember { mutableStateOf<File?>(null) }
    var lastLayout by remember { mutableStateOf(CaptureLayout()) }
    val currentPhoto = attendance.review
    val receivedPhoto = active && currentPhoto != null && lastPhoto != currentPhoto
    val photo = if (active) currentPhoto else lastPhoto
    val video = if (active && photo != null) attendance.reviewVideo else lastVideo
    val reviewImages = if (active && photo != null) attendance.reviewImages else lastReviewImages
    val secondary = if (active && photo != null) attendance.reviewSecondary(target) else lastSecondary
    val layout = if (active && photo != null) attendance.reviewLayout else lastLayout
    SideEffect {
        if (currentPhoto != null) {
            lastPhoto = currentPhoto
            lastVideo = attendance.reviewVideo
            lastReviewImages = attendance.reviewImages
            lastSecondary = attendance.reviewSecondary(target)
            lastLayout = attendance.reviewLayout
        }
    }
    LaunchedEffect(active, hasCamera, restricted, photo) {
        if (active && photo == null && hasCamera && !restricted && !hasPermission() && !requested) {
            requested = true
            requesting = true
            request.launch(permission)
        }
    }

    var status by remember { mutableStateOf(CameraStatus.loading) }
    var capture by remember { mutableStateOf<SelfieUseCases?>(null) }
    LaunchedEffect(outgoingPreview, status, reduced) {
        if (outgoingPreview != null) {
            previewFade.snapTo(1f)
            if (status == CameraStatus.ready) {
                previewFade.animateTo(0f, tween(if (reduced) 180 else 220))
                outgoingPreview = null
            } else if (status != CameraStatus.loading) outgoingPreview = null
        }
    }
    var recording by remember(target.id) { mutableStateOf<Recording?>(null) }
    var stopping by remember(target.id) { mutableStateOf(false) }
    var discardRecording by remember(target.id) { mutableStateOf(false) }
    var startedAt by remember(target.id) { mutableLongStateOf(0L) }
    var elapsedMs by remember(target.id) { mutableLongStateOf(0L) }
    val elapsedSeconds by remember(target.id) { derivedStateOf { (elapsedMs / 1_000).toInt() } }
    var handsFree by remember(target.id) { mutableStateOf(false) }
    var pendingRecording by remember(target.id) { mutableStateOf<Job?>(null) }
    var frozenPrimary by remember { mutableStateOf<ImageBitmap?>(null) }
    val switchProgress = remember { Animatable(0f) }
    LaunchedEffect(frozenPrimary, reduced) {
        if (frozenPrimary != null && !reduced) {
            switchProgress.snapTo(0f)
            switchProgress.animateTo(1f, tween(1_000))
        }
    }
    val recordingUi = (recording != null || pendingRecording != null) && !stopping
    val cameraBusy = recording != null || pendingRecording != null || attendance.takingPhoto
    val takingPhoto = attendance.takingPhoto
    val captureError = attendance.captureError
    var retry by remember { mutableIntStateOf(0) }
    val tag = if (target.kind == PhotoKind.checkIn) "Vào" else "Ra"
    val clock = DayText.clock(originalTime ?: target.time, target.zone)
    val noCamera = !hasCamera || status == CameraStatus.noCamera
    val cameraRestricted = restricted || status == CameraStatus.restricted
    val denied = !allowed && requested && !requesting
    val largeText = LocalDensity.current.fontScale >= 1.4f
    val canCapture = active && resumed && photo == null && allowed && status == CameraStatus.ready &&
        !cameraBusy && !saving && !dragging && !requestingMicrophone
    val captureReady by rememberUpdatedState(canCapture)
    val latestCapture by rememberUpdatedState(capture)

    fun selectMode() {
        outgoingPreview = previewSnapshot?.invoke()?.asImageBitmap()
        mode = CameraCaptureMode.entries[(mode.ordinal + 1) % CameraCaptureMode.entries.size]
        attendance.preferredCameraMode = mode
        primary = if (mode == CameraCaptureMode.back) CameraFacing.back else CameraFacing.front
        capture = null
        status = CameraStatus.loading
        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
        announcement = if (mode == CameraCaptureMode.dual) "Cả hai" else primary.label
    }

    fun swapPiP() {
        outgoingPreview = previewSnapshot?.invoke()?.asImageBitmap()
        swapCount++
        primary = primary.other
        if (!parallelAvailable) {
            capture = null
            status = CameraStatus.loading
        }
        haptic.performHapticFeedback(HapticFeedbackType.ContextClick)
        announcement = "Ảnh chính · ${primary.label}"
    }

    fun switchLens(facing: CameraFacing?) {
        val next = facing ?: primary
        if (next != (forcedFacing ?: primary) || concurrent) {
            capture = null
            status = CameraStatus.loading
        }
        forcedFacing = facing
        if (facing == null) videoOnly = false
    }

    suspend fun awaitCamera(facing: CameraFacing): SelfieUseCases? = withTimeoutOrNull(4_000) {
        snapshotFlow { capture to status }.first { (useCases, next) ->
            useCases?.cameras?.containsKey(facing) == true || next == CameraStatus.unavailable ||
                next == CameraStatus.restricted || next == CameraStatus.noCamera
        }.first
    }

    fun takePhoto() {
        if (!activeNow || !owner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) return
        if (!hasPermission()) {
            allowed = false
            return
        }
        val useCases = latestCapture ?: return
        val shot = attendance.beginPhoto() ?: return
        val selected = primary
        val selectedCorner = corner
        val executor = ContextCompat.getMainExecutor(context)
        flashTrigger++
        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        scope.launch {
            var front: Bitmap? = null
            var back: Bitmap? = null
            var delivered = false
            suspend fun snap(facing: CameraFacing, useCase: ImageCapture?): Bitmap? = withTimeoutOrNull(4_000) {
                if (useCase == null) return@withTimeoutOrNull null
                suspendCancellableCoroutine<Bitmap?> { result ->
                    try {
                        useCase.takeSelfie(executor, facing, shot) { photo ->
                            result.resume(photo.getOrNull()) { _, bitmap, _ -> bitmap?.recycle() }
                        }
                    } catch (_: IllegalStateException) {
                        result.resume(null) { _, _, _ -> }
                    }
                }
            }
            try {
                if (!dual) {
                    val bitmap = snap(selected, useCases.cameras[selected])
                    attendance.receivePhoto(shot, bitmap, layout = CaptureLayout(selected))
                } else {
                    if (useCases.cameras.size == 2) {
                        coroutineScope {
                            val selfie = async { snap(CameraFacing.front, useCases.cameras[CameraFacing.front]) }
                            back = snap(CameraFacing.back, useCases.cameras[CameraFacing.back])
                            front = selfie.await()
                        }
                    } else {
                        val first = snap(selected, useCases.cameras[selected])
                        if (selected == CameraFacing.front) front = first else back = first
                        frozenPrimary = first?.copy(Bitmap.Config.ARGB_8888, false)?.asImageBitmap()
                        val other = selected.other
                        switchLens(other)
                        val second = snap(other, awaitCamera(other)?.cameras?.get(other))
                        if (other == CameraFacing.front) front = second else back = second
                    }
                    val layout = when {
                        front != null && back != null -> CaptureLayout(selected, selectedCorner)
                        back != null -> CaptureLayout(CameraFacing.back)
                        else -> CaptureLayout(CameraFacing.front)
                    }
                    val first = if (layout.primary == CameraFacing.front) front else back
                    val second = if (layout.corner == null) null else if (layout.primary == CameraFacing.front) back else front
                    attendance.receivePhoto(shot, first, second, layout, warning = second == null)
                    front = null
                    back = null
                }
                delivered = true
            } finally {
                frozenPrimary = null
                if (forcedFacing != null) switchLens(null)
                front?.recycle()
                back?.recycle()
                if (!delivered) attendance.receivePhoto(shot, null)
            }
        }
    }

    fun stopRecording() {
        val pending = pendingRecording
        pending?.cancel()
        pendingRecording = null
        val current = recording ?: run {
            if (pending != null && activeNow && !discardRecording) {
                announcement = "Giữ nút đến khi bắt đầu quay"
            }
            return
        }
        if (stopping) return
        stopping = true
        current.stop()
    }

    fun recordVideo(cases: SelfieUseCases, free: Boolean, includeAudio: Boolean): Boolean {
        val useCase = cases.video ?: return false
        if (includeAudio && ContextCompat.checkSelfPermission(context, microphonePermission) != PackageManager.PERMISSION_GRANTED) {
            microphoneEnabled = false
            showMicrophoneSettings = true
            return false
        }
        var temporary: File? = null
        try {
            val raw = File.createTempFile("selfie-raw-", ".mp4", context.cacheDir)
            temporary = raw
            val options = FileOutputOptions.Builder(raw).setDurationLimitMillis(VIDEO_MAX_MS).build()
            discardRecording = false
            startedAt = 0
            elapsedMs = 0
            handsFree = free
            val pending = useCase.output.prepareRecording(context, options)
            val configured = if (includeAudio) pending.withAudioEnabled() else pending
            recording = configured.start(ContextCompat.getMainExecutor(context)) { event ->
                when (event) {
                    is VideoRecordEvent.Start -> startedAt = SystemClock.elapsedRealtime()
                    is VideoRecordEvent.Status -> {
                        startedAt = SystemClock.elapsedRealtime() - event.recordingStats.recordedDurationNanos / 1_000_000
                    }
                    is VideoRecordEvent.Finalize -> {
                        val outcome = recordingOutcome(event.recordingStats.recordedDurationNanos / 1_000_000, event.error, stopping)
                        recording = null
                        stopping = false
                        if (discardRecording || !activeNow || attendance.capture?.id != target.id) {
                            raw.delete()
                        } else when (outcome) {
                            RecordingOutcome.Video -> attendance.receiveVideo(
                                raw, CaptureLayout(cases.videoFacing, cases.composedCorner, cases.composedCorner != null),
                            )
                            RecordingOutcome.Photo -> {
                                raw.delete()
                                if (!videoOnly && forcedFacing == null) takePhoto()
                            }
                            RecordingOutcome.Retry -> {
                                raw.delete()
                                Log.w("SelfieScreen", "Recording failed (${event.error})", event.cause)
                                attendance.reportError("Không quay được video. Thử lại nhé.")
                            }
                        }
                        if (videoOnly || forcedFacing != null) switchLens(null)
                    }
                }
            }
            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
            return true
        } catch (error: Exception) {
            temporary?.delete()
            Log.w("SelfieScreen", "Could not start recording", error)
            attendance.reportError(if (includeAudio) "Không quay được video có tiếng. Bạn có thể tắt mic rồi thử lại."
                else "Không quay được video. Thử lại nhé.")
            return false
        }
    }

    fun startRecording(free: Boolean): Boolean {
        if (!captureReady || !hasPermission()) return false
        val useCases = latestCapture ?: return false
        val compose = canComposeVideo
        val facing = if (dual && !compose) CameraFacing.front else primary
        val includeAudio = microphoneEnabled
        if (!compose && useCases.videoFacing == facing && useCases.video != null) {
            return recordVideo(useCases, free, includeAudio)
        }
        handsFree = free
        startedAt = 0
        elapsedMs = 0
        if (!compose) switchLens(facing)
        videoOnly = true
        capture = null
        status = CameraStatus.loading
        pendingRecording = scope.launch {
            try {
                val camera = withTimeoutOrNull(5_000) {
                    snapshotFlow { capture to status }.first { (cases, next) ->
                        (cases?.video != null && (cases.composedCorner != null) == compose) ||
                            next == CameraStatus.unavailable || next == CameraStatus.restricted || next == CameraStatus.noCamera
                    }.first
                }
                if (camera?.video == null) {
                    if (compose && status != CameraStatus.restricted) {
                        dualVideoUnavailable = true
                        attendance.reportError("Không mở được chế độ quay hai camera. Lần quay tiếp theo sẽ dùng camera trước.")
                    } else {
                        attendance.reportError("Không quay được video. Thử lại nhé.")
                    }
                } else {
                    recordVideo(camera, free, includeAudio)
                }
            } finally {
                pendingRecording = null
                if (recording == null) switchLens(null)
            }
        }
        return true
    }

    LaunchedEffect(recordingUi) {
        if (recordingUi) {
            while (elapsedMs < VIDEO_MAX_MS) {
                withFrameNanos {
                    if (startedAt != 0L) {
                        elapsedMs = (SystemClock.elapsedRealtime() - startedAt).coerceIn(elapsedMs, VIDEO_MAX_MS)
                    }
                }
            }
        }
    }
    DisposableEffect(owner, target.id) {
        fun cancelRecording() {
            discardRecording = true
            stopRecording()
        }
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_PAUSE) cancelRecording() }
        owner.lifecycle.addObserver(observer)
        onDispose {
            owner.lifecycle.removeObserver(observer)
            cancelRecording()
        }
    }

    LaunchedEffect(currentPhoto, active) {
        if (receivedPhoto) {
            val feedback = if (secondary != null) HapticFeedbackType.SegmentTick else HapticFeedbackType.LongPress
            haptic.performHapticFeedback(feedback)
        }
    }

    fun retake() {
        if (saving || !active) return
        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
        capture = null
        status = CameraStatus.loading
        retry++
        attendance.discardReview()
    }
    BackHandler(enabled = active) {
        if (recording == null && pendingRecording == null) {
            if (photo != null) retake() else onClose()
        }
    }
    if (showMicrophoneSettings && active) {
        AlertDialog(
            onDismissRequest = { showMicrophoneSettings = false },
            title = { Text("Cần quyền mic") },
            text = { Text("Cho phép imin dùng mic để quay video có tiếng.") },
            confirmButton = {
                TextButton(onClick = {
                    showMicrophoneSettings = false
                    context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
                }) { Text("Mở Cài đặt") }
            },
            dismissButton = {
                TextButton(onClick = { showMicrophoneSettings = false }) { Text("Để sau") }
            },
        )
    }
    Column(
        Modifier.fillMaxSize().padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.widthIn(max = 440.dp).fillMaxWidth().heightIn(min = 48.dp)) {
            GlassAction("Đóng camera", onClose, Modifier.align(Alignment.CenterStart).alpha(if (recordingUi) .35f else 1f),
                enabled = active && !saving && recording == null && pendingRecording == null, icon = R.drawable.ic_close, iconOnly = true)
            if (bothCameras && photo == null && allowed && !cameraRestricted) {
                val enabled = active && !cameraBusy && !dragging && !saving
                val (name, hint, icon) = when (mode) {
                    CameraCaptureMode.front -> Triple("Trước", "đổi sang camera sau", R.drawable.ic_camera_front)
                    CameraCaptureMode.back -> Triple("Sau", "đổi sang chế độ cả hai", R.drawable.ic_camera_back)
                    CameraCaptureMode.dual -> Triple("Cả hai", "đổi sang camera trước", R.drawable.ic_camera_dual)
                }
                GlassAction("Chế độ camera · $name", { selectMode() },
                    Modifier.align(Alignment.CenterEnd).alpha(if (enabled) 1f else .35f),
                    enabled = enabled, icon = icon, iconOnly = true, accessibilityAction = hint)
            }
            Row(
                Modifier.align(Alignment.Center).skyPill().padding(horizontal = 14.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(7.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(Modifier.size(7.dp).graphicsLayer {
                    alpha = if (recordingUi && !reduced) (.675 + .325 * cos(elapsedMs / 1000.0 * 2 * PI)).toFloat() else 1f
                }.background(sky.accent, CircleShape))
                val label = when {
                    recordingUi -> "0:0$elapsedSeconds / 0:05"
                    target.retake -> "Chụp lại · $tag $clock"
                    else -> "$tag · $clock"
                }
                Text(label, style = SkyText.roundedSubheadline.copy(fontFeatureSettings = "tnum"))
            }
        }

        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(vertical = 15.dp), contentAlignment = Alignment.Center) {
            val frameWidth = minOf(maxWidth, maxHeight * selfieRatio, 420.dp)
            if (frameWidth > 0.dp) {
                val bounds = if (cameraKey == null) Modifier else Modifier.photoBounds(cameraKey, selfieShape)
                Box(
                    Modifier.width(frameWidth).aspectRatio(selfieRatio).then(bounds).shadow(16.dp, selfieShape).clip(selfieShape)
                        .then(if (photo == null && (!allowed || noCamera || cameraRestricted || status == CameraStatus.unavailable)) {
                            Modifier.skyCard(32.dp)
                        } else Modifier.background(sky.viewfinderBottom, selfieShape)),
                    contentAlignment = Alignment.Center,
                ) {
                    AnimatedContent(photo != null, Modifier.fillMaxSize(), transitionSpec = { reviewFade(reduced).using(null) }, label = "Xem lại ảnh") { review ->
                        when {
                            review -> {
                                val image = reviewImages?.primary ?: rememberStoredPhoto(photo ?: lastPhoto, maxDimension = 1600)
                                val label = if (video != null) "video" else "ảnh"
                                Box(Modifier.fillMaxSize().semantics(mergeDescendants = true) {
                                    contentDescription = "Xem trước $label ${tag.lowercase()} lúc $clock" +
                                        (if (layout.corner != null) ", $label cả hai camera" else "") +
                                        (if (layout.corner != null || layout.primary == CameraFacing.back) ", ảnh chính ${layout.primary.label.lowercase()}" else "")
                                    liveRegion = LiveRegionMode.Polite
                                }) {
                                    if (image != null) Image(image, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                                    else CircularProgressIndicator()
                                    if (video != null) {
                                        SelfieVideoPlayback(video.file, active && photo != null, hasAudio = video.hasAudio)
                                        VideoDurationPill(video, Modifier.align(Alignment.TopStart).padding(14.dp))
                                    }
                                    PhotoLabel("$tag $clock" + if (layout.primary == CameraFacing.back) " · Cam sau" else "",
                                        Modifier.align(Alignment.BottomStart).padding(start = 10.dp))
                                    val pipImage = reviewImages?.secondary ?: rememberStoredPhoto(secondary, maxDimension = 512)
                                    val pipCorner = layout.corner
                                    if (pipImage != null && pipCorner != null) {
                                        CameraPiP(pipCorner, PiPSurface.Detail) { PiPImage(pipImage) }
                                    }
                                    if (attendance.reviewWarning) {
                                        CameraStatusPill("Không chụp được camera còn lại, giữ ảnh đã chụp nhé", Modifier.align(Alignment.TopCenter))
                                    }
                                }
                            }
                            noCamera -> CameraMessage("Thiết bị không có camera", "imin cần một camera để chụp ảnh chấm công.")
                            cameraRestricted -> CameraMessage("Camera đang bị giới hạn", "Thiết bị đang chặn quyền camera trong cấu hình quản lý.")
                            denied -> CameraMessage(
                                "Cần quyền camera",
                                "Bật quyền camera cho imin trong Cài đặt để chụp ảnh khi có mặt.",
                                privacyNote = true,
                            )
                            !allowed -> CircularProgressIndicator()
                            else -> {
                                key(retry) {
                                    SelfieCamera(main, concurrent,
                                        allowVideo = !(takingPhoto && forcedFacing == CameraFacing.back),
                                        videoOnly = videoOnly,
                                        composedCorner = composedCorner,
                                        focusEnabled = !cameraBusy && !dragging,
                                        description = if (dual && (!recordingUi || composedCorner != null)) "Khung ngắm cả hai camera, ảnh chính là ${primary.label.lowercase()}" +
                                            if (recordingUi) ", đang ghi hình" else "" else "Khung ngắm ${main.label.lowercase()}",
                                        onConcurrentUnavailable = {
                                            capture = null
                                            if (composedCorner != null) {
                                                status = CameraStatus.unavailable
                                            } else {
                                                parallelAvailable = false
                                                status = CameraStatus.loading
                                            }
                                        },
                                        onStatus = { next, useCase -> status = next; capture = useCase },
                                        onSnapshot = { previewSnapshot = it },
                                    ) { preview ->
                                        val frozen = frozenPrimary
                                        val outgoing = outgoingPreview
                                        if (outgoing != null && !cameraBusy) {
                                            Image(outgoing, null, Modifier.fillMaxSize()
                                                .graphicsLayer { alpha = previewFade.value }
                                                .then(if (reduced) Modifier else Modifier.blur(2.dp)), contentScale = ContentScale.Crop)
                                        }
                                        if (frozen != null) PiPImage(frozen)
                                        if (dual && !videoOnly && !recordingUi) {
                                            val locked = cameraBusy || saving || !active
                                            CameraPiP(corner, PiPSurface.Finder,
                                                description = "Ô nhỏ: ${primary.other.label}, góc ${corner.spoken}",
                                                dashed = preview == null && frozen == null,
                                                activeProgress = if (frozen != null && !reduced) ({ switchProgress.value }) else null,
                                                onSwap = if (locked) null else ({ swapPiP() }),
                                                onMove = if (locked) null else ({ next -> corner = next; announcement = "Ô nhỏ · Góc ${next.spoken}" }),
                                                onDrag = { dragging = it },
                                                swapTrigger = swapCount.takeIf { it > 0 },
                                            ) {
                                                when {
                                                    preview != null -> preview()
                                                    else -> Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = .35f)),
                                                        contentAlignment = Alignment.Center) {
                                                        Text(if (primary == CameraFacing.front) "Sau" else "Trước",
                                                            Modifier.semantics { hideFromAccessibility() },
                                                            color = Color.White, style = SkyText.caption)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if (status == CameraStatus.unavailable && frozenPrimary == null) {
                                    CameraMessage("Camera chưa sẵn sàng", "Kiểm tra quyền truy cập camera rồi thử lại nhé.")
                                } else {
                                    Box(Modifier.fillMaxSize().border(if (recordingUi) 2.5.dp else 1.dp,
                                        if (recordingUi) sky.accent.copy(alpha = .85f) else Color.White.copy(alpha = .25f),
                                        selfieShape))
                                    ViewfinderCorners(Color.White.copy(alpha = if (recordingUi) .15f else .45f),
                                        inset = 19.dp, stroke = 2.dp, omitted = corner.takeIf { dual && !recordingUi })
                                    if (status == CameraStatus.loading && !cameraBusy) CircularProgressIndicator()
                                    val notice = if (frozenPrimary != null) "Đang chụp camera còn lại…" else announcement
                                    if (notice != null) CameraStatusPill(notice, Modifier.align(Alignment.TopCenter))
                                }
                            }
                        }
                    }
                    Box(Modifier.matchParentSize().drawBehind {
                        if (flash.value > 0f) drawRect(Color.White.copy(alpha = flash.value))
                    })
                }
            }
        }

        AnimatedContent(photo != null, Modifier.widthIn(max = 440.dp).fillMaxWidth(),
            transitionSpec = { reviewFade(reduced).using(null) }, label = "Điều khiển camera",
        ) { review ->
            Column(
                Modifier.fillMaxWidth().heightIn(min = if (largeText) 126.dp else 122.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically),
            ) {
                when {
                    review -> ReviewButtons(largeText, saving, active && photo != null, video != null, onRetake = ::retake, onUse = {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        attendance.usePhoto()
                    })
                    noCamera || cameraRestricted -> GlassAction(
                        if (noCamera) "Đóng" else "Đã hiểu", onClose, Modifier.fillMaxWidth(), primary = true,
                    )
                    denied -> {
                        GlassAction("Mở Cài đặt", {
                            context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
                        }, Modifier.fillMaxWidth(), primary = true)
                        GlassAction("Để sau", onClose, Modifier.fillMaxWidth())
                    }
                    status == CameraStatus.unavailable -> GlassAction("Thử lại", {
                        status = CameraStatus.loading
                        retry++
                    }, primary = true)
                    else -> Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        Text(
                            when {
                                captureError -> "Không lưu được ảnh hoặc video. Thử lại nhé."
                                pendingRecording != null && composedCorner != null -> "Giữ nút · Đang mở hai camera…"
                                pendingRecording != null -> "Đang mở ${main.label.lowercase()}…"
                                recordingUi && startedAt == 0L -> "Đang chuẩn bị quay…"
                                recordingUi && handsFree -> "Chạm nút dừng để kết thúc sớm"
                                recordingUi -> "Thả tay để dừng"
                                dragging -> "Thả tay để hít vào góc gần nhất"
                                canComposeVideo -> "Chạm chụp · Giữ quay cả hai camera"
                                dual -> "Chạm chụp cả hai · Giữ quay cam trước"
                                else -> "Chạm chụp · Giữ quay 5 giây"
                            },
                            Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                            style = SkyText.caption, fontWeight = FontWeight.Medium, color = sky.inkSecondary,
                            textAlign = TextAlign.Center,
                        )
                        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                            SelfieShutter(
                                canCapture, takingPhoto || stopping, recordingUi,
                                dual = dual, recordsDualVideo = canComposeVideo, includesAudio = microphoneEnabled,
                                elapsedMs = { elapsedMs }, onTap = { takePhoto() },
                                onStart = { startRecording(it) }, onStop = { stopRecording() },
                            )
                            if (hasMicrophone) {
                                GlassAction(
                                    if (microphoneEnabled) "Tắt mic khi quay" else "Bật mic khi quay",
                                    ::toggleMicrophone,
                                    Modifier.align(Alignment.CenterEnd).padding(end = 12.dp)
                                        .alpha(if (canCapture) 1f else .45f),
                                    enabled = canCapture,
                                    icon = if (microphoneEnabled) R.drawable.ic_mic else R.drawable.ic_mic_off,
                                    iconOnly = true,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CameraStatusPill(label: String, modifier: Modifier) {
    Text(label, modifier.padding(top = 14.dp, start = 14.dp, end = 14.dp)
        .background(Color.Black.copy(alpha = .65f), CircleShape)
        .padding(horizontal = 10.dp, vertical = 6.dp)
        .semantics { liveRegion = LiveRegionMode.Polite },
        color = Color.White, style = SkyText.caption, textAlign = TextAlign.Center)
}

private fun reviewFade(reduced: Boolean): ContentTransform {
    val timing = if (reduced) tween<Float>(200, easing = Motion.easeInOut) else Motion.spring(250)
    return fadeIn(timing) togetherWith fadeOut(timing)
}

@Composable
private fun CameraMessage(title: String, message: String, privacyNote: Boolean = false) {
    Column(
        Modifier.fillMaxWidth()
            .verticalScroll(rememberScrollState()).padding(18.dp).semantics(mergeDescendants = true) {
                liveRegion = LiveRegionMode.Polite
            },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        val sky = LocalSky.current
        Box(Modifier.size(62.dp).border(3.dp, sky.track, CircleShape), contentAlignment = Alignment.Center) {
            CameraNoticeIcon(sky.inkSecondary)
        }
        Text(title, style = SkyText.title2, textAlign = TextAlign.Center)
        Text(message, style = SkyText.subheadline, color = sky.inkSecondary, textAlign = TextAlign.Center)
        if (privacyNote) Text("Ảnh chỉ lưu trên máy, không tải lên mạng",
            Modifier.skyPill().padding(horizontal = 10.dp, vertical = 6.dp),
            style = SkyText.caption, color = sky.inkSecondary, textAlign = TextAlign.Center)
    }
}

@Composable
private fun CameraNoticeIcon(color: Color) {
    Canvas(Modifier.size(23.dp)) {
        val line = 1.6.dp.toPx()
        val width = size.width
        drawRoundRect(color, Offset(line, width * .24f),
            Size(width - line * 2, width * .64f),
            CornerRadius(4.dp.toPx()),
            style = Stroke(line))
        drawCircle(color, width * .18f, Offset(center.x, width * .56f),
            style = Stroke(line))
        drawLine(color, Offset(width * .37f, width * .13f),
            Offset(width * .63f, width * .13f), line)
    }
}

@Composable
private fun ReviewButtons(
    largeText: Boolean, saving: Boolean, active: Boolean, video: Boolean, onRetake: () -> Unit, onUse: () -> Unit,
) {
    val label = if (saving) "Đang lưu…" else if (video) "Dùng video" else "Dùng ảnh"
    val use: @Composable (Modifier) -> Unit = { modifier ->
        GlassAction(label, onUse, modifier.heightIn(min = 52.dp),
            primary = true, enabled = active && !saving, icon = R.drawable.ic_check, loading = saving)
    }
    val retake: @Composable (Modifier) -> Unit = { modifier ->
        GlassAction("Chụp lại", onRetake, modifier.heightIn(min = 52.dp), enabled = active && !saving, icon = R.drawable.ic_refresh)
    }
    if (largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            use(Modifier.fillMaxWidth())
            retake(Modifier.fillMaxWidth())
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            retake(Modifier.weight(1f))
            use(Modifier.weight(1.25f))
        }
    }
}
