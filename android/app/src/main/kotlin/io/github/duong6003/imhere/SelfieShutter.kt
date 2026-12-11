package io.github.duong6003.imhere

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.AwaitPointerEventScope
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import io.github.duong6003.imhere.ui.LocalReduceMotion
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.Motion
import io.github.duong6003.imhere.ui.Sky

@Composable
internal fun SelfieShutter(
    canCapture: Boolean,
    busy: Boolean,
    recording: Boolean,
    dual: Boolean,
    recordsDualVideo: Boolean,
    includesAudio: Boolean,
    elapsedMs: () -> Long,
    onTap: () -> Unit,
    onStart: (handsFree: Boolean) -> Boolean,
    onStop: () -> Unit,
) {
    val sky = LocalSky.current
    val reduced = LocalReduceMotion.current
    val tap by rememberUpdatedState(onTap)
    val start by rememberUpdatedState(onStart)
    val stop by rememberUpdatedState(onStop)
    val enabled by rememberUpdatedState(canCapture)
    val recordingNow by rememberUpdatedState(recording)
    var pressed by remember { mutableStateOf(false) }
    val shape by animateFloatAsState(
        if (recording) 1f else 0f, if (reduced) snap() else Motion.spring(250, .15f), label = "Hình nút chụp",
    )
    val press by animateFloatAsState(
        if (pressed && !reduced) .9f else 1f, if (reduced) snap() else tween(150), label = "Nhấn nút chụp",
    )
    val label = if (recording) "Dừng quay video" else if (dual) "Chụp ảnh cả hai camera" else "Chụp ảnh"
    fun activate(): Boolean {
        if (recordingNow) stop() else if (enabled) tap() else return false
        return true
    }
    Box(
        Modifier.size(88.dp).alpha(if (canCapture || recording) 1f else .45f)
            .semantics {
                role = Role.Button
                contentDescription = label
                if (canCapture || recording) onClick { activate() } else disabled()
                if (canCapture) {
                    val camera = when {
                        recordsDualVideo -> " cả hai camera"
                        dual -> " camera trước"
                        else -> ""
                    }
                    val sound = if (includesAudio) "có tiếng" else "không tiếng"
                    customActions = listOf(CustomAccessibilityAction("Quay video$camera $sound tối đa 5 giây") { start(true) })
                }
            }
            .onKeyEvent { event ->
                if (event.key != Key.Enter && event.key != Key.DirectionCenter && event.key != Key.Spacebar) return@onKeyEvent false
                event.type != KeyEventType.KeyUp || activate()
            }
            .focusable(canCapture || recording)
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    if (!enabled && !recordingNow) return@awaitEachGesture
                    down.consume()
                    pressed = true
                    var holding = false
                    try {
                        val slop = 32.dp.toPx()
                        if (recordingNow) {
                            if (untilRelease(down, slop)) activate()
                        } else {
                            val released = withTimeoutOrNull(VIDEO_HOLD_MS) { untilRelease(down, slop) }
                            if (released == true) tap()
                            if (released == null) {
                                holding = start(false)
                                if (holding) untilRelease(down, Float.POSITIVE_INFINITY)
                            }
                        }
                    } finally {
                        pressed = false
                        if (holding) stop()
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.matchParentSize()) {
            val morph = shape.coerceIn(0f, 1f)
            val radius = (38f + if (reduced) 0f else 6f * morph).dp.toPx()
            val stroke = if (recording) 5.dp.toPx() else 4.dp.toPx()
            val rim = if (sky.isDark) Color.White.copy(alpha = .35f) else sky.ink.copy(alpha = .28f)
            drawCircle(sky.surface, radius)
            drawCircle(if (recording) sky.track else rim, radius - stroke / 2, style = Stroke(stroke))
            if (recording) {
                val diameter = 2 * radius - stroke
                drawArc(sky.accent, -90f, 360f * (elapsedMs().toFloat() / VIDEO_MAX_MS).coerceIn(0f, 1f),
                    useCenter = false, topLeft = center - Offset(diameter / 2, diameter / 2),
                    size = Size(diameter, diameter), style = Stroke(stroke, cap = StrokeCap.Round))
            }
            if (!busy) {
                val core = (62f * press + (28f - 62f * press) * morph).dp.toPx()
                val rounding = (core / 2) * (1 - morph) + 8.dp.toPx() * morph
                drawRoundRect(if (recording) sky.accent else Sky.onPhoto, center - Offset(core / 2, core / 2),
                    Size(core, core), CornerRadius(rounding))
            }
        }
        if (busy) CircularProgressIndicator(Modifier.size(36.dp))
    }
}

private suspend fun AwaitPointerEventScope.untilRelease(down: PointerInputChange, slop: Float): Boolean {
    while (true) {
        val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: return false
        if (change.isConsumed || (change.position - down.position).getDistance() > slop) return false
        change.consume()
        if (!change.pressed) return true
    }
}
