package io.github.duong6003.imhere

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import io.github.duong6003.imhere.core.AttendanceData
import io.github.duong6003.imhere.core.CarePrompt
import io.github.duong6003.imhere.core.StreakFlameState
import io.github.duong6003.imhere.core.StreakRules
import io.github.duong6003.imhere.ui.Companion
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.companionBitmap
import io.github.duong6003.imhere.ui.widgetSkyBitmap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId
import kotlin.math.roundToInt

internal const val UPDATE_WIDGET = "io.github.duong6003.imhere.UPDATE_WIDGET"

class TodayWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = TodayWidget()
}

class TodayWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override val stateDefinition = null

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val app = context.applicationContext as ImHereApplication
        val updates = app.todayWidgetState
        val initial = updates.filterNotNull().first()
        provideContent {
            val state by updates.collectAsState()
            TodayWidgetLayout(app, state ?: initial)
        }
    }
}

internal data class TodayWidgetState(
    val sky: Sky,
    val home: HomeWidgetContent,
    val streak: Int,
    val flame: StreakFlameState,
    val background: Bitmap,
    val mascot: Bitmap?,
)

internal suspend fun loadTodayWidgetState(app: ImHereApplication) = withContext(Dispatchers.IO) {
    val now = Instant.now()
    val zone = ZoneId.systemDefault()
    val data = runCatching { app.attendanceStore.read() }.getOrElse { AttendanceData() }
    val visual = VisualPreferences.load(app.visualPreferences)
    val snapshot = Sky.resolve(visual.sky, now.atZone(zone).toLocalTime())
    val dismissed = CarePrompt.dismissedKeys(app.visualPreferences.getString(CARE_DISMISSED_KEY, "").orEmpty())
    scheduleWidgetRefresh(app, HomeWidgetContent.nextUpdate(data, now, zone))
    val streak = StreakRules.streak(data, now, zone)
    val home = HomeWidgetContent.make(data, now, zone, snapshot.sky, dismissed)
    val mascot = visual.companion.takeUnless { it == Companion.Off }?.let {
        companionBitmap(it, snapshot.sky, home.mood, app.resources.displayMetrics.density)
    }
    TodayWidgetState(
        snapshot.sky, home, streak, StreakRules.flameState(data, now, zone), widgetSkyBitmap(snapshot, streak), mascot,
    )
}

@SuppressLint("ScheduleExactAlarm")
private fun scheduleWidgetRefresh(context: Context, time: Instant) {
    val manager = context.getSystemService(AlarmManager::class.java)
    val intent = PendingIntent.getBroadcast(context, 0,
        Intent(context, ReminderReceiver::class.java).setAction(UPDATE_WIDGET), PendingIntent.FLAG_IMMUTABLE)
    val millis = time.toEpochMilli()
    if (Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms()) {
        try {
            manager.setExact(AlarmManager.RTC, millis, intent)
            return
        } catch (_: SecurityException) {
            // The permission may have been revoked since the check.
        }
    }
    manager.set(AlarmManager.RTC, millis, intent)
}

@Composable
private fun TodayWidgetLayout(context: Context, state: TodayWidgetState) {
    val home = state.home
    val size = LocalSize.current
    val wide = size.width >= 225.dp
    val compact = size.height < 138.dp || size.width < 128.dp
    val camera = home.destination != HomeWidgetContent.Destination.Today
    val destination = if (camera) AppDestination.Capture else AppDestination.Today
    val spoken = buildString {
        append("Chuỗi ${state.streak} ngày. ${home.headline}. ${home.detail}.")
        home.workProgress?.let { append(" Tiến độ ca làm ${(it * 100).roundToInt()} phần trăm.") }
        append(" ${home.destination.hint}")
    }
    val surface = GlanceModifier.fillMaxSize().appWidgetBackground().cornerRadius(24.dp)
        .background(ImageProvider(state.background), ContentScale.FillBounds)
        .clickable(actionStartActivity(destination.intent(context)))
        .semantics { contentDescription = spoken }
        .padding(if (compact) 10.dp else 14.dp)

    if (wide) {
        Row(surface, verticalAlignment = Alignment.CenterVertically) {
            Column(GlanceModifier.defaultWeight()) {
                WidgetStreak(state, wide = true)
                Spacer(GlanceModifier.height(8.dp))
                WidgetMessage(state, compact, wide = true)
            }
            Spacer(GlanceModifier.width(10.dp))
            Column(GlanceModifier.width(76.dp).cornerRadius(20.dp).background(state.sky.softCardSurface).padding(9.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                WidgetCompanion(state, 50.dp)
                home.workProgress?.let {
                    Spacer(GlanceModifier.height(5.dp))
                    WidgetProgress(state.sky, it)
                }
            }
        }
    } else {
        Column(surface) {
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                WidgetStreak(state, wide = false)
                Spacer(GlanceModifier.defaultWeight())
                WidgetCompanion(state, if (compact) 32.dp else 42.dp)
            }
            Spacer(GlanceModifier.defaultWeight())
            Spacer(GlanceModifier.height(3.dp))
            WidgetMessage(state, compact, wide = false)
            home.workProgress?.let {
                Spacer(GlanceModifier.height(5.dp))
                WidgetProgress(state.sky, it)
            }
        }
    }
}

@Composable
private fun WidgetStreak(state: TodayWidgetState, wide: Boolean) {
    val flame = when (state.flame) {
        StreakFlameState.Empty -> R.drawable.ic_flame_empty
        is StreakFlameState.Half -> R.drawable.ic_flame_half
        StreakFlameState.Full -> R.drawable.ic_flame
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        WidgetIcon(flame, if (state.streak == 0) state.sky.inkSecondary else state.sky.accent, 19.dp)
        Spacer(GlanceModifier.width(4.dp))
        Text(if (wide) "${state.streak} ngày" else state.streak.toString(),
            style = TextStyle(ColorProvider(state.sky.ink), fontSize = 17.sp, fontWeight = FontWeight.Bold), maxLines = 1)
    }
}

@Composable
private fun WidgetMessage(state: TodayWidgetState, compact: Boolean, wide: Boolean) {
    val (sky, home) = state
    val camera = home.destination != HomeWidgetContent.Destination.Today
    Column {
        Text(home.headline, maxLines = 1, style = TextStyle(ColorProvider(sky.ink),
            fontSize = if (wide) 23.sp else if (compact) 16.sp else 20.sp, fontWeight = FontWeight.Bold))
        Spacer(GlanceModifier.height(2.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (camera) {
                WidgetIcon(R.drawable.ic_camera, sky.accentText, 12.dp)
                Spacer(GlanceModifier.width(4.dp))
            }
            Text(home.detail, maxLines = if (compact && !wide && home.workProgress != null) 1 else 2, style = TextStyle(
                ColorProvider(if (camera) sky.accentText else sky.inkSecondary),
                fontSize = if (compact) 12.sp else 13.sp, fontWeight = FontWeight.Medium,
            ))
        }
    }
}

@Composable
private fun WidgetCompanion(state: TodayWidgetState, size: Dp) {
    if (state.mascot != null) Image(ImageProvider(state.mascot), null, GlanceModifier.size(size))
    else WidgetIcon(
        if (state.home.isRestDay) R.drawable.ic_moon else when (state.sky) {
            Sky.Dawn -> R.drawable.ic_sky_dawn
            Sky.Day -> R.drawable.ic_today
            Sky.Dusk -> R.drawable.ic_sky_dusk
            Sky.Night -> R.drawable.ic_sky_night
        }, state.sky.inkSecondary, size * .68f,
    )
}

@Composable
private fun WidgetProgress(sky: Sky, progress: Float) {
    LinearProgressIndicator(progress, GlanceModifier.fillMaxWidth().height(4.dp),
        color = ColorProvider(sky.accentText), backgroundColor = ColorProvider(sky.track))
}

@Composable
private fun WidgetIcon(id: Int, tint: Color, size: Dp) {
    Image(ImageProvider(id), null, GlanceModifier.size(size), colorFilter = ColorFilter.tint(ColorProvider(tint)))
}
