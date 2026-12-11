import SwiftUI
import WidgetKit

/// Chỗ lưu dùng chung giữa app và widget (App Group).
public enum SharedStorage {
    public static let appGroupID = "group.io.github.duong6003.imhere"
    static let dismissedCareKey = "dismissedCareDayKeys"
    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroupID) }

    /// `nil` khi bản build không có App Group (ví dụ chạy test).
    static var dataURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appending(path: "ImHere", directoryHint: .isDirectory)
            .appending(path: "attendance.json", directoryHint: .notDirectory)
    }

    /// Widget chỉ đọc: thiếu hoặc hỏng file thì coi như chưa có dữ liệu (việc đổi tên file hỏng để app làm).
    static func loadData() -> AttendanceData {
        guard let url = dataURL,
              let raw = try? Data(contentsOf: url),
              let data = try? JSONDecoder().decode(AttendanceData.self, from: raw)
        else { return AttendanceData() }
        return data
    }
}

/// Nội dung widget màn hình khoá cho một thời điểm.
struct WidgetSnapshot: Equatable, Sendable {
    let headline: String
    let streak: Int
    /// Hôm nay đã có mặt (đã vào hoặc đã ra về).
    let isDoneToday: Bool
    var flame: StreakFlameState = .empty
    /// Giờ vào khi đang làm (chưa ra về): vòng tròn màn hình khoá chạy từ đây tới `workEnd`.
    var workingSince: Date? = nil
    var workEnd: Date? = nil
    /// Dòng 2 của widget chữ nhật trên màn hình khoá (sau chuỗi ngày).
    var lockDetail: String? = nil

    var workInterval: ClosedRange<Date>? {
        guard let workingSince, let workEnd, workingSince < workEnd else { return nil }
        return workingSince...workEnd
    }

    static func make(data: AttendanceData, now: Date, calendar: Calendar) -> WidgetSnapshot {
        let state = TodayState.make(data: data, now: now, calendar: calendar)
        let streak = StreakRules.streak(data, today: now, calendar: calendar)
        let flame = StreakRules.flameState(data, today: now, calendar: calendar)
        let checkIn = data.checkins[calendar.dayKey(for: now)]
        switch state.kind {
        case .checkedOut:
            let arrival = checkIn?.arrivalTime.map { DayText.clock($0, calendar: calendar) } ?? ""
            let leave = checkIn?.checkOut.map { DayText.clock($0.time, calendar: calendar) } ?? ""
            let span = "\(arrival) → \(leave)"
            return WidgetSnapshot(headline: "Đã ra về", streak: streak, isDoneToday: true, flame: flame, lockDetail: span)
        case .checkedIn:
            let workEnd = calendar.date(bySettingHour: data.workEndHour, minute: data.workEndMinute, second: 0, of: now)
            return WidgetSnapshot(
                headline: "Vào \(state.bigDisplay)", streak: streak, isDoneToday: true, flame: flame,
                workingSince: checkIn?.arrivalTime, workEnd: workEnd
            )
        case .off:
            return WidgetSnapshot(headline: "Hôm nay nghỉ", streak: streak, isDoneToday: false, flame: flame)
        case .notWorkDay:
            return WidgetSnapshot(headline: "Ngày nghỉ", streak: streak, isDoneToday: false, flame: flame)
        case .beforeStart, .late, .firstDay:
            return WidgetSnapshot(headline: "Chưa có mặt", streak: streak, isDoneToday: false, flame: flame)
        }
    }

    static let preview = WidgetSnapshot(
        headline: "Vào 8:44", streak: 5, isDoneToday: true, flame: .half(.missingOut, isToday: true),
        workingSince: Calendar.current.date(bySettingHour: 8, minute: 44, second: 0, of: .now),
        workEnd: Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now)
    )
}

struct TodayWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let home: HomeWidgetContent
    var companion: Companion = .dom
    var skyMode: Sky.Mode = .auto
}

struct TodayTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayWidgetEntry {
        TodayWidgetEntry(
            date: .now, snapshot: .preview,
            home: HomeWidgetContent(headline: "Vào 8:44", detail: "Tan làm lúc 18:00", mood: .happy)
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayWidgetEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            let makeEntry = entryBuilder(data: SharedStorage.loadData(), calendar: .current)
            completion(makeEntry(.now))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayWidgetEntry>) -> Void) {
        let calendar = Calendar.current
        let data = SharedStorage.loadData()
        let makeEntry = entryBuilder(data: data, calendar: calendar)
        let first = makeEntry(.now)
        let dates = HomeWidgetContent.timelineDates(data: data, now: first.date, calendar: calendar, skyMode: first.skyMode)
        completion(Timeline(entries: [first] + dates.dropFirst().map(makeEntry), policy: .atEnd))
    }

    private func entryBuilder(data: AttendanceData, calendar: Calendar) -> (Date) -> TodayWidgetEntry {
        let defaults = SharedStorage.defaults
        let companion = defaults?.string(forKey: Companion.storageKey).flatMap(Companion.init(rawValue:)) ?? .dom
        let skyMode = defaults?.string(forKey: "skyMode").flatMap(Sky.Mode.init(rawValue:)) ?? .auto
        let dismissed = CarePrompt.dismissedKeys(in: defaults?.string(forKey: SharedStorage.dismissedCareKey) ?? "")
        return { date in
            TodayWidgetEntry(
                date: date,
                snapshot: WidgetSnapshot.make(data: data, now: date, calendar: calendar),
                home: HomeWidgetContent.make(
                    data: data, now: date, calendar: calendar,
                    sky: Sky.current(mode: skyMode, at: date, calendar: calendar), dismissedKeys: dismissed
                ),
                companion: companion, skyMode: skyMode
            )
        }
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    let entry: TodayWidgetEntry

    private var snapshot: WidgetSnapshot { entry.snapshot }
    private var home: HomeWidgetContent { entry.home }
    private var sky: Sky { Sky.current(mode: entry.skyMode, at: entry.date) }
    private var animates: Bool { !reduceMotion && !luminanceReduced }

    var body: some View {
        content
            .environment(\.sky, sky)
            .widgetURL((family == .systemSmall || family == .systemMedium) && home.destination == .today
                ? TodayWidget.todayURL : TodayWidget.captureURL)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        default: homeWidget(wide: family == .systemMedium)
        }
    }

    private func homeWidget(wide: Bool) -> some View {
        HStack(spacing: wide ? 18 : 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 4) {
                    streakLabel(wide: wide)
                    Spacer(minLength: 0)
                    if !wide { companion(size: 38) }
                }
                Spacer(minLength: 2)
                Text(home.headline)
                    .font(wide ? .title2 : .title3)
                    .fontWeight(.bold)
                    .fontDesign(.rounded)
                    .foregroundStyle(sky.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.opacity)
                detailLabel
                if !wide && snapshot.isDoneToday && !home.isRestDay {
                    workProgress
                        .progressViewStyle(.linear)
                        .labelsHidden()
                        .accessibilityHidden(true)
                }
            }
            if wide {
                VStack(spacing: 7) {
                    companion(size: 52)
                    if snapshot.isDoneToday && !home.isRestDay {
                        workProgress.progressViewStyle(.linear).labelsHidden()
                    }
                }
                .frame(width: 72)
                .padding(11)
                .background(sky.ink.opacity(0.07), in: .rect(cornerRadius: 21))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(animates ? .easeInOut(duration: 0.36) : nil, value: home)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chuỗi \(snapshot.streak) ngày. \(home.headline). \(home.detail)")
        .accessibilityHint(home.accessibilityHint)
        .containerBackground(for: .widget) { widgetSky }
    }

    private func streakLabel(wide: Bool) -> some View {
        HStack(spacing: 4) {
            let bounce = snapshot.streak * 2 + (snapshot.flame == .full ? 1 : 0)
            StreakFlame(state: snapshot.flame, bounceCount: animates ? bounce : 0)
                .widgetAccentable()
                .animation(animates ? .spring(duration: 0.44, bounce: 0.18) : nil, value: snapshot.flame)
            Text(wide ? "\(snapshot.streak) ngày" : "\(snapshot.streak)")
                .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(sky.ink)
                .contentTransition(animates ? .numericText(value: Double(snapshot.streak)) : .opacity)
                .animation(animates ? .spring(duration: 0.38) : nil, value: snapshot.streak)
                .lineLimit(1)
        }
    }

    private var detailLabel: some View {
        Label {
            Text(home.detail)
        } icon: {
            if home.destination != .today { Image(systemName: "camera.fill").widgetAccentable() }
        }
        .labelStyle(.titleAndIcon)
        .font(.system(.footnote, design: .rounded, weight: home.destination == .today ? .medium : .semibold))
        .foregroundStyle(home.destination == .today ? sky.inkSecondary : sky.accentText)
        .lineLimit(2)
    }

    @ViewBuilder private func companion(size: CGFloat) -> some View {
        if entry.companion.isVisible && renderingMode == .fullColor {
            CompanionView(sky: sky, mood: home.mood, size: size, kind: entry.companion, isStatic: true)
                .id(home.mood)
                .transition(.opacity)
        } else {
            Image(systemName: home.isRestDay ? "moon.zzz.fill" : sky.symbolName)
                .font(.system(size: size * 0.55))
                .foregroundStyle(sky.inkSecondary)
                .widgetAccentable()
        }
    }

    private var widgetSky: some View {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: entry.date)
        let hour = entry.skyMode.fixed?.representativeHour ?? (Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60)
        let colors = Sky.colors(mode: entry.skyMode, at: entry.date)
        return ZStack {
            SkyMesh(colors: colors)
            SkyAtmosphereLayer(sky: sky, hourFloat: hour, streak: snapshot.streak, paused: true, showsCelestialShowcase: true)
        }
        .animation(animates ? .easeInOut(duration: 0.65) : nil, value: sky)
    }

    private var workProgress: some View {
        Group {
            if let interval = snapshot.workInterval {
                ProgressView(timerInterval: interval, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            } else {
                ProgressView(value: snapshot.isDoneToday ? 1 : 0) { EmptyView() }
            }
        }
        .tint(sky.accentText)
        .widgetAccentable()
    }

    /// Vòng tròn: trống khi chưa có mặt, tự chạy từ giờ vào tới giờ tan, đầy khi đã ra về. Chuỗi ngày ở giữa.
    private var circular: some View {
        Group {
            if let interval = snapshot.workInterval {
                ProgressView(timerInterval: interval, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    flame
                }
            } else {
                Gauge(value: snapshot.isDoneToday ? 1 : 0) {
                    EmptyView()
                } currentValueLabel: {
                    flame
                }
            }
        }
        .progressViewStyle(.circular)
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(sky.accent)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.headline). Chuỗi \(snapshot.streak) ngày")
        .containerBackground(for: .widget) {}
    }

    private var flame: some View {
        VStack(spacing: 0) {
            Image(systemName: snapshot.streak == 0 ? "flame" : "flame.fill")
                .font(.system(size: 12, weight: .semibold))
            Text("\(snapshot.streak)")
                .font(.system(.caption2, design: .rounded, weight: .bold).monospacedDigit())
                .contentTransition(animates ? .numericText(value: Double(snapshot.streak)) : .opacity)
        }
    }

    /// Hai dòng nhỏ: chuỗi ngày; giờ vào và giờ tan (hoặc vào → ra, hoặc trạng thái hôm nay).
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("\(snapshot.streak) ngày", systemImage: "flame.fill")
                .font(.headline)
                .widgetAccentable()
            Text(rectangularTime)
                .font(.subheadline)
        }
        .fontDesign(.rounded)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .containerBackground(for: .widget) {}
    }

    private var rectangularTime: String {
        if let end = snapshot.workEnd { return "\(snapshot.headline) · tan \(DayText.clock(end, calendar: .current))" }
        return snapshot.lockDetail ?? snapshot.headline
    }

    /// Dòng chữ phía trên đồng hồ.
    private var inline: some View {
        Label("\(snapshot.streak) · \(snapshot.headline)", systemImage: "flame.fill")
    }
}

/// Widget "Hôm nay": màn hình chính (nhỏ, vừa) và màn hình khoá (tròn, chữ nhật, một dòng).
public struct TodayWidget: Widget {
    public static let kind = "TodayWidget"
    /// App nhận link này trong `onOpenURL` để mở camera có mặt / ra về.
    public static let captureURL = URL(string: "imin://capture")
    public static let todayURL = URL(string: "imin://today")

    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: TodayTimelineProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Hôm nay")
        .description("Đã có mặt chưa và chuỗi ngày của bạn. Chạm để chụp.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
