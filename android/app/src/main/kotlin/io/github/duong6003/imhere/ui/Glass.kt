package io.github.duong6003.imhere.ui

import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.Backdrop
import com.kyant.backdrop.drawBackdrop
import com.kyant.backdrop.drawPlainBackdrop
import com.kyant.backdrop.effects.blur
import com.kyant.backdrop.effects.vibrancy

/** Pass a [Backdrop] recorded on a sibling behind the card with Kyant's layerBackdrop. */
@Composable
fun Modifier.glassCard(
    backdrop: Backdrop,
    cornerRadius: Dp,
    sky: Sky = LocalSky.current,
    enabled: Boolean = true,
): Modifier = if (enabled) glass(backdrop, RoundedCornerShape(cornerRadius), sky) else this

/** The caller supplies sizing, semantics and any click interaction. */
@Composable
fun Modifier.glassPill(
    backdrop: Backdrop,
    sky: Sky = LocalSky.current,
): Modifier = glass(backdrop, CircleShape, sky)

@Composable
private fun Modifier.glass(backdrop: Backdrop, shape: Shape, sky: Sky): Modifier {
    val tint = Color.White.copy(alpha = if (sky.isDark) Sky.GlassDarkAlpha else Sky.GlassLightAlpha)
    if (LocalInspectionMode.current || LocalStaticGlass.current) return background(tint, shape)

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        return drawBackdrop(
            backdrop = backdrop,
            shape = { shape },
            effects = {
                vibrancy()
                blur(10.dp.toPx())
            },
            shadow = null,
            onDrawSurface = { drawRect(tint) },
        )
    }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        return drawPlainBackdrop(
            backdrop = backdrop,
            shape = { shape },
            effects = { blur(10.dp.toPx()) },
            onDrawSurface = { drawRect(tint) },
        )
    }

    // API 26–30: fast tinted frosted surface without multi-pass drawLayer overdraw.
    return background(tint, shape)
}
