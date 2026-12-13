package io.github.duong6003.imhere

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.duong6003.imhere.core.PiPCorner
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkyText

@Composable
internal fun PhotoLabel(title: String, modifier: Modifier = Modifier, subtitle: String? = null, endTime: String? = null) {
    val scrim = remember { Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.85f))) }
    Column(
        modifier.fillMaxWidth().background(scrim)
            .padding(start = 18.dp, end = 18.dp, top = 22.dp, bottom = 16.dp),
    ) {
        if (endTime == null) Text(title, color = Color.White, style = SkyText.roundedSubheadline)
        else TimeRange(title, endTime, SkyText.roundedSubheadline)
        if (subtitle != null) Text(subtitle, color = Color.White, style = SkyText.footnote)
    }
}

@Composable
internal fun TimeRange(start: String, end: String, style: TextStyle) {
    Row(
        Modifier.clearAndSetSemantics { contentDescription = "Từ $start đến $end" },
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(start, color = Sky.onPhoto, style = style)
        Icon(painterResource(R.drawable.ic_arrow_forward), null, Modifier.size(15.dp), tint = Sky.onPhotoSecondary)
        Text(end, color = Sky.onPhoto, style = style)
    }
}

@Composable
internal fun ViewfinderCorners(color: Color, inset: Dp = 22.dp, stroke: Dp = 3.dp, omitted: PiPCorner? = null) {
    Canvas(Modifier.fillMaxSize().padding(inset)) {
        val length = 22.dp.toPx().coerceAtMost(size.minDimension / 4)
        val width = stroke.toPx()
        for (horizontal in 0..1) {
            for (vertical in 0..1) {
                if (omitted != null && omitted.isTrailing == (horizontal == 1) && omitted.isBottom == (vertical == 1)) continue
                val x = size.width * horizontal
                val y = size.height * vertical
                drawLine(color, Offset(x, y), Offset(x + length * (1 - 2 * horizontal), y), width, StrokeCap.Round)
                drawLine(color, Offset(x, y), Offset(x, y + length * (1 - 2 * vertical)), width, StrokeCap.Round)
            }
        }
    }
}
