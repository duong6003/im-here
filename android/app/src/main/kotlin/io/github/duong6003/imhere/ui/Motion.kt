package io.github.duong6003.imhere.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Easing
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlin.math.sqrt

internal object Motion {
    val easeInOut = CubicBezierEasing(.42f, 0f, .58f, 1f)
    val easeOut = CubicBezierEasing(0f, 0f, .58f, 1f)
    const val holdMillis = 1_000
    const val lightHapticMillis = 120L
    const val statusDelay = 150L
    const val streakDelayFromStatus = 200L
    const val flameFillDelay = statusDelay + streakDelayFromStatus
    const val firstCheckInPromptDelay = 1_200L

    fun reveal(reduced: Boolean): FiniteAnimationSpec<Float> =
        if (reduced) tween(250, easing = easeInOut) else spring(600, .15f)

    fun <T> spring(millis: Int, bounce: Float = 0f): FiniteAnimationSpec<T> {
        val damping = (1f - bounce * 1.15f).coerceIn(0.45f, Spring.DampingRatioNoBouncy)
        val stiffness = when {
            millis <= 220 -> Spring.StiffnessMedium
            millis <= 380 -> Spring.StiffnessMediumLow
            else -> Spring.StiffnessLow
        }
        return spring(dampingRatio = damping, stiffness = stiffness)
    }

    fun springCurve(bounce: Float, responseRatio: Float = 1f) =
        Easing { springFraction(it, bounce, responseRatio) }
}

// A damped step response with the Swift spring's bounce and a finite keyframe endpoint.
internal fun springFraction(t: Float, bounce: Float, responseRatio: Float = 1f): Float {
    if (t <= 0f || t >= 1f) return t.coerceIn(0f, 1f)
    val omega = 2 * PI * responseRatio
    val damping = 1 - bounce
    fun residual(fraction: Float): Double {
        val time = omega * fraction
        if (bounce == 0f) return exp(-time) * (1 + time)
        val frequency = sqrt(1.0 - damping * damping)
        return exp(-damping * time) * (cos(frequency * time) + damping / frequency * sin(frequency * time))
    }
    return (1 - residual(t) + residual(1f) * t * t).toFloat()
}

@Composable
internal fun Modifier.pressScale(
    interaction: MutableInteractionSource,
    pressedScale: Float = .96f,
    millis: Int = 200,
    reducedAlpha: Float = .8f,
): Modifier {
    val pressed = interaction.collectIsPressedAsState()
    val reduced = LocalReduceMotion.current
    val amount = animateFloatAsState(if (pressed.value) 1f else 0f,
        if (reduced) tween(millis, easing = Motion.easeInOut) else Motion.spring(millis, .15f),
        label = "Nhấn")
    return graphicsLayer {
        scaleX = if (reduced) 1f else 1 + (pressedScale - 1) * amount.value
        scaleY = scaleX
        alpha = if (reduced) 1 + (reducedAlpha - 1) * amount.value else 1f
    }
}

@Composable
internal fun Modifier.motionClick(
    enabled: Boolean = true,
    label: String? = null,
    onClick: () -> Unit,
): Modifier {
    val interaction = remember { MutableInteractionSource() }
    return pressScale(interaction).clickable(interactionSource = interaction, indication = null,
        enabled = enabled, onClickLabel = label, role = Role.Button, onClick = onClick)
}

@Composable
internal fun NumericText(
    text: String,
    style: TextStyle,
    value: Int? = numericValue(text),
    duration: Int = 400,
    bounce: Float = 0f,
    mode: Any? = null,
) {
    val reduced = LocalReduceMotion.current
    val fade = if (reduced) Motion.reveal(true) else Motion.spring<Float>(duration, bounce)
    AnimatedContent(NumberLabel(text, value, mode),
        contentKey = { it.mode ?: it.text },
        transitionSpec = {
            val from = initialState.value
            val to = targetState.value
            val sign = if ((to ?: 0) >= (from ?: 0)) 1 else -1
            val transition = if (!reduced && from != null && to != null && from != to) {
                (fadeIn(fade) + slideInVertically(Motion.spring(duration, bounce)) { it * sign })
                    .togetherWith(fadeOut(fade) + slideOutVertically(Motion.spring(duration, bounce)) { -it * sign })
            } else fadeIn(fade) togetherWith fadeOut(fade)
            transition.using(if (reduced) null else SizeTransform())
        }, label = "Đổi số",
    ) { current ->
        val semantics = if (current.text == text) Modifier else Modifier.semantics { hideFromAccessibility() }
        Text(current.text, semantics, style = style)
    }
}

internal data class HopPose(val y: Float, val scaleX: Float, val scaleY: Float)

internal fun companionHop(millis: Float): HopPose {
    val elapsed = (millis / 720f).coerceIn(0f, 1f)
    val rest = HopPose(0f, 1f, 1f)
    val crouch = HopPose(4f, 1.12f, .86f)
    val apex = HopPose(-18f, .92f, 1.10f)
    val from: HopPose
    val to: HopPose
    val y: Float
    val scale: Float
    when {
        elapsed <= .22f -> {
            from = rest
            to = crouch
            scale = Motion.easeInOut.transform(elapsed / .22f)
            y = scale
        }
        elapsed <= .56f -> {
            from = crouch
            to = apex
            val t = (elapsed - .22f) / .34f
            scale = Motion.easeInOut.transform(t.coerceIn(0f, 1f))
            y = springFraction(t, .35f, 720f * .34f / 280f)
        }
        else -> {
            from = apex
            to = rest
            val t = (elapsed - .56f) / .44f
            scale = springFraction(t, .25f)
            y = springFraction(t, .25f, 720f * .44f / 340f)
        }
    }
    return HopPose(from.y + (to.y - from.y) * y, from.scaleX + (to.scaleX - from.scaleX) * scale,
        from.scaleY + (to.scaleY - from.scaleY) * scale)
}

private data class NumberLabel(val text: String, val value: Int?, val mode: Any?)

internal fun numericValue(text: String): Int? {
    val leading = text.takeWhile { it.isDigit() }
    val value = leading.toIntOrNull() ?: return null
    val minutes = text.drop(leading.length).takeIf { it.startsWith(':') }
        ?.drop(1)?.takeWhile { it.isDigit() }?.toIntOrNull()
    return if (minutes == null) value else value * 60 + minutes
}

@OptIn(ExperimentalSharedTransitionApi::class)
internal class PhotoTransition(
    val shared: SharedTransitionScope,
    val visibility: AnimatedVisibilityScope,
    val cameraKey: Any?,
)

internal val LocalPhotoTransition = staticCompositionLocalOf<PhotoTransition?> { null }

internal object TodayCameraKey

@Composable
@OptIn(ExperimentalSharedTransitionApi::class)
internal fun Modifier.photoBounds(key: Any, shape: Shape): Modifier {
    val transition = LocalPhotoTransition.current ?: return this
    if (LocalReduceMotion.current) return this
    return with(transition.shared) {
        sharedBounds(
            rememberSharedContentState(key), transition.visibility,
            boundsTransform = { _, _ -> Motion.spring(350) },
            clipInOverlayDuringTransition = OverlayClip(shape),
        )
    }
}
