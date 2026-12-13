package io.github.duong6003.imhere

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.abs
import io.github.duong6003.imhere.ui.LocalReduceMotion
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.Motion
import io.github.duong6003.imhere.ui.SkyText
import io.github.duong6003.imhere.ui.skyPill

internal enum class AppTab(val label: String, val icon: Int) {
    Today("Hôm nay", R.drawable.ic_today),
    Friends("Bạn bè", R.drawable.ic_friends),
    History("Lịch sử", R.drawable.ic_history),
    Settings("Cài đặt", R.drawable.ic_settings),
}

@Composable
internal fun TabPages(selected: AppTab, stateHolder: SaveableStateHolder, content: @Composable (AppTab) -> Unit) {
    val reduced = LocalReduceMotion.current
    AnimatedContent(selected, Modifier.fillMaxSize(), transitionSpec = {
        val enter = fadeIn(tween(if (reduced) 100 else 140, easing = Motion.easeOut))
        val exit = fadeOut(tween(if (reduced) 80 else 100, easing = Motion.easeOut))
        (enter togetherWith exit).using(null)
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
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val position = animateFloatAsState(
        selected.ordinal.toFloat(),
        if (reduced) snap() else spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMedium),
        label = "Vị trí vùng chọn tab",
    )
    val sheen = remember(sky.isDark, sky.track) {
        val fill = if (sky.isDark) listOf(Color.White.copy(alpha = .24f), sky.track)
        else listOf(Color.White.copy(alpha = .64f), Color.White.copy(alpha = .26f))
        Brush.verticalGradient(fill)
    }
    val pillBorder = Color.White.copy(alpha = if (sky.isDark) .30f else .58f)
    val density = LocalDensity.current

    BoxWithConstraints(
        modifier.widthIn(max = 360.dp).fillMaxWidth().shadow(6.dp, CircleShape, clip = false)
            .skyPill().padding(4.dp).selectableGroup(),
    ) {
        val slotWidth = maxWidth / AppTab.entries.size
        val slotPx = with(density) { slotWidth.toPx() }
        Box(
            Modifier.matchParentSize(),
        ) {
            val targetIndex = selected.ordinal.toFloat()
            Box(
                Modifier
                    .width(slotWidth)
                    .fillMaxHeight()
                    .graphicsLayer {
                        val index = position.value.coerceIn(0f, AppTab.entries.lastIndex.toFloat())
                        val visualIndex = if (isRtl) AppTab.entries.lastIndex - index else index
                        translationX = visualIndex * slotPx
                        if (!reduced) {
                            val stretch = abs(targetIndex - position.value).coerceIn(0f, 1f)
                            scaleX = 1f + 0.14f * stretch
                            scaleY = 1f - 0.05f * stretch
                        }
                    }
                    .padding(1.dp)
                    .background(sheen, CircleShape)
                    .border(1.dp, pillBorder, CircleShape),
            )
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            AppTab.entries.forEach { tab ->
                val active = selected == tab
                val color = if (active) sky.accentText else sky.ink
                val interaction = remember { MutableInteractionSource() }
                val pressed by interaction.collectIsPressedAsState()
                val scale = animateFloatAsState(
                    if (pressed && !reduced) .90f else 1f,
                    if (reduced) snap() else spring(dampingRatio = 0.80f, stiffness = Spring.StiffnessMediumLow),
                    label = "Nhấn tab",
                )
                val activeBounce = animateFloatAsState(
                    if (active && !reduced) 1.07f else 1f,
                    if (reduced) snap() else spring(dampingRatio = 0.55f, stiffness = Spring.StiffnessMedium),
                    label = "Nảy icon tab",
                )
                Column(
                    Modifier.weight(1f).clip(CircleShape).selectable(active, interactionSource = interaction,
                        indication = null, role = Role.Tab) { onSelect(tab) }
                        .heightIn(min = 54.dp).padding(horizontal = 2.dp, vertical = 5.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
                ) {
                    Icon(painterResource(tab.icon), null, Modifier.size(23.dp).graphicsLayer {
                        val s = scale.value * activeBounce.value
                        scaleX = s
                        scaleY = s
                    }, tint = if (active) sky.accent else color)
                    Text(tab.label, color = color,
                        style = SkyText.roundedFootnote.copy(fontSize = 11.sp, lineHeight = 14.sp), maxLines = 1)
                }
            }
        }
    }
}
