package io.github.duong6003.imhere

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.EnterExitState
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.snap
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.zIndex
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.duong6003.imhere.core.AttendanceData
import io.github.duong6003.imhere.core.CheckIn
import io.github.duong6003.imhere.core.DayKey
import io.github.duong6003.imhere.core.DayText
import io.github.duong6003.imhere.core.HalfDayStatus
import io.github.duong6003.imhere.core.PhotoKind
import io.github.duong6003.imhere.core.PiPCorner
import io.github.duong6003.imhere.core.StreakFlameState
import io.github.duong6003.imhere.core.StreakRules
import io.github.duong6003.imhere.core.TodayState
import io.github.duong6003.imhere.core.date
import io.github.duong6003.imhere.core.dayKey
import io.github.duong6003.imhere.ui.Companion
import io.github.duong6003.imhere.ui.CompanionMood
import io.github.duong6003.imhere.ui.CompanionView
import io.github.duong6003.imhere.ui.GlassAction
import io.github.duong6003.imhere.ui.HalfDayBadge
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.LocalAmbientPaused
import io.github.duong6003.imhere.ui.LocalPhotoTransition
import io.github.duong6003.imhere.ui.LocalReduceMotion
import io.github.duong6003.imhere.ui.Motion
import io.github.duong6003.imhere.ui.NumericText
import io.github.duong6003.imhere.ui.TodayCameraKey
import io.github.duong6003.imhere.ui.motionClick
import io.github.duong6003.imhere.ui.photoAccessibilityDetails
import io.github.duong6003.imhere.ui.photoBounds
import io.github.duong6003.imhere.ui.ProgressRing
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkyText
import io.github.duong6003.imhere.ui.StreakPill
import io.github.duong6003.imhere.ui.dashedFrame
import io.github.duong6003.imhere.ui.holdBorder
import io.github.duong6003.imhere.ui.skyCard
import io.github.duong6003.imhere.ui.skyPill
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.coroutineScope

internal const val selfieRatio = 7f / 10f
internal val selfieShape = RoundedCornerShape(32.dp)

@Composable
private fun minuteClock(): Instant {
    var now by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(Unit) {
        while (true) {
            now = Instant.now()
            delay(60_000L - Math.floorMod(now.toEpochMilli(), 60_000L))
        }
    }
    return now
}

@Composable
internal fun TodayScreen(
    snapshot: AttendanceData,
    zone: ZoneId,
    photoFile: (String) -> File?,
    companion: Companion,
    captureFeedback: CaptureFeedback?,
    captureTransitioning: Boolean,
    captureInFlight: Boolean,
    enabled: Boolean,
    onCaptureAnimated: () -> Unit,
    onFirstCheckIn: () -> Unit,
    onOpenPhoto: (DayKey, PhotoKind) -> Unit,
    onHold: () -> Unit,
    onAction: (TodayState.Action) -> Unit,
) {
    val now = minuteClock()
    val day = zone.dayKey(now)
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        val cardWidth = minOf(224.dp, minOf(maxWidth, 520.dp) * .56f)
        val pixels = with(LocalDensity.current) { (cardWidth.toPx() / selfieRatio).roundToInt().coerceIn(1, 1600) }
        val pending = captureFeedback?.takeIf { it.day == day }
        val capturedEntry = pending?.takeIf { it.saved }?.let { snapshot.checkins[day] }
        val capturedName = when (pending?.kind) {
            PhotoKind.checkIn -> capturedEntry?.photoFile
            PhotoKind.checkOut -> capturedEntry?.checkOut?.photoFile
            null -> null
        }
        val thumbnail = rememberPhotoThumbnail(capturedName?.let(photoFile), pixels)
        val waitingForReveal = pending != null && (captureTransitioning || !thumbnail.loaded)
        val data = if (waitingForReveal) pending.previousData ?: snapshot else snapshot
        val feedback = pending.takeUnless { waitingForReveal }
        val state = TodayState.make(data, now, zone, requiresCheckOutPhoto = true)
        val entry = data.checkins[day]
        val streak = remember(data, day, zone) { StreakRules.streak(data, now, zone) }
        val flame = remember(data, day, zone) { StreakRules.flameState(data, now, zone) }
        val best = remember(data, day, zone) { StreakRules.bestStreak(data, now, zone) }
        val frames = remember(data, day, zone) { filmFrames(data, now, zone) }
        val reduced = LocalReduceMotion.current
        val haptic = LocalHapticFeedback.current
        val saved = feedback?.takeIf { it.saved }
        val checkIn = saved?.takeIf { it.kind == PhotoKind.checkIn }
        val before = saved?.previousData
        val previousFlame = remember(before, day, zone) { before?.let { StreakRules.flameState(it, now, zone) } }
        val fillsAtCheckout = saved?.kind == PhotoKind.checkOut &&
            previousFlame is StreakFlameState.Half && flame == StreakFlameState.Full
        val celebration = saved?.takeIf { checkIn != null || fillsAtCheckout }
        var showStatus by remember(checkIn) { mutableStateOf(checkIn == null) }
        var showStreak by remember(celebration) { mutableStateOf(celebration == null) }
        val previousStreak = remember(before, day, zone) { before?.let { StreakRules.streak(it, now, zone) } }
        val finish by rememberUpdatedState(onCaptureAnimated)
        val firstCheckIn by rememberUpdatedState(onFirstCheckIn)

        LaunchedEffect(feedback, captureFeedback, waitingForReveal) {
            when {
                !waitingForReveal && feedback == null && captureFeedback != null -> finish()
                checkIn != null -> {
                    delay(Motion.statusDelay)
                    showStatus = true
                    delay(Motion.streakDelayFromStatus)
                    showStreak = true
                    haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                    if (before?.checkins?.isEmpty() == true) firstCheckIn()
                    delay(1000)
                    finish()
                }
                feedback?.saved == true -> {
                    val previewEnd = checkoutPreviewMillis + dealOutMillis + dealBackMillis + 50L
                    if (fillsAtCheckout) {
                        delay(Motion.flameFillDelay)
                        showStreak = true
                        haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                    }
                    delay(if (fillsAtCheckout) previewEnd - Motion.flameFillDelay else previewEnd)
                    finish()
                }
                feedback != null -> {
                    delay(350)
                    finish()
                }
            }
        }

        val screenHeight = maxHeight
        Column(
            Modifier.widthIn(max = 520.dp).fillMaxWidth().verticalScroll(rememberScrollState())
                .heightIn(min = screenHeight).padding(top = 10.dp, bottom = 14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
                FlowRow(
                    Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                    itemVerticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(DayText.long(now, zone), Modifier.weight(1f), style = SkyText.roundedSubheadline)
                    StreakPill(if (showStreak) streak else previousStreak ?: streak,
                        if (showStreak) flame else previousFlame ?: flame,
                        bounce = celebration != null && showStreak)
                }
                Spacer(Modifier.height(12.dp))
                val statusOverride = if (!showStatus && before != null) {
                    rhythmStatus(TodayState.make(before, now, zone, requiresCheckOutPhoto = true), now, zone, before)
                } else null
                WorkdayCard(data, state, entry, now, zone, companion, statusOverride, checkIn != null)
                TodayCarePrompt(snapshot, now, zone, companion)
            }

            key(day) {
                FilmStrip(frames, data, day, state, companion, zone, photoFile, feedback, celebration,
                    captureInFlight || waitingForReveal, enabled && pending == null, onOpenPhoto, onHold,
                    cardWidth, pixels)
            }

            Box(Modifier.padding(horizontal = 24.dp), contentAlignment = Alignment.Center) {
                AnimatedContent(state.action, transitionSpec = {
                    val timing = if (reduced) tween<Float>(200, easing = Motion.easeInOut) else Motion.spring(350)
                    (fadeIn(timing) togetherWith fadeOut(timing)).using(if (reduced) null else SizeTransform())
                }, label = "Nghỉ và tăng ca") { action ->
                    if (action != null) {
                        GlassAction(action.title, {
                            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                            onAction(action)
                        }, enabled = enabled && state.action == action)
                    } else {
                        val sky = LocalSky.current
                        val delta = entry?.arrivalTime?.let { StreakRules.minutesFromStart(it, data, zone) }
                        val praise = when {
                            state.kind == TodayState.Kind.checkedOut && entry?.halfDayStatus == null ->
                                "Trọn vẹn một ngày, nghỉ ngơi nhé!"
                            delta == null -> sky.greeting
                            delta < 0 -> "Sớm ${DayText.duration(delta)}, đỉnh quá!"
                            delta == 0 -> "Đúng giờ chuẩn chỉnh!"
                            else -> "Có mặt là được rồi"
                        }
                        val record = if (best > 0) " · Kỷ lục $best ngày" else ""
                        Row(Modifier.skyPill().padding(horizontal = 14.dp, vertical = 8.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Icon(painterResource(R.drawable.ic_sparkle), null, Modifier.size(14.dp), tint = sky.accentText)
                            Text("$praise$record", style = SkyText.roundedFootnote, textAlign = TextAlign.Center)
                        }
                    }
                }
            }
        }
        SunburstMotes(celebration)
    }
}

private fun rhythmStatus(state: TodayState, now: Instant, zone: ZoneId, data: AttendanceData): String {
    val local = now.atZone(zone)
    val pastEnd = local.hour * 60 + local.minute >= data.workEndHour * 60 + data.workEndMinute
    return if (state.kind == TodayState.Kind.late && pastEnd) "Đã qua giờ làm, vẫn kịp trước nửa đêm" else state.status
}

@Composable
private fun WorkdayCard(
    data: AttendanceData,
    state: TodayState,
    entry: CheckIn?,
    now: Instant,
    zone: ZoneId,
    companion: Companion,
    statusOverride: String?,
    celebrating: Boolean,
) {
    val sky = LocalSky.current
    val local = now.atZone(zone)
    val start = data.workStartHour * 60 + data.workStartMinute
    val end = data.workEndHour * 60 + data.workEndMinute
    val minute = local.hour * 60 + local.minute
    val scheduled = (end - start).coerceAtLeast(1)
    val complete = state.kind == TodayState.Kind.checkedOut
    val hasWork = state.kind != TodayState.Kind.off && state.kind != TodayState.Kind.notWorkDay
    val elapsed = entry?.arrivalTime?.let { Duration.between(it, now).toMinutes().coerceAtLeast(0).toInt() } ?: 0
    val axis = if (complete) 1f else ((minute - start).toFloat() / scheduled).coerceIn(0f, 1f)
    val ring = if (complete) 1f else (elapsed.toFloat() / scheduled).coerceAtMost(1f)
    val status = statusOverride ?: rhythmStatus(state, now, zone, data)
    val reduced = LocalReduceMotion.current
    val largeText = LocalDensity.current.fontScale >= 1.4f

    Column(Modifier.fillMaxWidth().skyCard(26.dp).background(sky.summaryCardTint, RoundedCornerShape(26.dp))
        .semantics(mergeDescendants = true) {}
        .padding(horizontal = 18.dp, vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(13.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                AnimatedContent(status, Modifier.widthIn(max = if (sky.isDark && minute >= end && entry == null) 200.dp else 320.dp),
                    transitionSpec = {
                        val timing = if (celebrating) Motion.reveal(reduced)
                            else if (reduced) tween(200, easing = Motion.easeInOut) else Motion.spring(350)
                        (fadeIn(timing) togetherWith fadeOut(timing)).using(if (reduced) null else SizeTransform())
                    }, label = "Trạng thái hôm nay",
                ) { Text(it, color = sky.inkSecondary, style = SkyText.footnote, fontWeight = FontWeight.Medium) }
                NumericText(state.bigDisplay, style = if (largeText) SkyText.title else SkyText.clock, mode = state.displayMode)
            }
            ProgressRing(ring, Modifier.size(68.dp)) {
                when {
                    complete -> Icon(painterResource(R.drawable.ic_check), null, Modifier.size(24.dp), tint = sky.accentText)
                    entry != null -> Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(DayText.clock(elapsed / 60, elapsed % 60), style = SkyText.roundedFootnote.copy(
                            fontSize = 14.sp, lineHeight = 16.sp, fontWeight = FontWeight.Bold))
                        Text("đã làm", style = SkyText.caption2.copy(fontWeight = FontWeight.Medium))
                    }
                    !hasWork -> Icon(painterResource(R.drawable.ic_moon), null, Modifier.size(24.dp), tint = sky.inkSecondary)
                    else -> Box(Modifier.size(68.dp), contentAlignment = Alignment.Center) {
                        WaitingHalo()
                        CompanionView(sky, CompanionMood.forWaiting(sky), Modifier.offset(y = 1.dp),
                            kind = companion, size = 44.dp, isStatic = LocalAmbientPaused.current)
                    }
                }
            }
        }
        if (hasWork) {
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                WorkdayTrack(axis, active = entry != null, complete = complete)
                val arrival = entry?.let { it.arrivalTime?.let { time -> DayText.clock(time, zone) } ?: "—" }
                    ?: DayText.clock(data.workStartHour, data.workStartMinute)
                val departure = entry?.checkOut?.let { "Ra ${DayText.clock(it.time, zone)}" }
                    ?: "Tan ${DayText.clock(data.workEndHour, data.workEndMinute)}"
                val week = StreakRules.weekWorkedMinutes(data, now, now, zone)
                FlowRow(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    Text("Vào $arrival", color = sky.inkSecondary, style = SkyText.caption)
                    Text("Tuần ${DayText.shortDuration(week)}", style = SkyText.caption, fontWeight = FontWeight.Bold)
                    Text(departure, color = sky.inkSecondary, style = SkyText.caption)
                }
            }
        }
    }
}

@Composable
private fun WorkdayTrack(progress: Float, active: Boolean, complete: Boolean) {
    val sky = LocalSky.current
    Canvas(Modifier.fillMaxWidth().height(13.dp)) {
        val radius = 6.5.dp.toPx()
        val cap = 3.5.dp.toPx()
        val x = radius + (size.width - radius * 2) * progress
        drawLine(sky.track, Offset(cap, center.y), Offset(size.width - cap, center.y), cap * 2, StrokeCap.Round)
        if (active) {
            val brush = Brush.horizontalGradient(listOf(sky.accentLight, sky.accent))
            drawLine(brush, Offset(cap, center.y), Offset(if (complete) size.width - cap else x, center.y),
                cap * 2, StrokeCap.Round)
        }
        if (!complete) {
            drawCircle(sky.dotBorder, radius, Offset(x, center.y))
            drawCircle(if (active) sky.accent else sky.ink, radius - 2.5.dp.toPx(), Offset(x, center.y))
        }
    }
}

@Composable
private fun FilmStrip(
    frames: List<FilmFrame>,
    data: AttendanceData,
    todayKey: DayKey,
    today: TodayState,
    companion: Companion,
    zone: ZoneId,
    photoFile: (String) -> File?,
    captureFeedback: CaptureFeedback?,
    celebration: CaptureFeedback?,
    captureInFlight: Boolean,
    enabled: Boolean,
    onOpenPhoto: (DayKey, PhotoKind) -> Unit,
    onHold: () -> Unit,
    cardWidth: Dp,
    pixels: Int,
) {
    val state = rememberLazyListState(frames.indexOfFirst { it.kind == FilmFrame.Kind.Today })
    val fling = rememberSnapFlingBehavior(state)
    val reduced = LocalReduceMotion.current
    val sky = LocalSky.current
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        LazyRow(
            state = state,
            flingBehavior = fling,
            contentPadding = PaddingValues(horizontal = (maxWidth - cardWidth) / 2, vertical = 37.dp),
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            overscrollEffect = null,
        ) {
            items(frames, key = { it.key }, contentType = { it.kind }) { frame ->
                val entry = data.checkins[frame.key]
                val source = when (frame.kind) {
                    FilmFrame.Kind.Today -> if (LocalPhotoTransition.current?.cameraKey == TodayCameraKey) TodayCameraKey else frame.key
                    FilmFrame.Kind.Photo -> frame.key
                    else -> null
                }
                val bounds = if (source != null) Modifier.photoBounds(source, selfieShape) else Modifier
                Box(Modifier.width(cardWidth).aspectRatio(selfieRatio).then(bounds).graphicsLayer {
                    val layout = state.layoutInfo
                    val item = layout.visibleItemsInfo.firstOrNull { it.key == frame.key }
                    val middle = (layout.viewportStartOffset + layout.viewportEndOffset) / 2f
                    val depth = if (item == null || item.size == 0) 0f else {
                        ((item.offset + item.size / 2f - middle) / item.size).coerceIn(-1f, 1f)
                    }
                    if (!reduced) {
                        scaleX = 1f - abs(depth) * .16f
                        scaleY = scaleX
                        rotationY = -depth * 14f
                        cameraDistance = 16.dp.toPx()
                    }
                    alpha = 1f - abs(depth) * .28f
                }, contentAlignment = Alignment.Center) {
                    when (frame.kind) {
                        FilmFrame.Kind.Today -> TodayPhotoCard(today, todayKey, entry, companion, zone, photoFile, pixels,
                            captureFeedback, celebration, captureInFlight, enabled, onHold,
                            if (entry == null) null else ({ onOpenPhoto(frame.key, PhotoKind.checkIn) }))
                        FilmFrame.Kind.Photo -> if (entry != null) {
                            val halfDay = entry.halfDayStatus
                            val arrival = entry.arrivalTime?.let { DayText.clock(it, zone) } ?: "—"
                            val departure = entry.checkOut?.takeUnless { halfDay == HalfDayStatus.missingOut }
                                ?.let { DayText.clock(it.time, zone) } ?: "—"
                            val dayName = zone.date(frame.key)?.let { DayText.long(it, zone) } ?: frame.label
                            val details = entry.photoAccessibilityDetails(frame.key, todayKey, zone)
                            val hasVideo = entry.videoFile != null || entry.checkOut?.videoFile != null
                            FilmPhotoStack(entry, photoFile, pixels, Modifier.fillMaxSize()
                                .motionClick(enabled) {
                                    onOpenPhoto(frame.key, if (halfDay == HalfDayStatus.missingIn) PhotoKind.checkOut else PhotoKind.checkIn)
                                }
                                .clearAndSetSemantics {
                                    contentDescription = "$dayName, $details" + (if (hasVideo) ", video" else "") +
                                        entry.cameraAccessibilitySuffix(entry.coverKind)
                                }) {
                                val pipCorner = entry.corner(entry.coverKind).takeIf { entry.secondaryFile(entry.coverKind) != null }
                                val halfSide = if (pipCorner == PiPCorner.topLeading) Alignment.TopEnd else Alignment.TopStart
                                if (halfDay != null) HalfDayBadge(halfDay, 26.dp, 13.dp, Modifier.align(halfSide).padding(14.dp))
                                if (hasVideo) {
                                    val videoSide = if (pipCorner == PiPCorner.topTrailing || entry.isBackCameraOnly ||
                                        (halfDay != null && halfSide == Alignment.TopEnd)) Alignment.BottomEnd else Alignment.TopEnd
                                    VideoBadge(card = true, Modifier.align(videoSide).padding(14.dp))
                                }
                                PhotoLabel(arrival, Modifier.align(Alignment.BottomCenter), frame.label, endTime = departure)
                            }
                        }
                        FilmFrame.Kind.Off -> RestFrame(frame.label)
                        FilmFrame.Kind.Missed -> Box(
                            Modifier.fillMaxSize().border(1.5.dp, sky.ink.copy(alpha = .20f), selfieShape),
                            contentAlignment = Alignment.Center,
                        ) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Text("Vắng", style = SkyText.title3)
                                Text(frame.label, style = SkyText.footnote)
                            }
                        }
                        FilmFrame.Kind.Next -> Box(
                            Modifier.fillMaxSize().dashedFrame(sky.ink.copy(alpha = .18f), 32.dp)
                                .semantics { hideFromAccessibility() },
                            contentAlignment = Alignment.Center,
                        ) { Text(frame.label, color = sky.ink.copy(alpha = .45f), style = SkyText.title3) }
                    }
                }
            }
        }
    }
}

@Composable
private fun RestFrame(label: String, bounce: Boolean = false) {
    val lift = remember { Animatable(0f) }
    LaunchedEffect(bounce) {
        if (bounce) {
            lift.animateTo(-5f, tween(110, easing = Motion.easeOut))
            lift.animateTo(0f, Motion.spring(240, .3f))
        }
    }
    Column(Modifier.fillMaxSize().skyCard(32.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically)) {
        Icon(painterResource(R.drawable.ic_moon), null, Modifier.size(30.dp).graphicsLayer { translationY = lift.value.dp.toPx() }, tint = LocalSky.current.inkSecondary)
        Text("Nghỉ", style = SkyText.title2)
        Text(label, style = SkyText.footnote)
    }
}

@Composable
private fun FilmPhotoStack(
    entry: CheckIn,
    photoFile: (String) -> File?,
    pixels: Int,
    modifier: Modifier,
    checkoutPreview: CaptureFeedback? = null,
    label: @Composable BoxScope.() -> Unit,
) {
    val reduced = LocalReduceMotion.current
    val outName = entry.checkOut?.photoFile
    val frontName = if (entry.halfDayStatus == HalfDayStatus.missingIn) outName else entry.photoFile
    val backName = outName?.takeIf { entry.halfDayStatus == null }
    val back = rememberStoredPhoto(backName?.let(photoFile), maxDimension = pixels)
    val front = rememberStoredPhoto(frontName?.let(photoFile), maxDimension = pixels)
    val stack = if (reduced) reducedCheckoutStack else checkoutStack
    val preview = checkoutPreview != null && back != null
    val reveal = remember(checkoutPreview, reduced) { Animatable(if (checkoutPreview == null) 1f else 0f) }
    val deal = remember(checkoutPreview, reduced) { Animatable(0f) }
    var inFront by remember(checkoutPreview, reduced) { mutableStateOf(checkoutPreview != null) }
    LaunchedEffect(preview, reduced) {
        if (preview) coroutineScope {
            launch { reveal.animateTo(1f, Motion.reveal(reduced)) }
            delay(checkoutPreviewMillis)
            if (reduced) {
                reveal.animateTo(0f, tween(300, easing = Motion.easeInOut))
            } else {
                deal.animateTo(dealOutMillis.toFloat(), tween(dealOutMillis, easing = LinearEasing))
                inFront = false
                deal.animateTo((dealOutMillis + dealBackMillis).toFloat(), tween(dealBackMillis, easing = LinearEasing))
            }
        }
    }
    Box(modifier) {
        if (back != null && (!preview || reduced)) {
            Image(back, null, Modifier.matchParentSize().graphicsLayer {
                translationX = stack.x.dp.toPx()
                translationY = stack.y.dp.toPx()
                rotationZ = stack.rotation
                scaleX = stack.scale
                scaleY = stack.scale
            }.clip(selfieShape), contentScale = ContentScale.Crop)
        }
        Box(Modifier.matchParentSize().shadow(12.dp, selfieShape).clip(selfieShape).background(LocalSky.current.viewfinderBottom),
            contentAlignment = Alignment.Center) {
            if (front != null) Image(front, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            else Text("Không có ảnh", color = Sky.onPhoto, style = SkyText.footnote)
            label()
            if (front != null) FilmPiP(entry, entry.coverKind, photoFile, pixels)
            if (entry.isBackCameraOnly) RearCameraBadge(Modifier.align(Alignment.TopEnd).padding(12.dp))
        }
        if (back != null && preview) {
            val blur = if (reduced) Modifier else Modifier.blur((12 * (1f - reveal.value.coerceIn(0f, 1f))).dp)
            Box(Modifier.matchParentSize().zIndex(if (inFront) 1f else -1f).graphicsLayer {
                val frame = checkoutDeal(deal.value)
                val zoom = if (reduced) 1f else 1f + .08f * (1f - reveal.value)
                translationX = frame.x.dp.toPx()
                translationY = frame.y.dp.toPx()
                rotationZ = frame.rotation
                scaleX = frame.scale * zoom
                scaleY = scaleX
                alpha = reveal.value.coerceIn(0f, 1f)
            }.clip(selfieShape).then(blur)) {
                Image(back, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                if (inFront) {
                    label()
                    FilmPiP(entry, PhotoKind.checkOut, photoFile, pixels)
                    if (entry.isBackCameraOnly) RearCameraBadge(Modifier.align(Alignment.TopEnd).padding(12.dp))
                }
            }
        }
    }
}

@Composable
private fun FilmPiP(entry: CheckIn, kind: PhotoKind, photoFile: (String) -> File?, pixels: Int) {
    val pip = rememberStoredPhoto(entry.secondaryFile(kind)?.let(photoFile), maxDimension = pixels / 3)
    if (pip != null) CameraPiP(entry.corner(kind), PiPSurface.Film) { PiPImage(pip) }
}

@Composable
private fun TodayPhotoCard(
    state: TodayState,
    day: DayKey,
    entry: CheckIn?,
    companion: Companion,
    zone: ZoneId,
    photoFile: (String) -> File?,
    pixels: Int,
    captureFeedback: CaptureFeedback?,
    celebration: CaptureFeedback?,
    captureInFlight: Boolean,
    enabled: Boolean,
    onHold: () -> Unit,
    onOpen: (() -> Unit)?,
) {
    val sky = LocalSky.current
    val reduced = LocalReduceMotion.current
    val holdLabel = if (state.canHoldToCheckOut) "Ra về" else "Có mặt"
    val activate by rememberUpdatedState(onHold)
    val open by rememberUpdatedState(onOpen)
    val haptics = LocalHapticFeedback.current
    var hold by remember { mutableStateOf(HoldPhase.Idle) }
    val progress = remember { Animatable(if (captureInFlight || captureFeedback != null) 1f else 0f) }
    val opacity = remember { Animatable(1f) }
    var borderFaded by remember(captureFeedback) { mutableStateOf(false) }
    val phase = if (captureInFlight) HoldPhase.Completed else hold
    val scale = animateFloatAsState(
        if (phase == HoldPhase.Holding && !reduced) .96f else 1f,
        when {
            reduced -> snap()
            phase == HoldPhase.Holding -> Motion.spring(250, .15f)
            phase == HoldPhase.Completed -> Motion.spring(350, .3f)
            else -> Motion.spring(350, .2f)
        }, label = "Lún thẻ",
    )
    val borderWidth = animateFloatAsState(
        if (!reduced && !borderFaded && (phase == HoldPhase.Completed || captureFeedback?.saved == true)) 7f else 5f,
        if (reduced || borderFaded) snap() else Motion.spring(350, if (phase == HoldPhase.Completed) .3f else .2f),
        label = "Viền giữ",
    )
    LaunchedEffect(phase, captureFeedback) {
        when {
            captureFeedback != null -> {
                progress.snapTo(1f)
                if (captureFeedback.saved) {
                    opacity.animateTo(0f, tween(200, easing = Motion.easeOut))
                    progress.snapTo(0f)
                    borderFaded = true
                } else progress.animateTo(0f, Motion.spring(350, .2f))
                opacity.snapTo(1f)
                hold = HoldPhase.Idle
            }
            phase == HoldPhase.Holding -> {
                opacity.snapTo(1f)
                progress.snapTo(0f)
                progress.animateTo(1f, tween(Motion.holdMillis, easing = LinearEasing))
            }
            phase == HoldPhase.Completed -> progress.snapTo(1f)
            else -> progress.animateTo(0f, Motion.spring(350, .2f))
        }
    }
    val holdScope = rememberCoroutineScope()
    var assistedHold by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    fun activateFromAccessibility() {
        if (assistedHold?.isActive == true || hold != HoldPhase.Idle) return
        assistedHold = holdScope.launch {
            hold = HoldPhase.Holding
            delay(Motion.lightHapticMillis)
            haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
            delay(Motion.holdMillis - Motion.lightHapticMillis)
            hold = HoldPhase.Completed
            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            if (!reduced) delay(120)
            activate()
            hold = HoldPhase.Idle
        }
    }
    val gesture = if (state.canHold && enabled) {
        Modifier.semantics(mergeDescendants = true) {
            role = Role.Button
            if (onOpen == null) {
                onClick(holdLabel) {
                    activateFromAccessibility()
                    true
                }
            } else {
                onClick("Xem ảnh hôm nay") {
                    open?.invoke()
                    true
                }
                onLongClick(holdLabel) {
                    activateFromAccessibility()
                    true
                }
            }
        }.pointerInput(haptics, state.kind, reduced) {
            val tapTimeout = viewConfiguration.longPressTimeoutMillis
            awaitEachGesture {
                val down = awaitFirstDown()
                if (assistedHold?.isActive == true || hold == HoldPhase.Completed) return@awaitEachGesture
                hold = HoldPhase.Holding
                var completed = false
                try {
                    val early = withTimeoutOrNull(Motion.lightHapticMillis) {
                        waitForUpOrCancellation() to true
                    }
                    val release = if (early != null) early else {
                        haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
                        withTimeoutOrNull(Motion.holdMillis - Motion.lightHapticMillis) {
                            waitForUpOrCancellation() to true
                        }
                    }
                    completed = release == null
                    if (release == null) {
                        hold = HoldPhase.Completed
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        // Let the pop start before the shared camera bounds take over.
                        holdScope.launch {
                            if (!reduced) delay(120)
                            activate()
                            hold = HoldPhase.Idle
                        }
                        waitForUpOrCancellation()?.consume()
                    } else {
                        val up = release.first
                        if (up != null && up.uptimeMillis - down.uptimeMillis < tapTimeout) {
                            open?.let {
                                up.consume()
                                it()
                            }
                        }
                    }
                } finally {
                    if (!completed) hold = HoldPhase.Idle
                }
            }
        }
    } else if (onOpen != null) {
        Modifier.motionClick(enabled, label = "Xem ảnh hôm nay", onClick = onOpen)
    } else Modifier

    val hasVideo = entry?.videoFile != null || entry?.checkOut?.videoFile != null
    val accessibility = if (entry == null) Modifier else Modifier.clearAndSetSemantics {
        contentDescription = "Hôm nay, ${entry.photoAccessibilityDetails(day, day, zone)}" + (if (hasVideo) ", video" else "") +
            entry.cameraAccessibilitySuffix(entry.coverKind)
    }
    Box(Modifier.fillMaxSize().then(gesture).then(accessibility).graphicsLayer {
        scaleX = scale.value
        scaleY = scale.value
    }.holdBorder(sky.accent, 32.dp, { opacity.value }, { borderWidth.value }) { progress.value }, contentAlignment = Alignment.Center) {
        val mode = when {
            state.kind == TodayState.Kind.off -> CardMode.Rest
            entry != null -> CardMode.Photo
            state.kind == TodayState.Kind.notWorkDay -> CardMode.Overtime
            else -> CardMode.Viewfinder
        }
        AnimatedContent(mode, transitionSpec = {
            val timing = if (targetState == CardMode.Photo) Motion.reveal(reduced)
                else if (reduced) tween(200, easing = Motion.easeInOut) else Motion.spring(350)
            (fadeIn(timing) togetherWith fadeOut(timing)).using(null)
        }, modifier = Modifier.fillMaxSize(), label = "Thẻ hôm nay") { shown ->
            val amount = transition.animateFloat(transitionSpec = {
                if (reduced) snap()
                else if (shown == CardMode.Photo) Motion.reveal(false)
                else Motion.spring(350)
            }, label = "Hiện thẻ") {
                if (it == EnterExitState.Visible) 1f else 0f
            }
            val animateBlur = !reduced && (shown == CardMode.Photo && transition.targetState == EnterExitState.Visible ||
                shown != CardMode.Photo && mode != CardMode.Photo)
            val blur = if (animateBlur) Modifier.blur((12f * (1f - amount.value.coerceIn(0f, 1f))).dp) else Modifier
            Box(Modifier.fillMaxSize().graphicsLayer {
                val zoom = if (!reduced && shown == CardMode.Photo) 1f + .08f * (1f - amount.value) else 1f
                scaleX = zoom
                scaleY = zoom
            }.then(blur)) {
                when (shown) {
                    CardMode.Rest -> RestFrame("Hôm nay", bounce = !reduced && transition.isRunning &&
                        transition.targetState == EnterExitState.Visible)
                    CardMode.Photo -> if (entry != null) {
                        val checkoutPreview = captureFeedback?.takeIf { it.saved && it.kind == PhotoKind.checkOut }
                        FilmPhotoStack(entry, photoFile, pixels, Modifier.fillMaxSize(), checkoutPreview) {
                            if (hasVideo) {
                                val pipOnLeft = entry.secondaryFile(entry.coverKind) != null &&
                                    entry.corner(entry.coverKind) == PiPCorner.topLeading
                                val side = if (pipOnLeft) Alignment.TopEnd else Alignment.TopStart
                                VideoBadge(card = true, Modifier.align(side).padding(start = 14.dp, end = 14.dp,
                                    top = if (pipOnLeft) 28.dp else 14.dp))
                            }
                            val checkout = entry.checkOut
                            when {
                                state.canHoldToCheckOut && state.isNearWorkEnd -> Text("Giữ để ra về",
                                    Modifier.align(Alignment.BottomCenter).padding(bottom = 14.dp)
                                        .background(Color.Black.copy(alpha = .5f), CircleShape)
                                        .border(1.dp, Color.White.copy(alpha = .3f), CircleShape)
                                        .padding(horizontal = 14.dp, vertical = 8.dp),
                                    color = Sky.onPhoto, style = SkyText.roundedFootnote)
                                state.canHoldToCheckOut -> PhotoLabel("Hôm nay", Modifier.align(Alignment.BottomCenter),
                                    "Giữ để ra về khi tan làm")
                                checkout != null -> PhotoLabel(
                                    entry.arrivalTime?.let { DayText.clock(it, zone) } ?: "—",
                                    Modifier.align(Alignment.BottomCenter),
                                    if (entry.halfDayStatus == null) "Hôm nay · 2 ảnh" else "Hôm nay",
                                    endTime = DayText.clock(checkout.time, zone),
                                )
                            }
                        }
                        CompanionView(sky, CompanionMood.Happy, Modifier.align(Alignment.TopEnd).offset((-18).dp, (-35).dp),
                            kind = companion, size = 52.dp, isPerched = true, isStatic = LocalAmbientPaused.current,
                            celebrate = celebration != null)
                    }
                    CardMode.Overtime, CardMode.Viewfinder -> {
                        val nonWorkDay = shown == CardMode.Overtime
                        val finder = when {
                            nonWorkDay -> Modifier.skyCard(32.dp)
                            sky.isDark -> Modifier.background(sky.viewfinderGlass, selfieShape).border(1.dp, sky.viewfinderBorder, selfieShape)
                            else -> Modifier.drawWithCache {
                                val gradient = Brush.radialGradient(
                                    listOf(sky.viewfinderTop, sky.viewfinderBottom),
                                    center = Offset(size.width / 2, 0f), radius = size.height,
                                )
                                onDrawBehind { drawRect(gradient) }
                            }
                        }
                        val ink = if (nonWorkDay) sky.ink else Sky.viewfinderInk
                        Box(Modifier.fillMaxSize().clip(selfieShape).then(finder), contentAlignment = Alignment.Center) {
                            ViewfinderCorners(ink.copy(alpha = .35f))
                            Text(if (nonWorkDay) "Giữ nếu hôm nay có làm" else "Giữ để có mặt",
                                Modifier.padding(20.dp), color = ink, style = SkyText.title3,
                                fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
                        }
                    }
                }
            }
        }
        SunburstRing(celebration)
    }
}

private enum class CardMode { Rest, Photo, Overtime, Viewfinder }
private enum class HoldPhase { Idle, Holding, Completed }

@Composable
internal fun PhotoLabel(title: String, modifier: Modifier = Modifier, subtitle: String? = null, endTime: String? = null) {
    Column(
        modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.85f))))
            .padding(start = 18.dp, end = 18.dp, top = 22.dp, bottom = 16.dp),
    ) {
        if (endTime == null) Text(title, color = Color.White, style = SkyText.roundedSubheadline)
        else TimeRange(title, endTime, SkyText.roundedSubheadline)
        if (subtitle != null) Text(subtitle, color = Color.White, style = SkyText.footnote)
    }
}

@Composable
internal fun TimeRange(start: String, end: String, style: TextStyle) {
    Row(Modifier.clearAndSetSemantics { contentDescription = "Từ $start đến $end" },
        horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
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
