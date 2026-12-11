import Foundation
import Testing
@testable import ImHereFeature

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
    return calendar
}()

private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? .distantPast
}

@Suite("App Group migration")
@MainActor
struct DataURLMigrationTests {
    private let root = FileManager.default.temporaryDirectory
        .appending(path: "imin-migrate-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var legacy: URL { root.appending(path: "support/ImHere/attendance.json") }
    private var shared: URL { root.appending(path: "group/ImHere/attendance.json") }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ url: URL) throws -> String {
        String(decoding: try Data(contentsOf: url), as: UTF8.self)
    }

    @Test func withoutAppGroupKeepsLegacyFile() {
        #expect(AttendanceStore.resolveDataURL(legacy: legacy, shared: nil, fileManager: .default) == legacy)
    }

    @Test func copiesLegacyFileOnceAndKeepsTheOriginal() throws {
        try write("old", to: legacy)
        let resolved = AttendanceStore.resolveDataURL(legacy: legacy, shared: shared, fileManager: .default)
        #expect(resolved == shared)
        #expect(try read(shared) == "old")
        #expect(try read(legacy) == "old")
    }

    @Test func neverOverwritesExistingSharedFile() throws {
        try write("old", to: legacy)
        try write("new", to: shared)
        let resolved = AttendanceStore.resolveDataURL(legacy: legacy, shared: shared, fileManager: .default)
        #expect(resolved == shared)
        #expect(try read(shared) == "new")
    }

    @Test func freshInstallUsesSharedFile() {
        #expect(AttendanceStore.resolveDataURL(legacy: legacy, shared: shared, fileManager: .default) == shared)
    }
}

@Suite("WidgetSnapshot")
struct WidgetSnapshotTests {
    private func data(checkIns: [(day: Int, inHour: Int, inMinute: Int, out: (Int, Int)?)]) -> AttendanceData {
        var data = AttendanceData()
        for item in checkIns {
            let checkOut = item.out.map { CheckOut(time: date(item.day, $0.0, $0.1)) }
            data.checkins[calendar.dayKey(for: date(item.day, 12))] = CheckIn(
                time: date(item.day, item.inHour, item.inMinute), photoFile: "x.jpg", checkOut: checkOut
            )
        }
        return data
    }

    @Test func lockScreenShowsMissingCheckIn() {
        let snapshot = WidgetSnapshot.make(data: data(checkIns: [(8, 8, 50, (17, 30))]), now: date(9, 8), calendar: calendar)
        #expect(snapshot.headline == "Chưa có mặt")
        #expect(!snapshot.isDoneToday)
        #expect(snapshot.streak == 1)
    }

    @Test func checkedInShowsArrival() {
        let snapshot = WidgetSnapshot.make(data: data(checkIns: [(8, 8, 50, (17, 30)), (9, 8, 44, nil)]), now: date(9, 10), calendar: calendar)
        #expect(snapshot.headline == "Vào 8:44")
        #expect(snapshot.isDoneToday)
        #expect(snapshot.streak == 2)
        #expect(snapshot.workingSince == date(9, 8, 44))
        #expect(snapshot.workEnd == date(9, 18))
        #expect(snapshot.workInterval == date(9, 8, 44)...date(9, 18))
        #expect(snapshot.flame == .half(.missingOut, isToday: true))
    }

    @Test func checkedOutShowsBothTimes() {
        let snapshot = WidgetSnapshot.make(data: data(checkIns: [(9, 8, 44, (17, 46))]), now: date(9, 18), calendar: calendar)
        #expect(snapshot.headline == "Đã ra về")
        #expect(snapshot.workingSince == nil)
        #expect(snapshot.workInterval == nil)
        #expect(snapshot.lockDetail == "8:44 → 17:46")
    }
}
