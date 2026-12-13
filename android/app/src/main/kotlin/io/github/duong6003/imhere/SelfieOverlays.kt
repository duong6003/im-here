package io.github.duong6003.imhere

import androidx.compose.animation.ContentTransform
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import io.github.duong6003.imhere.core.CameraFacing
import io.github.duong6003.imhere.ui.GlassAction
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.Motion
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkyText
import io.github.duong6003.imhere.ui.skyPill

@Composable
internal fun SequentialDualPiPBadge(primary: CameraFacing) {
    Column(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = .52f)).padding(6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
    ) {
        val pipIcon = if (primary == CameraFacing.front) R.drawable.ic_camera_back else R.drawable.ic_camera_front
        Icon(painterResource(pipIcon), null, Modifier.size(20.dp), tint = Sky.onPhoto)
        Text(
            if (primary == CameraFacing.front) "Cam sau" else "Cam trước",
            Modifier.semantics { hideFromAccessibility() },
            color = Sky.onPhoto,
            style = SkyText.caption,
            fontWeight = FontWeight.SemiBold,
        )
        Text(
            "Chụp sau",
            Modifier.semantics { hideFromAccessibility() },
            color = Sky.onPhoto.copy(alpha = .78f),
            style = SkyText.caption,
        )
    }
}

@Composable
internal fun LocketCaptionPill(
    caption: String,
    onCaptionChange: (String) -> Unit,
    enabled: Boolean,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(18.dp)
    Box(
        modifier
            .clip(shape)
            .background(Color.Black.copy(alpha = .56f), shape)
            .border(1.dp, Color.White.copy(alpha = .24f), shape)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        BasicTextField(
            value = caption,
            onValueChange = { if (it.length <= 500) onCaptionChange(it) },
            enabled = enabled,
            maxLines = 3,
            textStyle = SkyText.roundedSubheadline.copy(color = Sky.onPhoto, textAlign = TextAlign.Center),
            cursorBrush = SolidColor(Sky.onPhoto),
            decorationBox = { innerTextField ->
                if (caption.isEmpty()) {
                    Text(
                        "Thêm ghi chú…",
                        color = Sky.onPhoto.copy(alpha = .72f),
                        style = SkyText.roundedSubheadline,
                        textAlign = TextAlign.Center,
                    )
                }
                innerTextField()
            },
        )
    }
}

@Composable
internal fun CameraStatusPill(label: String, modifier: Modifier) {
    Text(
        label,
        modifier.padding(top = 14.dp, start = 14.dp, end = 14.dp)
            .background(Color.Black.copy(alpha = .65f), CircleShape)
            .padding(horizontal = 10.dp, vertical = 6.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        color = Color.White,
        style = SkyText.caption,
        textAlign = TextAlign.Center,
    )
}

internal fun reviewFade(reduced: Boolean): ContentTransform {
    val timing = if (reduced) tween<Float>(200, easing = Motion.easeInOut) else Motion.spring(250)
    return fadeIn(timing) togetherWith fadeOut(timing)
}

@Composable
internal fun CameraMessage(title: String, message: String, privacyNote: Boolean = false) {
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
        if (privacyNote) Text(
            "Ảnh chỉ lưu trên máy, không tải lên mạng",
            Modifier.skyPill().padding(horizontal = 10.dp, vertical = 6.dp),
            style = SkyText.caption,
            color = sky.inkSecondary,
            textAlign = TextAlign.Center,
        )
    }
}

@Composable
private fun CameraNoticeIcon(color: Color) {
    Canvas(Modifier.size(23.dp)) {
        val line = 1.6.dp.toPx()
        val width = size.width
        drawRoundRect(
            color,
            Offset(line, width * .24f),
            Size(width - line * 2, width * .64f),
            CornerRadius(4.dp.toPx()),
            style = Stroke(line),
        )
        drawCircle(color, width * .18f, Offset(center.x, width * .56f), style = Stroke(line))
        drawLine(color, Offset(width * .37f, width * .13f), Offset(width * .63f, width * .13f), line)
    }
}

@Composable
internal fun ReviewButtons(
    largeText: Boolean,
    saving: Boolean,
    active: Boolean,
    video: Boolean,
    onRetake: () -> Unit,
    onUse: () -> Unit,
) {
    val label = if (saving) "Đang lưu…" else if (video) "Dùng video" else "Dùng ảnh"
    val use: @Composable (Modifier) -> Unit = { modifier ->
        GlassAction(
            label,
            onUse,
            modifier.heightIn(min = 52.dp),
            primary = true,
            enabled = active && !saving,
            icon = R.drawable.ic_check,
            loading = saving,
        )
    }
    val retake: @Composable (Modifier) -> Unit = { modifier ->
        GlassAction(
            "Chụp lại",
            onRetake,
            modifier.heightIn(min = 52.dp),
            enabled = active && !saving,
            icon = R.drawable.ic_refresh,
        )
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
