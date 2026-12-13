package io.github.duong6003.imhere.ui

import android.graphics.Bitmap
import android.graphics.Paint
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.graphics.createBitmap
import java.time.LocalTime
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlin.math.sin

/** Full sky with the iOS mode transition. Place behind content in a Box. */
@Composable
fun SkyBackground(
    mode: Sky.Mode = Sky.Mode.Auto,
    modifier: Modifier = Modifier,
    streak: Int = 0,
    showsCelestialShowcase: Boolean = false,
    paused: Boolean = LocalAmbientPaused.current,
    time: LocalTime = LocalTime.now(),
) {
    Crossfade(
        targetState = mode,
        modifier = modifier,
        animationSpec = if (LocalReduceMotion.current) snap() else tween(800, easing = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)),
        label = "Bầu trời",
    ) { activeMode ->
        SkyBackground(rememberSky(activeMode, time), Modifier.fillMaxSize(), streak, showsCelestialShowcase, paused)
    }
}

/** Use the same snapshot for the background and foreground theme. Static frames retain all resting details. */
@Composable
fun SkyBackground(
    snapshot: SkySnapshot,
    modifier: Modifier = Modifier,
    streak: Int = 0,
    showsCelestialShowcase: Boolean = false,
    paused: Boolean = rememberVisualMotionPaused(),
) {
    val phase = remember(paused) { mutableDoubleStateOf(0.0) }
    if (!paused) {
        LaunchedEffect(phase) {
            val start = withFrameNanos { it }
            var lastFrame = -1L
            while (true) {
                val frame = withFrameNanos { (it - start) * 30 / 1_000_000_000 }
                if (frame != lastFrame) {
                    lastFrame = frame
                    phase.doubleValue = frame / 30.0
                }
            }
        }
    }
    Box(modifier.fillMaxSize().drawWithCache {
        val mesh = SkyMesh(snapshot.colors)
        val cachedMesh = if (size.width >= 2f && size.height >= 2f) {
            val w = (size.width / 2f).roundToInt().coerceAtLeast(2)
            val h = (size.height / 2f).roundToInt().coerceAtLeast(2)
            val bmp = createBitmap(w, h)
            CanvasDrawScope().draw(Density(1f), LayoutDirection.Ltr, Canvas(bmp.asImageBitmap()), Size(w.toFloat(), h.toFloat())) {
                mesh.draw(this, null)
            }
            bmp.asImageBitmap()
        } else null
        val atmosphere = SkyAtmosphere(snapshot.sky, snapshot.hour, streak, showsCelestialShowcase, size, this)
        onDrawBehind {
            val elapsed = phase.doubleValue
            if (cachedMesh != null) {
                drawImage(
                    cachedMesh,
                    dstSize = androidx.compose.ui.unit.IntSize(size.width.roundToInt(), size.height.roundToInt()),
                )
            } else {
                mesh.draw(this, null)
            }
            if (size.minDimension > 0) atmosphere.draw(this, elapsed, paused)
        }
    })
}

private const val MeshSteps = 16
private const val MeshStride = MeshSteps + 1

// A tinted white bitmap lets Canvas interpolate the vertex colors on API 26–28 as well.
private val meshTexture by lazy {
    Bitmap.createBitmap(intArrayOf(-1, -1, -1, -1), 2, 2, Bitmap.Config.ARGB_8888)
}

/** One small frame shared by every size of the launcher widget. */
internal fun widgetSkyBitmap(snapshot: SkySnapshot, streak: Int): Bitmap {
    val width = 224
    val height = 160
    val bitmap = createBitmap(width, height)
    val density = Density(1f)
    val size = Size(width.toFloat(), height.toFloat())
    val mesh = SkyMesh(snapshot.colors)
    val atmosphere = SkyAtmosphere(snapshot.sky, snapshot.hour, streak, true, size, density)
    CanvasDrawScope().draw(density, LayoutDirection.Ltr, Canvas(bitmap.asImageBitmap()), size) {
        mesh.draw(this, null)
        atmosphere.draw(this, 0.0, paused = true)
    }
    return bitmap
}

private class SkyMesh(colors: List<Color>) {
    private val vertices = FloatArray(MeshStride * MeshStride * 2)
    private val vertexColors = IntArray(MeshStride * MeshStride) { index ->
        val u = (index % MeshStride).toFloat() / MeshSteps
        val v = (index / MeshStride).toFloat() / MeshSteps
        android.graphics.Color.rgb(
            meshChannel(colors, u, v) { it.red },
            meshChannel(colors, u, v) { it.green },
            meshChannel(colors, u, v) { it.blue },
        )
    }
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private var lastPhase = Double.NaN

    fun draw(scope: DrawScope, elapsed: Double?) = with(scope) {
        val phase = elapsed ?: -1.0
        if (phase != lastPhase) {
            lastPhase = phase
            val dx = if (elapsed == null) 0f else (sin(elapsed * 0.28) * 0.035).toFloat()
            val dy = if (elapsed == null) 0f else (cos(elapsed * 0.22) * 0.025).toFloat()
            for (row in 0..MeshSteps) {
                val v = row.toFloat() / MeshSteps
                for (column in 0..MeshSteps) {
                    val u = column.toFloat() / MeshSteps
                    val i = (row * MeshStride + column) * 2
                    // Quadratic surface through the control points in iOS SkyMesh.
                    val xShift = quadratic(0f, 0.12f + dx, -0.05f, v)
                    val yShift = quadratic(-0.08f, -0.12f + dy, -0.04f, u)
                    vertices[i] = quadratic(0f, 0.5f + xShift, 1f, u) * size.width
                    vertices[i + 1] = quadratic(0f, 0.5f + yShift, 1f, v) * size.height
                }
            }
        }
        drawContext.canvas.nativeCanvas.drawBitmapMesh(
            meshTexture, MeshSteps, MeshSteps, vertices, 0, vertexColors, 0, paint,
        )
    }
}

private fun quadratic(start: Float, middle: Float, end: Float, t: Float): Float =
    start * (1f - t) * (1f - 2f * t) + middle * 4f * t * (1f - t) + end * t * (2f * t - 1f)

private inline fun meshChannel(colors: List<Color>, u: Float, v: Float, channel: (Color) -> Float): Int {
    val top = meshColorCurve(channel(colors[0]), channel(colors[1]), channel(colors[2]), u)
    val center = meshColorCurve(channel(colors[3]), channel(colors[4]), channel(colors[5]), u)
    val bottom = meshColorCurve(channel(colors[6]), channel(colors[7]), channel(colors[8]), u)
    return (255 * meshColorCurve(top, center, bottom, v)).roundToInt().coerceIn(0, 255)
}

// Hermite interpolation with a monotone slope keeps colors in range across each row and column.
private fun meshColorCurve(start: Float, middle: Float, end: Float, t: Float): Float {
    val leftSlope = middle - start
    val rightSlope = end - middle
    val centerSlope = if (leftSlope * rightSlope <= 0f) 0f else 2f * leftSlope * rightSlope / (leftSlope + rightSlope)
    val leftHalf = t <= 0.5f
    val fraction = if (leftHalf) t * 2f else t * 2f - 1f
    val from = if (leftHalf) start else middle
    val to = if (leftHalf) middle else end
    val slopeFrom = if (leftHalf) leftSlope else centerSlope
    val slopeTo = if (leftHalf) centerSlope else rightSlope
    val inverse = 1f - fraction
    return from + (to - from) * fraction * fraction * (3f - 2f * fraction) +
        slopeFrom * fraction * inverse * inverse - slopeTo * fraction * fraction * inverse
}
