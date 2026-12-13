package io.github.duong6003.imhere

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.viewModels
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.updateTransition
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.createLifecycleAwareWindowRecomposer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import io.github.duong6003.imhere.core.AttendanceData
import io.github.duong6003.imhere.core.DayKey
import io.github.duong6003.imhere.core.DayText
import io.github.duong6003.imhere.core.PhotoKind
import io.github.duong6003.imhere.core.StreakRules
import io.github.duong6003.imhere.core.dayKey
import io.github.duong6003.imhere.friends.FriendsScreen
import io.github.duong6003.imhere.friends.FriendsViewModel
import io.github.duong6003.imhere.ui.LocalSkyBackdrop
import io.github.duong6003.imhere.ui.LocalStaticGlass
import io.github.duong6003.imhere.ui.AppMotionScale
import io.github.duong6003.imhere.ui.LocalAmbientPaused
import io.github.duong6003.imhere.ui.LocalPhotoTransition
import io.github.duong6003.imhere.ui.LocalReduceMotion
import io.github.duong6003.imhere.ui.Motion
import io.github.duong6003.imhere.ui.PhotoTransition
import io.github.duong6003.imhere.ui.TodayCameraKey
import io.github.duong6003.imhere.ui.VisualMotion
import io.github.duong6003.imhere.ui.animationScale
import io.github.duong6003.imhere.ui.rememberVisualMotion
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkyBackground
import io.github.duong6003.imhere.ui.SkySnapshot
import io.github.duong6003.imhere.ui.SkyTheme
import io.github.duong6003.imhere.ui.LocalFloatingTabSpace
import io.github.duong6003.imhere.ui.LocalMediaRevision
import io.github.duong6003.imhere.ui.rememberSky
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {
    private val attendance by viewModels<AttendanceViewModel>()
    private val friendsVm by viewModels<FriendsViewModel>()
    private val app get() = application as ImHereApplication

    override fun onResume() {
        super.onResume()
        app.refreshReminders()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleDestination(intent)
    }

    private fun handleDestination(intent: Intent) {
        val data = intent.data
        if (data?.scheme == "imhere" && data.host == "join") {
            val code = data.getQueryParameter("code").orEmpty()
            if (code.isNotBlank()) friendsVm.handleInviteDeepLink(code)
            return
        }
        val destination = AppDestination.from(intent) ?: return
        app.reminders.dismiss(intent.getStringExtra(ReminderScheduler.EXTRA_TAG))
        attendance.requestDestination(destination)
    }

    @OptIn(ExperimentalComposeUiApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) handleDestination(intent)
        attendance.onCaptureSaved = friendsVm::autoShareCapture
        val preferences = app.visualPreferences
        val motionScale = AppMotionScale(animationScale())
        val compose = ComposeView(this)
        compose.setParentCompositionContext(compose.createLifecycleAwareWindowRecomposer(motionScale, lifecycle))
        compose.setContent {
            var visual by remember { mutableStateOf(VisualPreferences.load(preferences)) }
            DisposableEffect(preferences) {
                val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
                    if (key == "sky" || key == "companion") visual = VisualPreferences.load(preferences)
                }
                preferences.registerOnSharedPreferenceChangeListener(listener)
                onDispose { preferences.unregisterOnSharedPreferenceChangeListener(listener) }
            }
            AttendanceApp(
                attendance = attendance,
                friendsVm = friendsVm,
                motion = rememberVisualMotion(motionScale),
                visual = visual,
                onVisualChange = { next ->
                    next.save(preferences)
                    visual = next
                },
                onSkyChange = { sky ->
                    val transparent = android.graphics.Color.TRANSPARENT
                    val bars = if (sky.isDark) SystemBarStyle.dark(transparent)
                        else SystemBarStyle.light(transparent, transparent)
                    enableEdgeToEdge(statusBarStyle = bars, navigationBarStyle = bars)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) window.isNavigationBarContrastEnforced = false
                },
            )
        }
        setContentView(compose)
    }
}

private sealed interface AppRoute {
    data object Home : AppRoute
    data object Camera : AppRoute
    data class Detail(val day: DayKey) : AppRoute
}


@Composable
private fun appTime(mode: Sky.Mode): Pair<Instant, ZoneId> {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    fun current() = Instant.now() to ZoneId.systemDefault()
    var clock by remember { mutableStateOf(current()) }
    DisposableEffect(context, owner) {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) { clock = current() }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
            addAction(Intent.ACTION_DATE_CHANGED)
        }
        ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) clock = current()
        }
        owner.lifecycle.addObserver(observer)
        onDispose {
            context.unregisterReceiver(receiver)
            owner.lifecycle.removeObserver(observer)
        }
    }
    LaunchedEffect(clock, mode) {
        val (time, zone) = clock
        val date = time.atZone(zone).toLocalDate()
        val midnight = date.plusDays(1).atStartOfDay(zone).toInstant()
        val next = if (mode.fixed != null) midnight else {
            // Update the palette at the sky boundary and at the end of its blend.
            listOf(5, 10, 16, 19).flatMap { hour ->
                val boundary = date.atTime(hour, 0).atZone(zone).toInstant()
                listOf(boundary, boundary.plusSeconds(23 * 60L))
            }.filter { it > time }.minOrNull() ?: midnight
        }
        delay(Duration.between(Instant.now(), next).toMillis().coerceAtLeast(1))
        clock = current()
    }
    return clock
}

@Composable
@OptIn(ExperimentalSharedTransitionApi::class)
private fun AttendanceApp(
    attendance: AttendanceViewModel,
    friendsVm: FriendsViewModel,
    motion: VisualMotion,
    visual: VisualPreferences,
    onVisualChange: (VisualPreferences) -> Unit,
    onSkyChange: (Sky) -> Unit,
) {
    val scope = rememberCoroutineScope()
    val (now, zone) = appTime(visual.sky)
    val todayKey = zone.dayKey(now)
    val store = attendance.store
    val tabState = rememberSaveableStateHolder()
    var tab by rememberSaveable { mutableStateOf(AppTab.Today) }
    LaunchedEffect(friendsVm.openFriendsTabEvent) {
        if (friendsVm.openFriendsTabEvent > 0) tab = AppTab.Friends
    }
    var selectedDay by rememberSaveable { mutableStateOf<DayKey?>(null) }
    var selectedPhoto by rememberSaveable { mutableStateOf(PhotoKind.checkIn) }
    var remindersOpen by rememberSaveable { mutableStateOf(false) }
    var checkingRetention by remember { mutableStateOf(false) }
    val busy = attendance.saving || attendance.backup.busy || checkingRetention || !attendance.canWrite
    var retentionConfirmation by rememberSaveable { mutableStateOf<Pair<Int, Int>?>(null) }
    val photoFile = remember(store) { store::photoPath }

    fun updateSettings(update: (AttendanceData) -> AttendanceData) {
        attendance.save("Không lưu được thay đổi. Thử lại nhé.", { store.updateSettings(update) })
    }

    fun setRetention(days: Int?) {
        updateSettings { it.copy(photoRetentionDays = days) }
    }

    fun chooseRetention(days: Int?) {
        if (days == null) {
            setRetention(null)
            return
        }
        if (busy) return
        checkingRetention = true
        scope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching { store.expiredPhotoDays(days, Instant.now(), zone) }
            }
            checkingRetention = false
            result.onSuccess { affected ->
                if (affected > 0) retentionConfirmation = days to affected else setRetention(days)
            }.onFailure { attendance.reportError("Không kiểm tra được ảnh cũ. Thử lại nhé.") }
        }
    }

    fun openDay(day: DayKey, photo: PhotoKind = PhotoKind.checkIn) {
        selectedPhoto = photo
        selectedDay = day
    }

    val companyGroup = friendsVm.activeCompanyGroup
    val snapshot = attendance.data?.let { raw ->
        if (companyGroup == null) raw
        else raw.copy(
            workStartHour = companyGroup.workStartHour,
            workStartMinute = companyGroup.workStartMinute,
            workEndHour = companyGroup.workEndHour,
            workEndMinute = companyGroup.workEndMinute,
        )
    }
    val target = attendance.capture.takeIf { attendance.canWrite }
    val day = selectedDay
    val route = when {
        target != null -> AppRoute.Camera
        day != null && snapshot?.checkins?.containsKey(day) == true -> AppRoute.Detail(day)
        else -> AppRoute.Home
    }
    val navigation = updateTransition(route, label = "Màn hình ảnh")
    val transitioning = navigation.currentState != route || navigation.isRunning
    val cameraVisible = route == AppRoute.Camera || navigation.currentState == AppRoute.Camera
    val detailVisible = route is AppRoute.Detail || navigation.currentState is AppRoute.Detail
    val feedback = attendance.captureFeedback
    var previousTarget by remember { mutableStateOf<CaptureTarget?>(null) }
    SideEffect { if (target != null) previousTarget = target }
    val cameraKey = if (cameraVisible) {
        (target ?: previousTarget)?.let { if (it.retake) it.day else TodayCameraKey }
    } else null
    val retention = snapshot?.photoRetentionDays
    LaunchedEffect(retention, todayKey, zone) {
        if (retention != null) attendance.prune(now, zone)
    }
    LaunchedEffect(snapshot, day) {
        if (snapshot != null && day != null && day !in snapshot.checkins) selectedDay = null
    }

    BackHandler(enabled = target == null && (day != null || remindersOpen)) {
        if (day != null) selectedDay = null else remindersOpen = false
    }

    val sky = rememberSky(visual.sky, now.atZone(zone).toLocalTime())
    val streak by produceState(0, snapshot, todayKey, zone) {
        value = withContext(Dispatchers.Default) { snapshot?.let { StreakRules.streak(it, now, zone) } ?: 0 }
    }
    val showTabs = snapshot != null && route == AppRoute.Home
    val barSky = if (route is AppRoute.Detail) Sky.Night else sky.sky
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val activity = checkNotNull(LocalActivity.current)
    val app = activity.application as ImHereApplication
    val requestNotifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
        app.refreshReminders()
    }
    fun openTodayCamera() {
        val data = attendance.data ?: return
        if (busy || attendance.capture != null || attendance.earlyCheckout != null) return
        val capture = TodayCapture.make(data, Instant.now(), ZoneId.systemDefault()) ?: return
        if (capture.needsConfirmation) attendance.confirmEarlyCheckout(capture.target)
        else attendance.openCapture(capture.target)
    }

    val destination = attendance.destination
    LaunchedEffect(destination, snapshot, busy) {
        if (destination == null || snapshot == null || busy) return@LaunchedEffect
        tab = AppTab.Today
        selectedDay = null
        remindersOpen = false
        retentionConfirmation = null
        attendance.requestDestination(null)
        if (destination == AppDestination.Capture) openTodayCamera()
    }
    LaunchedEffect(barSky) { onSkyChange(barSky) }

    AttendanceScenery(
        sky = sky,
        skyMode = visual.sky,
        time = now.atZone(zone).toLocalTime(),
        motion = motion,
        streak = streak,
        showsCelestialShowcase = tab == AppTab.Today && !cameraVisible && !detailVisible,
        detail = route is AppRoute.Detail && !transitioning,
        detailVisible = detailVisible,
        cameraVisible = cameraVisible,
        mediaRevision = attendance.thumbnailNamespace to attendance.mediaRevision,
        visibleTab = tab.takeIf { showTabs },
        onSelectTab = { next ->
            if (!transitioning && !attendance.backup.busy) {
                if (next != AppTab.Settings) remindersOpen = false
                if (next != AppTab.Today && tab == AppTab.Today) attendance.finishCaptureAnimation()
                tab = next
            }
        },
    ) {
        val onPickBackup = rememberBackupActions(attendance.backup)
        SharedTransitionLayout(Modifier.fillMaxSize()) {
            val shared = this
            navigation.AnimatedContent(
                modifier = Modifier.fillMaxSize(),
                transitionSpec = {
                    val duration = if (motion.reduced) 250 else 350
                    (fadeIn(tween(duration, easing = Motion.easeInOut)) togetherWith
                        fadeOut(tween(duration, easing = Motion.easeInOut))).using(null)
                },
            ) { screen ->
                val isDetail = screen is AppRoute.Detail
                val surface = if (isDetail) Modifier.background(Sky.detailBackground) else Modifier
                val semantics = if (screen != route) Modifier.semantics { hideFromAccessibility() } else Modifier
                SkyTheme(if (isDetail) Sky.Night else sky.sky) {
                    CompositionLocalProvider(
                        LocalPhotoTransition provides PhotoTransition(shared, this@AnimatedContent, cameraKey),
                        LocalStaticGlass provides (LocalStaticGlass.current || isDetail),
                    ) {
                        Box(Modifier.fillMaxSize().then(surface).then(semantics).safeDrawingPadding()) {
                            when (screen) {
                                AppRoute.Camera -> (target ?: previousTarget)?.let { capture ->
                                    SelfieScreen(
                                        target = capture,
                                        attendance = attendance,
                                        active = route == screen,
                                        originalTime = snapshot?.checkins?.get(capture.day)?.let {
                                            if (capture.kind == PhotoKind.checkOut) it.checkOut?.time else it.arrivalTime
                                        },
                                    )
                                }
                                is AppRoute.Detail -> if (snapshot != null) {
                                    DayDetailScreen(snapshot, screen.day, todayKey, zone, selectedPhoto, photoFile,
                                        active = route == screen,
                                        onSelectPhoto = { selectedPhoto = it },
                                        onClose = { selectedDay = null },
                                        onRetake = {
                                            val time = Instant.now()
                                            if (!busy && !transitioning) attendance.openCapture(
                                                CaptureTarget(it, screen.day, time, zone, retake = true),
                                            )
                                        },
                                    )
                                }
                                AppRoute.Home -> when {
                                    snapshot == null -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                        CircularProgressIndicator()
                                    }
                                    remindersOpen -> ReminderSettingsScreen(snapshot, !busy, ::updateSettings) { remindersOpen = false }
                                    else -> TabPages(tab, tabState) { page ->
                                        when (page) {
                                            AppTab.Today -> Box(Modifier.padding(bottom = LocalFloatingTabSpace.current)) {
                                                val workspaces = remember(friendsVm.approvedGroups) {
                                                    if (friendsVm.approvedGroups.isEmpty()) emptyList()
                                                    else listOf(null to "Cá nhân") + friendsVm.approvedGroups.map { it.id to it.name }
                                                }
                                                TodayScreen(
                                                    snapshot = snapshot,
                                                    zone = zone,
                                                    photoFile = photoFile,
                                                    companion = visual.companion,
                                                    captureFeedback = feedback,
                                                    captureTransitioning = transitioning,
                                                    captureInFlight = cameraVisible || attendance.earlyCheckout != null,
                                                    enabled = page == tab && !busy && !transitioning,
                                                    onCaptureAnimated = attendance::finishCaptureAnimation,
                                                    onFirstCheckIn = {
                                                        if (Build.VERSION.SDK_INT >= 33) scope.launch {
                                                            delay(Motion.firstCheckInPromptDelay)
                                                            lifecycle.currentStateFlow.first { it == Lifecycle.State.RESUMED }
                                                            if (activity.canAskForNotifications()) {
                                                                activity.notificationPrompted = true
                                                                requestNotifications.launch(Manifest.permission.POST_NOTIFICATIONS)
                                                            }
                                                        }
                                                    },
                                                    onOpenPhoto = ::openDay,
                                                    onHold = { if (!transitioning) openTodayCamera() },
                                                    onAction = { action ->
                                                        attendance.save("Không lưu được thay đổi. Thử lại nhé.", {
                                                            store.apply(action, Instant.now(), ZoneId.systemDefault())
                                                        })
                                                    },
                                                    workspaces = workspaces,
                                                    activeWorkspaceId = friendsVm.activeWorkspaceGroupId,
                                                    onSelectWorkspace = { gid ->
                                                        friendsVm.selectWorkspaceGroup(gid)
                                                        attendance.switchWorkspace(gid)
                                                    },
                                                )
                                            }
                                            AppTab.Friends -> FriendsScreen(
                                                friendsVm = friendsVm,
                                                now = now,
                                                zone = zone,
                                                defaultWorkStartHour = snapshot.workStartHour,
                                                defaultWorkStartMinute = snapshot.workStartMinute,
                                            )
                                            AppTab.History -> HistoryScreen(snapshot, now, zone, photoFile, visual.companion) {
                                                if (page == tab && !transitioning) openDay(it)
                                            }
                                            AppTab.Settings -> SettingsScreen(
                                                snapshot, page == tab && !busy, visual, onVisualChange, ::updateSettings, ::chooseRetention,
                                                attendance.backup, onPickBackup,
                                            ) { remindersOpen = true }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        retentionConfirmation?.let { (days, affected) ->
            AlertDialog(
                onDismissRequest = { retentionConfirmation = null },
                title = { Text("Xoá ảnh của $affected ngày cũ hơn $days ngày?") },
                text = { Text("Ảnh đã xoá không lấy lại được. Giờ vào, giờ ra và chuỗi ngày vẫn giữ nguyên.") },
                confirmButton = {
                    TextButton(onClick = {
                        retentionConfirmation = null
                        setRetention(days)
                    }) { Text("Xoá ảnh") }
                },
                dismissButton = { TextButton(onClick = { retentionConfirmation = null }) { Text("Huỷ") } },
            )
        }

        attendance.earlyCheckout?.takeIf { attendance.canWrite }?.let { checkout ->
            AlertDialog(
                onDismissRequest = attendance::cancelEarlyCheckout,
                title = { Text("Ra về lúc ${DayText.clock(checkout.time, checkout.zone)}?") },
                confirmButton = {
                    TextButton(onClick = {
                        attendance.confirmEarlyCheckout(null)
                        attendance.openCapture(checkout.copy(time = Instant.now()))
                    }) { Text("Ra về") }
                },
                dismissButton = { TextButton(onClick = attendance::cancelEarlyCheckout) { Text("Huỷ") } },
            )
        }

        attendance.recoveryMessage?.let { message ->
            AlertDialog(
                onDismissRequest = attendance::dismissRecovery,
                title = { Text("Kho chấm công") },
                text = { Text(message) },
                confirmButton = {
                    TextButton(onClick = {
                        if (attendance.canWrite) attendance.dismissRecovery() else attendance.load()
                    }) { Text(if (attendance.canWrite) "Đã hiểu" else "Thử lại") }
                },
            )
        }

        attendance.error?.let { message ->
            AlertDialog(
                onDismissRequest = attendance::dismissError,
                title = { Text("Chấm công") },
                text = { Text(message) },
                confirmButton = { TextButton(onClick = attendance::dismissError) { Text("Đóng") } },
            )
        }
    }
}
@Composable
private fun AttendanceScenery(
    sky: SkySnapshot,
    skyMode: Sky.Mode,
    time: LocalTime,
    motion: VisualMotion,
    streak: Int,
    showsCelestialShowcase: Boolean,
    detail: Boolean,
    detailVisible: Boolean,
    cameraVisible: Boolean,
    mediaRevision: Pair<Any, Int>,
    visibleTab: AppTab?,
    onSelectTab: (AppTab) -> Unit,
    content: @Composable () -> Unit,
) {
    val skyBackdrop = rememberLayerBackdrop()
    val staticTabContent = visibleTab == AppTab.History || visibleTab == AppTab.Settings || visibleTab == AppTab.Friends
    val staticGlass = staticTabContent || detailVisible || cameraVisible
    val staticSky = motion.ambientPaused || staticGlass
    val density = LocalDensity.current
    var tabHeight by remember { mutableStateOf(68.dp) }

    SkyTheme(if (detail) Sky.Night else sky.sky) {
        CompositionLocalProvider(
            LocalSkyBackdrop provides skyBackdrop,
            LocalReduceMotion provides motion.reduced,
            LocalAmbientPaused provides motion.ambientPaused,
            LocalStaticGlass provides staticGlass,
            LocalFloatingTabSpace provides tabHeight + 8.dp,
            LocalMediaRevision provides mediaRevision,
        ) {
            Box(Modifier.fillMaxSize()) {
                if (detail) {
                    Box(Modifier.matchParentSize().background(Sky.detailBackground))
                } else {
                    val needsBackdrop = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !staticGlass
                    val backdrop = if (needsBackdrop) Modifier.layerBackdrop(skyBackdrop) else Modifier
                    SkyBackground(skyMode, Modifier.matchParentSize().then(backdrop), streak,
                        showsCelestialShowcase = showsCelestialShowcase, paused = staticSky, time = time)
                }
                content()
                if (visibleTab != null) {
                    Box(Modifier.matchParentSize().safeDrawingPadding().padding(bottom = 8.dp),
                        contentAlignment = Alignment.BottomCenter) {
                        FloatingTabs(visibleTab, onSelectTab, Modifier.onSizeChanged {
                            tabHeight = with(density) { it.height.toDp() }
                        })
                    }
                }
            }
        }
    }
}
