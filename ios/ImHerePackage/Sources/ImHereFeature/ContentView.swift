import SwiftUI
import WidgetKit

public struct ContentView: View {
    @State private var store: AttendanceStore
    @State private var friendsService = SupabaseFriendsService()
    @State private var tab: Int
    @State private var autoSky: Sky
    @State private var todayStart: Date
    /// Tăng mỗi lần mở app từ widget để màn Hôm nay mở camera.
    @State private var captureRequest = 0
    @AppStorage("skyMode") private var skyMode = Sky.Mode.auto
    @AppStorage(Companion.storageKey) private var companion = Companion.dom
    @AppStorage(SharedStorage.dismissedCareKey) private var dismissedCareDays = ""
    @Environment(\.scenePhase) private var scenePhase

    private let reminderService = ReminderService()
    private let clock: AppClock
    private let isDemo: Bool
    private let useDemoVideo: Bool
    private let settingsDefaults: UserDefaults

    public init() {
        #if DEBUG
        let defaults = UserDefaults.standard
        let hourOverride = defaults.object(forKey: "skyHour") != nil
            ? defaults.integer(forKey: "skyHour")
            : nil
        let initialTab = defaults.integer(forKey: "tab")
        let useDemo = defaults.bool(forKey: "demoData")
        let demoDefaults = useDemo ? UserDefaults(suiteName: "io.github.duong6003.imhere.demo") : nil
        let useDemoVideo = useDemo && defaults.bool(forKey: "demoVideo")
        let demoToday = DemoData.TodayMode(argument: defaults.string(forKey: "demoToday"))
        let appClock = AppClock(hourOverride: hourOverride)
        let initialNow = appClock.now(calendar: .current)
        let attendanceStore = useDemo
            ? DemoData.makeStore(now: initialNow, todayMode: demoToday, backupDefaults: demoDefaults)
            : AttendanceStore()
        #else
        let initialTab = 0
        let useDemo = false
        let demoDefaults: UserDefaults? = nil
        let useDemoVideo = false
        let appClock = AppClock(hourOverride: nil)
        let initialNow = appClock.now(calendar: .current)
        let attendanceStore = AttendanceStore()
        #endif

        let calendar = attendanceStore.calendar
        self.clock = appClock
        self.isDemo = useDemo
        self.useDemoVideo = useDemoVideo
        settingsDefaults = demoDefaults ?? .standard
        _skyMode = AppStorage(wrappedValue: .auto, "skyMode", store: settingsDefaults)
        _companion = AppStorage(wrappedValue: .dom, Companion.storageKey, store: settingsDefaults)
        _dismissedCareDays = AppStorage(wrappedValue: "", SharedStorage.dismissedCareKey, store: settingsDefaults)
        _tab = State(initialValue: initialTab)
        _store = State(initialValue: attendanceStore)
        _autoSky = State(initialValue: Sky.forHour(calendar.component(.hour, from: initialNow)))
        _todayStart = State(initialValue: calendar.startOfDay(for: initialNow))

        if !useDemo {
            let service = reminderService
            attendanceStore.onChange = { data in
                WidgetCenter.shared.reloadTimelines(ofKind: TodayWidget.kind)
                Task {
                    await service.reschedule(
                        for: data,
                        now: appClock.now(calendar: calendar),
                        calendar: calendar
                    )
                }
            }
        }
    }

    private var sky: Sky {
        skyMode.fixed ?? autoSky
    }

    public var body: some View {
        // P2-23: không bọc TabView bằng TimelineView mỗi phút và không truyền `\.now` vào environment.
        // Chỉ đổi state khi qua mốc khung trời (4 lần/ngày) hoặc qua nửa đêm (1 lần/ngày).
        // M7: bỏ .animation ở gốc để không kéo theo mọi thay đổi khác; chỉ SkyBackground animate khi đổi skyMode.
        TabView(selection: $tab) {
            Tab("Hôm nay", systemImage: "sun.max.fill", value: 0) {
                TodayView(
                    captureRequest: captureRequest,
                    onFirstCheckIn: requestNotificationsAndReschedule,
                    onOpenSettings: { tab = 3 }
                )
            }
            Tab("Bạn bè", systemImage: "person.2.fill", value: 1) {
                FriendsView()
            }
            Tab("Lịch sử", systemImage: "square.grid.3x3.fill", value: 2) {
                HistoryView()
            }
            Tab("Cài đặt", systemImage: "gearshape", value: 3) {
                SettingsView(onEnableReminders: requestNotificationsAndReschedule)
            }
        }
        .defaultAppStorage(settingsDefaults)
        .environment(store)
        .environment(friendsService)
        .environment(\.sky, sky)
        .environment(\.todayStart, todayStart)
        .environment(\.clock, clock)
        .tint(sky.accent)
        .preferredColorScheme(sky.isDark ? .dark : .light)
        .task {
            #if DEBUG
            if useDemoVideo {
                await DemoData.populateDemoVideos(in: store, now: clock.now(calendar: store.calendar))
            }
            #endif
            if !isDemo {
                await reminderService.reschedule(
                    for: store.data,
                    now: clock.now(calendar: store.calendar),
                    calendar: store.calendar
                )
            }
            pruneExpiredPhotos()
            // Theo dõi qua mốc khung trời / nửa đêm mà không làm TabView vẽ lại mỗi phút.
            while !Task.isCancelled {
                let sleepSeconds = secondsUntilNextMinute()
                try? await Task.sleep(for: .seconds(sleepSeconds))
                guard !Task.isCancelled else { break }
                refreshDayAndSkyIfNeeded()
            }
        }
        .onOpenURL { url in
            if url.scheme?.lowercased() == "imhere" && url.host?.lowercased() == "join" {
                tab = 1
                Task { await friendsService.handleInviteDeepLink(url) }
                return
            }
            guard url == TodayWidget.captureURL || url == TodayWidget.todayURL else { return }
            tab = 0
            if url == TodayWidget.captureURL { captureRequest += 1 }
        }
        .onChange(of: friendsService.openFriendsTabEvent) {
            if friendsService.openFriendsTabEvent > 0 { tab = 1 }
        }
        .onChange(of: todayStart, initial: true) {
            let recent = CarePrompt.recentDismissedKeys(in: dismissedCareDays, today: todayStart, calendar: store.calendar)
            let value = recent.joined(separator: ",")
            if value != dismissedCareDays { dismissedCareDays = value }
        }
        .onChange(of: [companion.rawValue, skyMode.rawValue, dismissedCareDays], initial: true) {
            guard !isDemo, let defaults = SharedStorage.defaults else { return }
            let preferences = [
                Companion.storageKey: companion.rawValue,
                "skyMode": skyMode.rawValue,
                SharedStorage.dismissedCareKey: dismissedCareDays,
            ]
            guard preferences.contains(where: { defaults.string(forKey: $0.key) != $0.value }) else { return }
            for (key, value) in preferences {
                defaults.set(value, forKey: key)
            }
            WidgetCenter.shared.reloadTimelines(ofKind: TodayWidget.kind)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            refreshDayAndSkyIfNeeded()
            guard !isDemo else { return }
            Task {
                await reminderService.reschedule(
                    for: store.data,
                    now: clock.now(calendar: store.calendar),
                    calendar: store.calendar
                )
            }
        }
    }

    private func refreshDayAndSkyIfNeeded() {
        let now = clock.now(calendar: store.calendar)
        let newSky = Sky.forHour(store.calendar.component(.hour, from: now))
        if newSky != autoSky {
            autoSky = newSky
        }
        let newTodayStart = store.calendar.startOfDay(for: now)
        if newTodayStart != todayStart {
            todayStart = newTodayStart
            pruneExpiredPhotos()
        }
    }

    /// Dọn ảnh quá hạn theo Cài đặt: lúc mở app và mỗi khi sang ngày mới.
    private func pruneExpiredPhotos() {
        ThumbnailCache.shared.forget(store.pruneExpiredPhotos(today: clock.now(calendar: store.calendar)))
    }

    private func secondsUntilNextMinute() -> Double {
        let second = Calendar.current.component(.second, from: .now)
        return Double(max(1, 60 - second))
    }

    private func requestNotificationsAndReschedule() {
        guard !isDemo else { return }
        Task {
            let granted = await reminderService.requestAuthorization()
            if granted {
                await reminderService.reschedule(
                    for: store.data,
                    now: clock.now(calendar: store.calendar),
                    calendar: store.calendar
                )
            }
        }
    }
}
