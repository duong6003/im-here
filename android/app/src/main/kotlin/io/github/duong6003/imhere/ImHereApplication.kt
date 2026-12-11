package io.github.duong6003.imhere

import android.app.Application
import android.content.BroadcastReceiver
import android.content.SharedPreferences
import androidx.glance.appwidget.updateAll
import android.util.Log
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

class ImHereApplication : Application() {
    internal val attendanceStore by lazy {
        AttendanceStore(filesDir) { VisualPreferences.fromBackup(it).saveRestored(visualPreferences) }
    }
    internal val visualPreferences by lazy { getSharedPreferences("visual_preferences", MODE_PRIVATE) }
    internal val reminders by lazy { ReminderScheduler(this) }
    private val background = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val reminderLock = Mutex()
    private val widgetLock = Mutex()
    private val widgetChanges = MutableStateFlow(0L)
    internal val todayWidgetState by lazy {
        widgetChanges.map { loadTodayWidgetState(this) }
            .stateIn(background, SharingStarted.WhileSubscribed(stopTimeoutMillis = 5_000, replayExpirationMillis = 0), null)
    }
    private val visualChanges = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == "sky" || key == "companion" || key == CARE_DISMISSED_KEY) refreshWidget()
    }

    override fun onCreate() {
        super.onCreate()
        reminders.createChannels()
        visualPreferences.registerOnSharedPreferenceChangeListener(visualChanges)
    }

    internal fun refreshWidget(broadcast: BroadcastReceiver.PendingResult? = null) {
        launchBackground(broadcast) {
            widgetLock.withLock {
                widgetChanges.update { it + 1 }
                TodayWidget().updateAll(this)
            }
        }
    }

    internal fun attendanceChanged() {
        refreshReminders()
        refreshWidget()
    }

    internal fun refreshReminders(reset: Boolean = false, broadcast: BroadcastReceiver.PendingResult? = null) {
        runBackground(broadcast) {
            reminders.reschedule(attendanceStore.read(), Instant.now(), ZoneId.systemDefault(), reset)
        }
    }

    internal fun runBackground(broadcast: BroadcastReceiver.PendingResult? = null, work: suspend () -> Unit) {
        launchBackground(broadcast) { reminderLock.withLock { work() } }
    }

    private fun launchBackground(broadcast: BroadcastReceiver.PendingResult?, work: suspend () -> Unit) {
        background.launch {
            try {
                work()
            } catch (error: Exception) {
                Log.w("ImHere", "Unable to refresh background state", error)
            } finally {
                broadcast?.finish()
            }
        }
    }
}
