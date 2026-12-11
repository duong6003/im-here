import SwiftUI

/// Màn Lịch sử (Hướng B): tiêu đề + pill streak, thẻ tóm tắt nhịp tháng và thẻ từng tháng bo đồng tâm.
/// Chỉ đọc `todayStart` (không vẽ lại mỗi phút — P2-23).
struct HistoryView: View {
    @Environment(AttendanceStore.self) private var store
    @Environment(\.sky) private var sky
    @Environment(\.todayStart) private var todayStart
    @Environment(\.dynamicTypeSize) private var typeSize

    @Namespace private var detailNamespace
    @State private var selectedDay: DaySelection?
    @State private var history: Snapshot?
    #if DEBUG
    @State private var didAutoOpenDemoDetail = false
    #endif

    private struct Request: Equatable, Sendable {
        let data: AttendanceData
        let today: Date
        let calendar: Calendar
    }

    private struct Snapshot: Sendable {
        let request: Request
        let months: [HistoryMonth]
        let summary: HistorySummary
        let streak: Int
        let bestStreak: Int
        let flame: StreakFlameState

        init(_ request: Request) {
            self.request = request
            let (data, today, calendar) = (request.data, request.today, request.calendar)
            months = HistoryPlan.months(data: data, today: today, calendar: calendar)
            summary = HistoryPlan.summary(data: data, today: today, calendar: calendar)
            streak = StreakRules.streak(data, today: today, calendar: calendar)
            bestStreak = StreakRules.bestStreak(data, today: today, calendar: calendar)
            flame = StreakRules.flameState(data, today: today, calendar: calendar)
        }
    }

    var body: some View {
        let request = Request(data: store.data, today: todayStart, calendar: store.calendar)
        let snapshot = history?.request == request ? history : nil
        ZStack {
            SkyBackground()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    headerRow(snapshot)
                        .padding(.horizontal, 4)

                    if let snapshot {
                        MonthSummaryCard(summary: snapshot.summary)

                        if snapshot.months.isEmpty {
                            Text("Lần có mặt đầu tiên sẽ hiện ở đây.")
                                .font(.body)
                                .foregroundStyle(sky.inkSecondary)
                                .padding(.horizontal, 4)
                                .padding(.top, 16)
                        } else {
                            ForEach(snapshot.months) { month in
                                MonthGrid(month: month, detailNamespace: detailNamespace) { selectedDay = $0 }
                            }
                        }
                    } else {
                        ProgressView("Đang tải lịch sử")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 16)
                    }
                }
                .foregroundStyle(sky.ink)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .task(id: request) {
            guard history?.request != request else { return }
            let calculation = Task.detached(priority: .userInitiated) { Snapshot(request) }
            let snapshot = await withTaskCancellationHandler {
                await calculation.value
            } onCancel: {
                calculation.cancel()
            }
            if !Task.isCancelled { history = snapshot }
        }
        .dayDetailSheet($selectedDay, namespace: detailNamespace)
        #if DEBUG
        .onChange(of: store.data) { _, _ in
            autoOpenDemoDetailIfNeeded()
        }
        .onAppear {
            autoOpenDemoDetailIfNeeded()
        }
        #endif
    }

    #if DEBUG
    private func autoOpenDemoDetailIfNeeded() {
        guard !didAutoOpenDemoDetail,
              UserDefaults.standard.bool(forKey: "demoDetail"),
              selectedDay == nil
        else { return }
        let latestVideoKey = store.data.checkins.keys
            .filter { store.hasVideo(for: $0) }
            .sorted(by: >)
            .first
        if let latestVideoKey {
            didAutoOpenDemoDetail = true
            selectedDay = DaySelection(dayKey: latestVideoKey)
        }
    }
    #endif

    private func headerRow(_ snapshot: Snapshot?) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))

        return layout {
            Text("Lịch sử")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(sky.ink)

            if !typeSize.isAccessibilitySize {
                Spacer(minLength: 8)
            }

            if let snapshot {
                StreakPill(streak: snapshot.streak, flame: snapshot.flame, bestStreak: snapshot.bestStreak)
            }
        }
    }
}
