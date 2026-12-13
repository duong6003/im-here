package io.github.duong6003.imhere.ui

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.kyant.backdrop.Backdrop
import io.github.duong6003.imhere.core.StreakFlameState

internal val LocalSkyBackdrop = staticCompositionLocalOf<Backdrop> { error("Missing sky backdrop") }
internal val LocalStaticGlass = staticCompositionLocalOf { false }
internal val LocalFloatingTabSpace = staticCompositionLocalOf { 0.dp }
internal val LocalMediaRevision = staticCompositionLocalOf { Any() to 0 }

@Composable
internal fun Modifier.skyCard(radius: Dp = 24.dp): Modifier {
    val sky = LocalSky.current
    val rim = remember(sky.isDark) {
        Brush.verticalGradient(
            listOf(
                Color.White.copy(alpha = if (sky.isDark) .24f else .60f),
                Color.White.copy(alpha = if (sky.isDark) .06f else .14f),
            ),
        )
    }
    return glassCard(LocalSkyBackdrop.current, radius)
        .border(1.dp, rim, RoundedCornerShape(radius))
}

@Composable
internal fun Modifier.skyPill(): Modifier {
    val sky = LocalSky.current
    val rim = remember(sky.isDark) {
        Brush.verticalGradient(
            listOf(
                Color.White.copy(alpha = if (sky.isDark) .28f else .68f),
                Color.White.copy(alpha = if (sky.isDark) .08f else .18f),
            ),
        )
    }
    return glassPill(LocalSkyBackdrop.current)
        .border(1.dp, rim, CircleShape)
}

@Composable
internal fun GlassAction(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    primary: Boolean = false,
    enabled: Boolean = true,
    icon: Int? = null,
    iconOnly: Boolean = false,
    loading: Boolean = false,
    accessibilityAction: String? = null,
) {
    val sky = LocalSky.current
    val color = if (primary) sky.inkInverse else sky.ink
    Row(
        modifier.motionClick(enabled, label = accessibilityAction, onClick = onClick).defaultMinSize(minWidth = 48.dp, minHeight = 48.dp).clip(CircleShape)
            .then(if (primary) Modifier.background(sky.ink) else Modifier.skyPill())

            .padding(horizontal = if (iconOnly) 12.dp else 18.dp, vertical = 7.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (loading) androidx.compose.material3.CircularProgressIndicator(
            Modifier.size(18.dp), color = color, strokeWidth = 2.dp,
        ) else if (icon != null) Icon(painterResource(icon), if (iconOnly) label else null, Modifier.size(24.dp), tint = color)
        if (!iconOnly) Text(label, color = color, style = SkyText.subheadline,
            fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
    }
}

@Composable
internal fun StreakPill(streak: Int, flame: StreakFlameState, bounce: Boolean = false, best: Int = 0) {
    val sky = LocalSky.current
    val current = if (streak > 0) "$streak ngày" else "Chưa có streak"
    val title = if (best > 0) "$current · Kỷ lục $best" else current
    val label = buildString {
        append(if (streak > 0) "Chuỗi $streak ngày liên tiếp" else current)
        if (flame is StreakFlameState.Half) {
            val day = if (flame.isToday) "hôm nay" else "ngày làm gần nhất"
            append(", $day ${flame.status.label}")
        }
        if (best > 0) append(", kỷ lục $best ngày")
    }
    Row(
        Modifier.skyPill().clearAndSetSemantics { contentDescription = label }
            .padding(horizontal = 12.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val reduced = LocalReduceMotion.current
        val lift = remember { Animatable(0f) }
        LaunchedEffect(bounce, reduced) {
            lift.snapTo(0f)
            if (bounce && !reduced) {
                lift.animateTo(-5f, tween(150, easing = Motion.easeOut))
                lift.animateTo(0f, Motion.spring(350, .3f))
            }
        }
        val fraction = when (flame) {
            StreakFlameState.Empty -> 0f
            is StreakFlameState.Half -> .48f
            StreakFlameState.Full -> 1f
        }
        if (reduced) {
            Crossfade(fraction, animationSpec = Motion.reveal(true), label = "Đổi lửa") { fill ->
                Flame(if (fill == 0f) sky.inkSecondary else sky.accent) { fill }
            }
        } else {
            val fill = animateFloatAsState(fraction, Motion.spring(
                if (flame == StreakFlameState.Full) 550 else 500,
                if (flame == StreakFlameState.Full) .22f else .2f,
            ), label = "Mực lửa")
            Flame(if (flame == StreakFlameState.Empty) sky.inkSecondary else sky.accent,
                Modifier.graphicsLayer { translationY = lift.value.dp.toPx() }) { fill.value }
        }
        NumericText(title,
            SkyText.roundedFootnote, value = streak, duration = if (best > 0) 400 else 500, bounce = if (best > 0) 0f else .2f)
    }
}

@Composable
private fun Flame(color: Color, modifier: Modifier = Modifier, fill: () -> Float) {
    val height = with(LocalDensity.current) { 15.sp.toDp().coerceAtMost(22.dp) }
    Box(modifier.size(height * (13f / 15f), height).drawWithCache {
        val stroke = size.height * .09f
        val inset = stroke / 2
        val w = size.width - stroke
        val h = size.height - stroke
        val outer = Path().apply {
            moveTo(w * .36f, 0f)
            cubicTo(w * .75f, h * .12f, w, h * .4f, w, h * .62f)
            cubicTo(w, h * .88f, w * .77f, h, w * .5f, h)
            cubicTo(w * .22f, h, 0f, h * .86f, 0f, h * .64f)
            cubicTo(0f, h * .46f, w * .16f, h * .29f, w * .22f, h * .22f)
            cubicTo(w * .29f, h * .43f, w * .53f, h * .27f, w * .36f, 0f)
            close()
            translate(Offset(inset, inset))
        }
        onDrawBehind {
            val fraction = fill().coerceIn(0f, 1f)
            if (fraction > 0f) {
                clipRect(top = inset + h * (1f - fraction)) { drawPath(outer, color) }
            }
            drawPath(outer, color, style = Stroke(stroke, join = StrokeJoin.Round))
        }
    })
}

@Composable
internal fun ProgressRing(
    progress: Float,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val sky = LocalSky.current
    val drawProgress = animateFloatAsState(progress,
        if (LocalReduceMotion.current) snap() else Motion.spring(400), label = "Tiến độ")
    Box(modifier, contentAlignment = Alignment.Center) {
        Canvas(Modifier.matchParentSize()) {
            val width = 6.dp.toPx()
            val radius = (size.minDimension - width) / 2
            drawCircle(sky.track, radius, style = Stroke(width))
            if (drawProgress.value > 0f) {
                drawArc(sky.accent, -90f, drawProgress.value.coerceAtMost(1f) * 360f, false,
                    Offset(width / 2, width / 2), Size(size.width - width, size.height - width),
                    style = Stroke(width, cap = StrokeCap.Round))
            }
        }
        content()
    }
}

internal fun Modifier.dashedFrame(color: Color, radius: Dp, width: Dp = 2.dp) = drawWithCache {
    val inset = width.toPx() / 2
    val corner = radius.toPx() - inset
    val stroke = Stroke(width.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx())))
    onDrawBehind {
        drawRoundRect(color, Offset(inset, inset), Size(size.width - inset * 2, size.height - inset * 2),
            CornerRadius(corner), style = stroke)
    }
}

internal fun Modifier.holdBorder(color: Color, radius: Dp, opacity: () -> Float, width: () -> Float, progress: () -> Float) = drawWithCache {
    val inset = 3.5.dp.toPx()
    val path = Path().apply {
        addRoundRect(RoundRect(inset, inset, size.width - inset, size.height - inset, CornerRadius(radius.toPx() - inset)))
    }
    val measure = PathMeasure().apply { setPath(path, true) }
    val segment = Path()
    onDrawWithContent {
        drawContent()
        val fraction = progress().coerceIn(0f, 1f)
        if (fraction > 0f) {
            segment.reset()
            measure.getSegment(0f, measure.length * fraction, segment)
            drawPath(segment, color.copy(alpha = opacity()), style = Stroke(width().dp.toPx(), cap = StrokeCap.Round))
        }
    }
}
