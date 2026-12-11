package io.github.duong6003.imhere

import android.graphics.Bitmap
import android.graphics.Matrix
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.util.Size
import android.util.Log
import android.view.View
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.core.CompositionSettings
import androidx.camera.core.ConcurrentCamera
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.MirrorMode
import androidx.camera.core.Preview
import androidx.camera.core.UseCaseGroup
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.video.FallbackStrategy
import androidx.camera.video.Quality
import androidx.camera.video.QualitySelector
import androidx.camera.video.Recorder
import androidx.camera.video.VideoCapture
import androidx.camera.view.PreviewView
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.Observer
import androidx.lifecycle.compose.LocalLifecycleOwner
import io.github.duong6003.imhere.ui.Motion
import io.github.duong6003.imhere.ui.LocalReduceMotion
import io.github.duong6003.imhere.core.CameraFacing
import io.github.duong6003.imhere.core.PiPCorner
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asExecutor
import kotlinx.coroutines.delay

internal enum class CameraStatus { loading, ready, noCamera, restricted, unavailable }

internal data class SelfieUseCases(
    val cameras: Map<CameraFacing, ImageCapture>,
    val video: VideoCapture<Recorder>?,
    val videoFacing: CameraFacing,
    val composedCorner: PiPCorner? = null,
)

private val CameraFacing.selector
    get() = if (this == CameraFacing.front) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA

@Composable
internal fun SelfieCamera(
    main: CameraFacing,
    concurrent: Boolean,
    allowVideo: Boolean,
    videoOnly: Boolean,
    composedCorner: PiPCorner?,
    focusEnabled: Boolean,
    description: String,
    onConcurrentUnavailable: () -> Unit,
    onStatus: (CameraStatus, SelfieUseCases?) -> Unit,
    onSnapshot: (() -> Bitmap?) -> Unit,
    pip: @Composable (preview: (@Composable () -> Unit)?) -> Unit,
) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val reduced = LocalReduceMotion.current
    val report by rememberUpdatedState(onStatus)
    val fallback by rememberUpdatedState(onConcurrentUnavailable)
    val canFocus by rememberUpdatedState(focusEnabled)
    val lenses = if (concurrent && composedCorner == null) CameraFacing.entries else listOf(main)
    val pipInset = with(LocalDensity.current) { PiPSurface.Finder.inset.dp.toPx() }
    val views = remember(context, lenses) {
        lenses.associateWith {
            PreviewView(context).apply {
                implementationMode = PreviewView.ImplementationMode.COMPATIBLE
                scaleType = PreviewView.ScaleType.FILL_CENTER
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }
        }
    }
    val surfaces = remember(views) {
        views.mapValues { (_, view) -> movableContentOf { AndroidView({ view }, Modifier.fillMaxSize()) } }
    }
    var frameReady by remember { mutableStateOf(false) }
    var cameras by remember(views) { mutableStateOf<Map<CameraFacing, Camera>>(emptyMap()) }
    var focus by remember { mutableStateOf<Offset?>(null) }
    var focusTrigger by remember { mutableIntStateOf(0) }
    val focusOpacity = remember { Animatable(0f) }

    SideEffect { onSnapshot { views.getValue(main).bitmap } }
    fun focusAt(position: Offset): Boolean {
        val camera = cameras[main] ?: return false
        val view = views.getValue(main)
        val point = view.meteringPointFactory.createPoint(position.x, position.y)
        camera.cameraControl.startFocusAndMetering(FocusMeteringAction.Builder(point).build())
        focus = position
        focusTrigger++
        return true
    }
    Box(Modifier.fillMaxSize().onSizeChanged { frameReady = it.width > 0 && it.height > 0 }) {
        surfaces.getValue(main)()
        Canvas(
            Modifier.fillMaxSize()
                .semantics {
                    contentDescription = description
                    if (focusEnabled && cameras[main] != null) onClick("Lấy nét ở giữa khung ngắm") {
                        val view = views.getValue(main)
                        focusAt(Offset(view.width / 2f, view.height / 2f))
                    }
                }
                .pointerInput(views, main, cameras, focusEnabled) {
                    if (focusEnabled) detectTapGestures { focusAt(it) }
                },
        ) {
            focus?.let {
                drawCircle(Color.White.copy(alpha = .85f * focusOpacity.value), 28.dp.toPx(),
                    it, style = Stroke(1.5.dp.toPx()))
            }
        }
        pip(surfaces[main.other])
    }

    LaunchedEffect(focusTrigger, main) {
        if (focus != null) {
            focusOpacity.snapTo(1f)
            delay(800)
            if (!reduced) focusOpacity.animateTo(0f, tween(150, easing = Motion.easeOut))
            focus = null
        }
    }

    if (frameReady) {
        var streaming by remember(views) { mutableStateOf(false) }
        if (concurrent && !streaming) LaunchedEffect(views) {
            delay(3_500)
            fallback()
        }
        DisposableEffect(views, owner, allowVideo, videoOnly, composedCorner) {
            report(CameraStatus.loading, null)
            val executor = ContextCompat.getMainExecutor(context)
            val future = ProcessCameraProvider.getInstance(context)
            var provider: ProcessCameraProvider? = null
            var disposed = false
            val captures = if (videoOnly) emptyMap() else lenses.associateWith {
                ImageCapture.Builder()
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                    .setResolutionSelector(ResolutionSelector.Builder().setResolutionStrategy(
                        ResolutionStrategy(Size(1280, 960), ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER),
                    ).build())
                    .build()
            }
            val previews = views.mapValues { (_, view) ->
                Preview.Builder().apply {
                    if (composedCorner != null) setResolutionSelector(
                        ResolutionSelector.Builder()
                            .setAspectRatioStrategy(AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY)
                            .build(),
                    )
                }.build().apply { surfaceProvider = view.surfaceProvider }
            }
            val quality = if (composedCorner != null) Quality.HD else Quality.FHD
            val recorder = Recorder.Builder().setQualitySelector(
                QualitySelector.from(quality, FallbackStrategy.lowerQualityOrHigherThan(quality)),
            ).build()
            val video = VideoCapture.Builder(recorder).setMirrorMode(MirrorMode.MIRROR_MODE_ON_FRONT_ONLY).build()
            val videoFacing = main
            var recordingSupported = allowVideo && (!concurrent || composedCorner != null)
            val displays = context.getSystemService(DisplayManager::class.java)
            val rotationListener = object : DisplayManager.DisplayListener {
                override fun onDisplayAdded(displayId: Int) = Unit
                override fun onDisplayRemoved(displayId: Int) = Unit
                override fun onDisplayChanged(displayId: Int) {
                    views.getValue(videoFacing).display?.takeIf { it.displayId == displayId }?.let {
                        captures.values.forEach { capture -> capture.targetRotation = it.rotation }
                        if (canFocus) video.targetRotation = it.rotation
                    }
                }
            }
            displays.registerDisplayListener(rotationListener, Handler(Looper.getMainLooper()))
            fun updateStatus() {
                val error = cameras.values.firstNotNullOfOrNull { it.cameraInfo.cameraState.value?.error }
                streaming = views.values.all { it.previewStreamState.value == PreviewView.StreamState.STREAMING }
                when {
                    error?.code == CameraState.ERROR_CAMERA_DISABLED -> report(CameraStatus.restricted, null)
                    error != null && concurrent && !streaming -> fallback()
                    error != null -> report(CameraStatus.unavailable, null)
                    streaming -> report(
                        CameraStatus.ready,
                        SelfieUseCases(captures, video.takeIf { recordingSupported }, videoFacing, composedCorner),
                    )
                    else -> report(CameraStatus.loading, null)
                }
            }
            val streamObserver = Observer<PreviewView.StreamState> { updateStatus() }
            val stateObserver = Observer<CameraState> { updateStatus() }

            future.addListener({
                if (disposed) return@addListener
                try {
                    val current = future.get()
                    provider = current
                    if (!concurrent && !current.hasCamera(main.selector)) {
                        report(CameraStatus.noCamera, null)
                        return@addListener
                    }
                    val rotation = checkNotNull(views.getValue(main).display).rotation
                    captures.values.forEach { it.targetRotation = rotation }
                    video.targetRotation = rotation
                    fun group(lens: CameraFacing) = UseCaseGroup.Builder()
                        .addUseCase(previews.getValue(lens))
                        .apply {
                            if (!videoOnly) addUseCase(captures.getValue(lens))
                            views.getValue(lens).viewPort?.let(::setViewPort)
                            if (recordingSupported && lens == videoFacing) addUseCase(video)
                        }.build()
                    val pair = if (concurrent) current.availableConcurrentCameraInfos.firstOrNull { infos ->
                        infos.any { it.lensFacing == CameraSelector.LENS_FACING_FRONT } &&
                            infos.any { it.lensFacing == CameraSelector.LENS_FACING_BACK }
                    } else null
                    if (concurrent && pair == null) {
                        fallback()
                        return@addListener
                    }
                    fun bind(): Map<CameraFacing, Camera> {
                        if (pair == null) return mapOf(main to current.bindToLifecycle(owner, main.selector, group(main)))
                        fun selector(lens: CameraFacing): CameraSelector {
                            val facing = if (lens == CameraFacing.front) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
                            return pair.first { it.lensFacing == facing }.cameraSelector
                        }
                        if (composedCorner != null) {
                            val view = views.getValue(main)
                            val shared = group(main)
                            val fraction = PiPSurface.Finder.fraction
                            val x = (1f - fraction - 2 * pipInset / view.width.coerceAtLeast(1)).coerceAtLeast(0f)
                            val y = (1f - fraction - 2 * pipInset / view.height.coerceAtLeast(1)).coerceAtLeast(0f)
                            val inset = CompositionSettings.Builder()
                                .setScale(fraction, fraction)
                                .setOffset(if (composedCorner.isTrailing) x else -x, if (composedCorner.isBottom) -y else y)
                                .build()
                            val result = current.bindToLifecycle(listOf(
                                ConcurrentCamera.SingleCameraConfig(selector(main), shared, CompositionSettings.DEFAULT, owner),
                                ConcurrentCamera.SingleCameraConfig(selector(main.other), shared, inset, owner),
                            ))
                            return mapOf(main to result.cameras.single())
                        }
                        val configs = lenses.map { lens ->
                            ConcurrentCamera.SingleCameraConfig(selector(lens), group(lens), owner)
                        }
                        return current.bindToLifecycle(configs).cameras.associateBy {
                            if (it.cameraInfo.lensFacing == CameraSelector.LENS_FACING_FRONT) CameraFacing.front else CameraFacing.back
                        }
                    }
                    cameras = try {
                        bind()
                    } catch (error: IllegalArgumentException) {
                        if (!recordingSupported || videoOnly) throw error
                        Log.w("SelfieCamera", "Camera combination with video unavailable", error)
                        recordingSupported = false
                        current.unbindAll()
                        bind()
                    }
                    cameras.values.forEach { it.cameraInfo.cameraState.observe(owner, stateObserver) }
                    views.values.forEach { it.previewStreamState.observe(owner, streamObserver) }
                } catch (error: Exception) {
                    Log.w("SelfieCamera", "Could not start camera", error)
                    if (concurrent) fallback() else report(CameraStatus.unavailable, null)
                }
            }, executor)

            onDispose {
                disposed = true
                displays.unregisterDisplayListener(rotationListener)
                views.values.forEach { it.previewStreamState.removeObserver(streamObserver) }
                cameras.values.forEach { it.cameraInfo.cameraState.removeObserver(stateObserver) }
                // CameraX requires unbindAll before switching out of concurrent mode.
                provider?.unbindAll()
                cameras = emptyMap()
            }
        }
    }
}

internal fun ImageCapture.takeSelfie(
    mainExecutor: Executor,
    facing: CameraFacing,
    active: AtomicBoolean,
    onResult: (Result<Bitmap>) -> Unit,
) {
    takePicture(Dispatchers.IO.asExecutor(), object : ImageCapture.OnImageCapturedCallback() {
        override fun onCaptureSuccess(image: ImageProxy) {
            image.use {
                if (!active.get()) return
                val result = runCatching { image.toPortrait(facing == CameraFacing.front) }
                deliver(result)
            }
        }

        override fun onError(exception: ImageCaptureException) = deliver(Result.failure(exception))

        private fun deliver(result: Result<Bitmap>) {
            mainExecutor.execute {
                if (active.get()) onResult(result) else result.getOrNull()?.recycle()
            }
        }
    })
}

private fun ImageProxy.toPortrait(mirror: Boolean): Bitmap {
    val rotation = imageInfo.rotationDegrees
    val sideways = rotation == 90 || rotation == 270
    val crop = cropRect
    val widthUnit = if (sideways) 10 else 7
    val heightUnit = if (sideways) 7 else 10
    val units = minOf(crop.width() / widthUnit, crop.height() / heightUnit)
    check(units > 0)
    val width = units * widthUnit
    val height = units * heightUnit
    val scale = minOf(1f, 160f / units)
    val transform = Matrix().apply {
        postRotate(rotation.toFloat())
        postScale(if (mirror) -scale else scale, scale)
    }
    val source = toBitmap()
    var portrait: Bitmap? = null
    return try {
        val left = crop.left + (crop.width() - width) / 2
        val top = crop.top + (crop.height() - height) / 2
        Bitmap.createBitmap(source, left, top, width, height, transform, true).also { portrait = it }
    } finally {
        if (portrait !== source) source.recycle()
    }
}
