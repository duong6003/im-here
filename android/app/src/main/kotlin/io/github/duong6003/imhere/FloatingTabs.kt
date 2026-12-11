package io.github.duong6003.imhere

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.SaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.duong6003.imhere.ui.LocalReduceMotion
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.Motion
import io.github.duong6003.imhere.ui.SkyText
import io.github.duong6003.imhere.ui.skyPill

internal enum class AppTab(val label: String, val icon: Int) {
    Today("Hôm nay", R.drawable.ic_today),
    History("Lịch sử", R.drawable.ic_history),
    Settings("Cài đặt", R.drawable.ic_settings),
}

@Composable
internal fun TabPages(selected: AppTab, stateHolder: SaveableStateHolder, content: @Composable (AppTab) -> Unit) {
    val reduced = LocalReduceMotion.current
    val trailing = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    AnimatedContent(selected, Modifier.fillMaxSize(), transitionSpec = {
        val direction = if (targetState.ordinal > initialState.ordinal) trailing else -trailing
        val enter = fadeIn(tween(if (reduced) 160 else 240, easing = Motion.easeOut))
        val exit = fadeOut(tween(if (reduced) 140 else 180, easing = Motion.easeOut))
        if (reduced) (enter togetherWith exit).using(null)
        else ((enter + slideInHorizontally(tween(290, easing = Motion.easeOut)) { direction * (it / 16) }) togetherWith
            (exit + slideOutHorizontally(tween(240, easing = Motion.easeOut)) { -direction * (it / 24) })).using(null)
    }, label = "Chuyển tab") { page ->
        val semantics = if (page == selected) Modifier else Modifier.semantics { hideFromAccessibility() }
        Box(Modifier.fillMaxSize().then(semantics)) {
            stateHolder.SaveableStateProvider(page.name) { content(page) }
        }
    }
}

@Composable
internal fun FloatingTabs(selected: AppTab, onSelect: (AppTab) -> Unit, modifier: Modifier) {
    val sky = LocalSky.current
    val reduced = LocalReduceMotion.current
    val position = animateFloatAsState(selected.ordinal.toFloat(),
        if (reduced) snap() else Motion.spring(420, .12f), label = "Vị trí vùng chọn tab")
    val fill = if (sky.isDark) listOf(Color.White.copy(alpha = .24f), sky.track)
    else listOf(Color.White.copy(alpha = .64f), Color.White.copy(alpha = .26f))
    val sheen = remember(fill) { Brush.verticalGradient(fill) }

    Box(modifier.widthIn(max = 318.dp).fillMaxWidth().shadow(6.dp, CircleShape, clip = false)
        .skyPill().padding(4.dp).selectableGroup()) {
        Canvas(Modifier.matchParentSize()) {
            val slot = size.width / AppTab.entries.size
            val index = position.value.coerceIn(0f, AppTab.entries.lastIndex.toFloat())
            val visualIndex = if (layoutDirection == LayoutDirection.Rtl) AppTab.entries.lastIndex - index else index
            val edge = 1.dp.toPx()
            val origin = Offset(visualIndex * slot + edge, edge)
            val pill = Size(slot - edge * 2, size.height - edge * 2)
            val radius = CornerRadius(pill.height / 2)
            drawRoundRect(sheen, origin, pill, radius)
            drawRoundRect(Color.White.copy(alpha = if (sky.isDark) .30f else .58f), origin, pill, radius,
                style = Stroke(edge))
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            AppTab.entries.forEach { tab ->
                val active = selected == tab
                val color = if (active) sky.accentText else sky.ink
                val interaction = remember { MutableInteractionSource() }
                val pressed by interaction.collectIsPressedAsState()
                val scale = animateFloatAsState(if (pressed && !reduced) .88f else 1f,
                    if (reduced) snap() else Motion.spring(270, .15f), label = "Nhấn tab")
                Column(
                    Modifier.weight(1f).clip(CircleShape).selectable(active, interactionSource = interaction,
                        indication = null, role = Role.Tab) { onSelect(tab) }
                        .heightIn(min = 54.dp).padding(horizontal = 2.dp, vertical = 5.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
                ) {
                    Icon(painterResource(tab.icon), null, Modifier.size(23.dp).graphicsLayer {
                        scaleX = scale.value
                        scaleY = scale.value
                    }, tint = if (active) sky.accent else color)
                    Text(tab.label, color = color,
                        style = SkyText.roundedFootnote.copy(fontSize = 11.sp, lineHeight = 14.sp), maxLines = 1)
                }
            }
        }
    }
}
