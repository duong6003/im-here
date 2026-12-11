package io.github.duong6003.imhere

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.graphics.createBitmap
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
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
import io.github.duong6003.imhere.core.StreakRules
import io.github.duong6003.imhere.ui.Companion
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkySnapshot
import io.github.duong6003.imhere.ui.companionBitmap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId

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
    val snapshot: SkySnapshot,
    val companion: Companion,
    val home: HomeWidgetContent,
    val streak: Int,
)

internal suspend fun loadTodayWidgetState(app: ImHereApplication) = withContext(Dispatchers.IO) {
    val now = Instant.now()
    val zone = ZoneId.systemDefault()
    val data = runCatching { app.attendanceStore.read() }.getOrElse { AttendanceData() }
    val visual = VisualPreferences.load(app.visualPreferences)
    val sky = Sky.resolve(visual.sky, now.atZone(zone).toLocalTime())
    val dismissed = CarePrompt.dismissedKeys(app.visualPreferences.getString(CARE_DISMISSED_KEY, "").orEmpty())
    scheduleWidgetRefresh(app, HomeWidgetContent.nextUpdate(data, now, zone))
    TodayWidgetState(
        sky, visual.companion, HomeWidgetContent.make(data, now, zone, sky.sky, dismissed),
        StreakRules.streak(data, now, zone),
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
    val (snapshot, companion, home, streak) = state
    val sky = snapshot.sky
    val compact = LocalSize.current.height < 138.dp || LocalSize.current.width < 128.dp
    val camera = home.destination != HomeWidgetContent.Destination.Today
    val destination = if (camera) AppDestination.Capture else AppDestination.Today
    val gradient = remember(snapshot.colors) { ImageProvider(gradientBitmap(snapshot)) }
    val density = context.resources.displayMetrics.density
    val mascot = remember(companion, sky, home.mood, density) {
        if (companion == Companion.Off) null else ImageProvider(companionBitmap(companion, sky, home.mood, density))
    }

    Column(
        GlanceModifier.fillMaxSize().appWidgetBackground().cornerRadius(24.dp)
            .background(gradient, ContentScale.FillBounds)
            .clickable(actionStartActivity(destination.intent(context)))
            .semantics { contentDescription = "Chuỗi $streak ngày. ${home.headline}. ${home.detail}. ${home.destination.hint}" }
            .padding(if (compact) 10.dp else 14.dp),
    ) {
        Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                WidgetIcon(R.drawable.ic_flame, if (streak == 0) sky.accent.copy(alpha = .45f) else sky.accent, 18.dp)
                Spacer(GlanceModifier.width(4.dp))
                Text(streak.toString(), style = TextStyle(ColorProvider(sky.ink), fontSize = 17.sp, fontWeight = FontWeight.Bold))
            }
            Spacer(GlanceModifier.defaultWeight())
            if (mascot != null) Image(mascot, null, GlanceModifier.size(if (compact) 32.dp else 44.dp))
            else WidgetIcon(
                if (home.isRestDay) R.drawable.ic_moon else when (sky) {
                    Sky.Dawn -> R.drawable.ic_sky_dawn
                    Sky.Day -> R.drawable.ic_today
                    Sky.Dusk -> R.drawable.ic_sky_dusk
                    Sky.Night -> R.drawable.ic_sky_night
                }, sky.inkSecondary, 22.dp,
            )
        }
        Spacer(GlanceModifier.defaultWeight())
        Spacer(GlanceModifier.height(4.dp))
        Text(home.headline, maxLines = 1,
            style = TextStyle(ColorProvider(sky.ink), fontSize = if (compact) 16.sp else 20.sp, fontWeight = FontWeight.Bold))
        Spacer(GlanceModifier.height(2.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (camera) {
                WidgetIcon(R.drawable.ic_camera, sky.accentText, 12.dp)
                Spacer(GlanceModifier.width(4.dp))
            }
            Text(home.detail, maxLines = 2, style = TextStyle(
                ColorProvider(if (camera) sky.accentText else sky.inkSecondary),
                fontSize = if (compact) 12.sp else 13.sp, fontWeight = FontWeight.Medium,
            ))
        }
    }
}

@Composable
private fun WidgetIcon(id: Int, tint: Color, size: Dp) {
    Image(ImageProvider(id), null, GlanceModifier.size(size), colorFilter = ColorFilter.tint(ColorProvider(tint)))
}

private fun gradientBitmap(snapshot: SkySnapshot): Bitmap {
    val height = 192
    val colors = intArrayOf(snapshot.colors[1].toArgb(), snapshot.colors[4].toArgb(), snapshot.colors[7].toArgb())
    return createBitmap(2, height).apply {
        Canvas(this).drawPaint(Paint().apply {
            shader = LinearGradient(0f, 0f, 0f, height.toFloat(), colors, null, Shader.TileMode.CLAMP)
        })
    }
}
