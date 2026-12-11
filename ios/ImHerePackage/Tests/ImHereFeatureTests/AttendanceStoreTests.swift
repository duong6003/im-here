import AVFoundation
import Foundation
import Testing
import UIKit
@testable import ImHereFeature

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
        ?? .distantPast
}

private func makeImage(width: Int, height: Int) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
    return renderer.image { context in
        UIColor.systemOrange.setFill()
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
}

@MainActor
@Suite("AttendanceStore")
final class AttendanceStoreTests {
    private let wed = date(2026, 12, 9, 8, 37)
    /// Thư mục tạm riêng cho mỗi test (Swift Testing tạo instance mới cho từng @Test), xoá khi xong.
    private let rootURL = FileManager.default.temporaryDirectory
        .appending(path: "ImHereTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit {
        try? FileManager.default.removeItem(at: rootURL)
    }

    private func path(_ name: String) -> String {
        rootURL.appending(path: name).path(percentEncoded: false)
    }

    @Test func startsWithDefaultsWhenNoFile() {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(store.data == AttendanceData())
        #expect(store.streak(today: wed) == 0)
    }

    @Test func checkInWritesPhotoAndJSON() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 200, height: 100), at: wed)

        #expect(store.isCheckedIn(on: wed))
        #expect(store.streak(today: wed) == 1)
        let checkIn = try #require(store.data.checkins["2026-12-09"])
        #expect(checkIn.photoFile == "2026-12-09.jpg")
        #expect(checkIn.time == wed)

        let photoURL = store.photoURL(for: "2026-12-09")
        #expect(photoURL.lastPathComponent == "2026-12-09.jpg")
        #expect(FileManager.default.fileExists(atPath: photoURL.path(percentEncoded: false)))
        #expect(UIImage(contentsOfFile: photoURL.path(percentEncoded: false)) != nil)
        #expect(FileManager.default.fileExists(atPath: path("attendance.json")))
    }

    @Test func dualMediaStoresBothOriginalsWithTheirLayoutAndCompactSizing() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        store.setCompactPhotos(true)
        let photo = CapturedPhoto(
            image: makeImage(width: 700, height: 1000), secondary: makeImage(width: 1000, height: 700),
            primaryCamera: .back, corner: .bottomTrailing
        )
        let key = "2026-12-09"
        let out = wed.addingTimeInterval(3600)
        try store.saveMedia(photo, kind: .checkIn, at: wed)
        try store.saveMedia(photo, kind: .checkOut, at: out)

        let reloaded = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let entry = try #require(reloaded.data.checkins[key])
        #expect(entry.photoFile == "\(key).jpg")
        #expect(entry.checkOut?.photoFile == "\(key)-out.jpg")
        #expect(entry.secondaryPhotoFile == "\(key)-pip.jpg")
        #expect(entry.checkOut?.secondaryPhotoFile == "\(key)-out-pip.jpg")
        for kind in [PhotoKind.checkIn, .checkOut] {
            #expect(entry.mode(for: kind) == .dual)
            #expect(entry.facing(for: kind) == .back)
            #expect(entry.corner(for: kind) == .bottomTrailing)
            let url = try #require(reloaded.secondaryPhotoURL(for: key, kind: kind))
            let saved = try #require(UIImage(contentsOfFile: url.path))
            #expect(saved.size == CGSize(width: 800, height: 560))
        }
        let main = try #require(UIImage(contentsOfFile: reloaded.photoURL(for: key).path))
        #expect(main.size == CGSize(width: 560, height: 800))
    }

    @Test func retakeAndRetentionRemoveTheCorrespondingSecondaryFiles() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let image = makeImage(width: 140, height: 200)
        let dual = CapturedPhoto(image: image, secondary: image)
        let key = "2026-12-09"
        let checkout = wed.addingTimeInterval(3600)
        try store.saveMedia(dual, kind: .checkIn, at: wed)
        try store.saveMedia(dual, kind: .checkOut, at: checkout)
        let arrivalPiP = try #require(store.secondaryPhotoURL(for: key, kind: .checkIn))
        let departurePiP = try #require(store.secondaryPhotoURL(for: key, kind: .checkOut))

        try store.saveMedia(CapturedPhoto(image: image, primaryCamera: .back), kind: .checkIn, at: wed)
        #expect(!FileManager.default.fileExists(atPath: arrivalPiP.path))
        #expect(store.data.checkins[key]?.secondaryPhotoFile == nil)
        #expect(store.data.checkins[key]?.mode(for: .checkIn) == .back)
        #expect(store.secondaryPhotoURL(for: key, kind: .checkOut) == departurePiP)
        #expect(store.data.checkins[key]?.isBackCameraOnly == false)

        store.setPhotoRetentionDays(2)
        let expired = store.pruneExpiredPhotos(today: date(2026, 12, 13))
        #expect(expired == [key])
        #expect(!FileManager.default.fileExists(atPath: departurePiP.path))
        #expect(store.secondaryPhotoURL(for: key, kind: .checkOut) == nil)
        #expect(store.data.checkins[key]?.checkOut?.time == checkout)
    }

    @Test func failedRetakeRestoresBothPhotos() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let image = makeImage(width: 140, height: 200)
        try store.saveMedia(CapturedPhoto(image: image, secondary: image), kind: .checkIn, at: wed)
        let key = "2026-12-09"
        let urls = [store.photoURL(for: key), try #require(store.secondaryPhotoURL(for: key, kind: .checkIn))]
        let originalBytes = try urls.map { try Data(contentsOf: $0) }
        let original = store.data
        let json = rootURL.appending(path: "attendance.json")
        try FileManager.default.removeItem(at: json)
        try FileManager.default.createDirectory(at: json, withIntermediateDirectories: false)
        try Data([1]).write(to: json.appending(path: "marker"))

        let replacement = makeImage(width: 210, height: 300)
        #expect(throws: (any Error).self) {
            try store.saveMedia(
                CapturedPhoto(image: replacement, secondary: replacement, primaryCamera: .back),
                kind: .checkIn, at: wed
            )
        }
        #expect(store.data == original)
        #expect(try urls.map { try Data(contentsOf: $0) } == originalBytes)
    }

    @Test func checkInDownscalesLargePhoto() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 3200, height: 2000), at: wed)

        let saved = try #require(UIImage(contentsOfFile: store.photoURL(for: "2026-12-09").path(percentEncoded: false)))
        #expect(saved.size.width * saved.scale == 1600)
        #expect(saved.size.height * saved.scale == 1000)
    }

    @Test func checkInKeepsSmallPhotoSize() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 600, height: 800), at: wed)

        let saved = try #require(UIImage(contentsOfFile: store.photoURL(for: "2026-12-09").path(percentEncoded: false)))
        #expect(saved.size.width * saved.scale == 600)
        #expect(saved.size.height * saved.scale == 800)
    }

    @Test func checkingInAgainSameDayReplacesPhotoKeepsArrivalTime() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 200, height: 100), at: wed)
        let later = date(2026, 12, 9, 10, 15)
        try store.checkIn(photo: makeImage(width: 400, height: 300), at: later)

        #expect(store.data.checkins.count == 1)
        #expect(store.data.checkins["2026-12-09"]?.time == wed)
        let saved = try #require(UIImage(contentsOfFile: store.photoURL(for: "2026-12-09").path(percentEncoded: false)))
        #expect(saved.size.width * saved.scale == 400)
    }

    @Test func newStoreReadsSavedData() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 200, height: 100), at: wed)
        store.toggleOff(date(2026, 12, 8))
        store.toggleOvertime(date(2026, 12, 13))
        store.setWorkDays([2, 4])
        store.setWorkStart(hour: 8, minute: 30)
        store.setRemindersOn(false)

        let reloaded = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(reloaded.data == store.data)
        #expect(reloaded.data.checkins["2026-12-09"]?.time == wed)
        #expect(reloaded.data.offDays == ["2026-12-08"])
        #expect(reloaded.data.overtimeDays == ["2026-12-13"])
        #expect(reloaded.data.workDays == [2, 4])
        #expect(reloaded.data.workStartHour == 8)
        #expect(reloaded.data.workStartMinute == 30)
        #expect(reloaded.data.remindersOn == false)
    }

    @Test func offAndOvertimeExcludeEachOther() {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let sunday = date(2026, 12, 13)

        store.toggleOvertime(sunday)
        #expect(store.isOvertime(sunday))
        #expect(store.isDue(sunday))

        store.toggleOff(sunday)
        #expect(store.isOff(sunday))
        #expect(!store.isOvertime(sunday))
        #expect(!store.isDue(sunday))

        store.toggleOvertime(sunday)
        #expect(store.isOvertime(sunday))
        #expect(!store.isOff(sunday))

        store.toggleOvertime(sunday)
        #expect(!store.isOvertime(sunday))
        #expect(!store.isOff(sunday))
    }

    @Test func toggleOffTwiceRestores() {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        store.toggleOff(wed)
        #expect(store.isOff(wed))
        store.toggleOff(wed)
        #expect(!store.isOff(wed))
    }

    @Test func corruptJSONIsRenamedAndDefaultsUsed() throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let garbage = Data("{ không phải json".utf8)
        try garbage.write(to: rootURL.appending(path: "attendance.json"))

        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(store.data == AttendanceData())
        #expect(!FileManager.default.fileExists(atPath: path("attendance.json")))
        let preserved = try Data(contentsOf: rootURL.appending(path: "attendance.corrupt.json"))
        #expect(preserved == garbage)

        // Vẫn dùng được và ghi lại file mới bình thường.
        store.toggleOff(wed)
        let reloaded = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(reloaded.isOff(wed))
    }

    @Test func olderFileWithMissingFieldsStillLoads() throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try Data(#"{"offDays":["2026-12-08"]}"#.utf8).write(to: rootURL.appending(path: "attendance.json"))

        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(store.data.offDays == ["2026-12-08"])
        #expect(store.data.workDays == [2, 3, 4, 5, 6])
        #expect(!FileManager.default.fileExists(atPath: path("attendance.corrupt.json")))
    }

    @Test func onChangeFiresAfterEachChange() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        var received: [AttendanceData] = []
        store.onChange = { received.append($0) }

        store.toggleOff(wed)
        store.setRemindersOn(false)
        store.setRemindersOn(false) // không đổi → không gọi
        try store.checkIn(photo: makeImage(width: 100, height: 100), at: wed)

        #expect(received.count == 3)
        #expect(received.last == store.data)
    }

    @Test func streakAndBestStreakFromStore() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 50, height: 50), at: date(2026, 12, 7, 9))
        try store.checkIn(photo: makeImage(width: 50, height: 50), at: date(2026, 12, 8, 9))
        #expect(store.streak(today: wed) == 2)
        #expect(store.bestStreak(today: wed) == 2)
        #expect(store.isDue(wed))
    }

    // MARK: - Check-out & JSON cũ

    @Test func legacyJSONWithoutCheckOutOrWorkEndDecodesWithDefaults() throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let timestamp = wed.timeIntervalSinceReferenceDate
        let legacyJSON = """
        {
          "checkins": {
            "2026-12-09": {
              "photoFile": "2026-12-09.jpg",
              "time": \(timestamp)
            }
          },
          "offDays": ["2026-12-08"],
          "overtimeDays": [],
          "remindersOn": true,
          "workDays": [2, 3, 4, 5, 6],
          "workStartHour": 9,
          "workStartMinute": 0
        }
        """
        try Data(legacyJSON.utf8).write(to: rootURL.appending(path: "attendance.json"))

        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let checkIn = try #require(store.data.checkins["2026-12-09"])
        #expect(checkIn.photoFile == "2026-12-09.jpg")
        #expect(checkIn.checkOut == nil)
        #expect(store.data.workEndHour == 18)
        #expect(store.data.workEndMinute == 0)
        #expect(store.data.checkoutRemindersOn == false)
        #expect(store.checkOutPhotoURL(for: "2026-12-09") == nil)
        #expect(!FileManager.default.fileExists(atPath: path("attendance.corrupt.json")))
    }

    @Test func checkOutWithoutCheckInThrows() {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(throws: AttendanceStoreError.notCheckedIn) {
            try store.checkOut(photo: makeImage(width: 200, height: 100), at: date(2026, 12, 9, 17, 45))
        }
        #expect(store.data.checkins.isEmpty)
    }

    @Test func checkOutBeforeOrEqualCheckInThrows() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 200, height: 100), at: wed)

        #expect(throws: AttendanceStoreError.checkOutBeforeCheckIn) {
            try store.checkOut(photo: makeImage(width: 200, height: 100), at: date(2026, 12, 9, 8, 0))
        }
        #expect(throws: AttendanceStoreError.checkOutBeforeCheckIn) {
            try store.checkOut(photo: makeImage(width: 100, height: 100), at: wed)
        }
        #expect(store.data.checkins["2026-12-09"]?.checkOut == nil)
    }

    @Test func checkOutWithPhotoWritesDownscaledImageAndRetakeReplaces() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 200, height: 100), at: wed)

        let firstOut = date(2026, 12, 9, 17, 30)
        try store.checkOut(photo: makeImage(width: 3200, height: 2000), at: firstOut)

        let outURL = try #require(store.checkOutPhotoURL(for: "2026-12-09"))
        #expect(outURL.lastPathComponent == "2026-12-09-out.jpg")
        let savedFirst = try #require(UIImage(contentsOfFile: outURL.path(percentEncoded: false)))
        #expect(savedFirst.size.width * savedFirst.scale == 1600)
        #expect(savedFirst.size.height * savedFirst.scale == 1000)
        #expect(store.data.checkins["2026-12-09"]?.checkOut == CheckOut(time: firstOut, photoFile: "2026-12-09-out.jpg"))

        // Chụp lại ra về → thay ảnh và giờ cũ.
        let secondOut = date(2026, 12, 9, 18, 15)
        try store.checkOut(photo: makeImage(width: 500, height: 400), at: secondOut)

        let savedSecond = try #require(UIImage(contentsOfFile: outURL.path(percentEncoded: false)))
        #expect(savedSecond.size.width * savedSecond.scale == 500)
        #expect(savedSecond.size.height * savedSecond.scale == 400)
        #expect(store.data.checkins["2026-12-09"]?.checkOut == CheckOut(time: secondOut, photoFile: "2026-12-09-out.jpg"))
    }

    @Test func retakingCheckInPreservesExistingCheckOut() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try store.checkIn(photo: makeImage(width: 200, height: 100), at: wed)
        let outTime = date(2026, 12, 9, 17, 45)
        try store.checkOut(photo: makeImage(width: 300, height: 400), at: outTime)

        let laterIn = date(2026, 12, 9, 9, 5)
        try store.checkIn(photo: makeImage(width: 400, height: 300), at: laterIn)

        let checkIn = try #require(store.data.checkins["2026-12-09"])
        #expect(checkIn.time == wed)
        #expect(checkIn.checkOut == CheckOut(time: outTime, photoFile: "2026-12-09-out.jpg"))
    }

    @Test func workEndAndCheckoutSettingsClampPersistAndSkipNoOp() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let photo = makeImage(width: 100, height: 100)
        try store.checkIn(photo: photo, at: wed)
        let outTime = date(2026, 12, 9, 17, 30)
        try store.checkOut(photo: photo, at: outTime)
        var changeCount = 0
        store.onChange = { _ in changeCount += 1 }

        // Không đổi → không gọi onChange.
        store.setWorkEnd(hour: 18, minute: 0)
        store.setCheckoutRemindersOn(false)
        #expect(changeCount == 0)

        // Clamp giờ/phút và bật nhắc ra về.
        store.setWorkEnd(hour: 25, minute: -5)
        #expect(store.data.workEndHour == 23)
        #expect(store.data.workEndMinute == 0)
        store.setWorkEnd(hour: -1, minute: 90)
        #expect(store.data.workEndHour == 0)
        #expect(store.data.workEndMinute == 59)
        store.setCheckoutRemindersOn(true)
        #expect(changeCount == 3)

        let reloaded = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(reloaded.data == store.data)
        #expect(reloaded.data.workEndHour == 0)
        #expect(reloaded.data.workEndMinute == 59)
        #expect(reloaded.data.checkoutRemindersOn == true)
        #expect(reloaded.data.checkins["2026-12-09"]?.checkOut == CheckOut(time: outTime, photoFile: "2026-12-09-out.jpg"))
    }

    // MARK: - Dọn ảnh cũ & ảnh nhẹ

    @Test func pruneDeletesOnlyPhotosOlderThanRetentionAndKeepsRecords() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let photo = makeImage(width: 40, height: 60)
        try store.checkIn(photo: photo, at: date(2026, 11, 1, 9))
        try store.checkOut(photo: photo, at: date(2026, 11, 1, 18))
        try store.checkIn(photo: photo, at: date(2026, 11, 10, 9)) // đúng mốc 30 ngày: giữ
        try store.checkIn(photo: photo, at: date(2026, 12, 9, 9))
        let today = date(2026, 12, 10, 12)

        // Chưa bật dọn: không xoá gì.
        #expect(store.pruneExpiredPhotos(today: today).isEmpty)
        #expect(store.daysWithExpiredPhotos(retentionDays: 30, today: today) == ["2026-11-01"])

        store.setPhotoRetentionDays(30)
        #expect(store.pruneExpiredPhotos(today: today) == ["2026-11-01"])
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-11-01.jpg")))
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-11-01-out.jpg")))
        #expect(FileManager.default.fileExists(atPath: path("checkins/2026-11-10.jpg")))
        #expect(FileManager.default.fileExists(atPath: path("checkins/2026-12-09.jpg")))
        // Bản ghi giờ vào/ra vẫn còn để streak và lịch sử không đổi.
        #expect(store.data.checkins["2026-11-01"]?.checkOut?.time == date(2026, 11, 1, 18))
        // Chạy lại không còn gì để xoá.
        #expect(store.pruneExpiredPhotos(today: today).isEmpty)
    }

    @Test func compactPhotosAreSmallerAndPersisted() throws {
        let big = makeImage(width: 3000, height: 4000)
        let normal = try AttendanceStore.jpegData(from: big)
        let compact = try AttendanceStore.jpegData(from: big, compact: true)
        #expect(UIImage(data: compact).map { max($0.size.width, $0.size.height) } == 800)
        #expect(compact.count < normal.count)

        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        store.setCompactPhotos(true)
        store.setPhotoRetentionDays(90)
        try store.checkIn(photo: big, at: wed)
        let saved = UIImage(contentsOfFile: path("checkins/2026-12-09.jpg"))
        #expect(saved.map { max($0.size.width, $0.size.height) } == 800)

        let reloaded = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(reloaded.data.compactPhotos)
        #expect(reloaded.data.photoRetentionDays == 90)
    }

    @Test func pruneKeepsMediaReferencedByARetainedDay() throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let old = date(2026, 11, 1, 9)
        let photo = makeImage(width: 40, height: 60)
        try store.checkIn(photo: photo, at: old)
        try store.checkOut(photo: photo, at: old.addingTimeInterval(3_600))
        store.setPhotoRetentionDays(30)

        var imported = store.data
        imported.checkins["2026-12-09"] = CheckIn(time: wed, photoFile: "2026-11-01.jpg")
        try JSONEncoder().encode(imported).write(to: rootURL.appending(component: "attendance.json"))

        let restored = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let today = date(2026, 12, 10)
        #expect(restored.pruneExpiredPhotos(today: today) == ["2026-11-01"])
        #expect(FileManager.default.fileExists(atPath: restored.photoURL(for: "2026-12-09").path))
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-11-01-out.jpg")))
        #expect(restored.daysWithExpiredPhotos(retentionDays: 30, today: today).isEmpty)
    }

    // MARK: - Video ngắn (≤ 5 giây, không tiếng, ảnh đại diện, dọn cũ)

    @Test func checkInAndCheckOutVideoStripAudioTrimToFiveSecondsAndSavePoster() async throws {
        // Clip nguồn dài hơn 5 giây và có tiếng để kiểm tra cả hai bước xuất video.
        let sourceURL = rootURL.appending(path: "source-in.mov", directoryHint: .notDirectory)
        try await SimulatorVideo.makeClip(
            to: sourceURL,
            durationSeconds: 6.5,
            size: CGSize(width: 720, height: 960),
            fps: 24,
            palette: SimulatorVideo.warmMorning,
            includeAudio: true
        )
        let sourceAudioTracks = try await AVURLAsset(url: sourceURL).loadTracks(withMediaType: .audio)
        #expect(!sourceAudioTracks.isEmpty)

        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let poster = try await store.checkIn(video: sourceURL, at: wed)
        #expect(poster.size.width > 0 && poster.size.height > 0)

        let checkIn = try #require(store.data.checkins["2026-12-09"])
        #expect(checkIn.photoFile == "2026-12-09.jpg")
        #expect(checkIn.videoFile == "2026-12-09.mp4")
        #expect(store.hasVideo(for: "2026-12-09"))

        let photoURL = store.photoURL(for: "2026-12-09")
        let videoURL = try #require(store.videoURL(for: "2026-12-09", kind: .checkIn))
        #expect(videoURL.lastPathComponent == "2026-12-09.mp4")
        #expect(FileManager.default.fileExists(atPath: photoURL.path(percentEncoded: false)))
        #expect(UIImage(contentsOfFile: photoURL.path(percentEncoded: false)) != nil)
        #expect(FileManager.default.fileExists(atPath: videoURL.path(percentEncoded: false)))

        let exportedAsset = AVURLAsset(url: videoURL)
        let exportedDuration = CMTimeGetSeconds(try await exportedAsset.load(.duration))
        let exportedVideoTracks = try await exportedAsset.loadTracks(withMediaType: .video)
        let exportedAudioTracks = try await exportedAsset.loadTracks(withMediaType: .audio)
        #expect(!exportedVideoTracks.isEmpty)
        #expect(exportedAudioTracks.isEmpty)
        #expect(abs(exportedDuration - 5.0) <= 0.05)

        // Quay video ra về.
        let outTime = date(2026, 12, 9, 17, 45)
        try await store.checkOut(video: sourceURL, at: outTime)
        let outVideoURL = try #require(store.videoURL(for: "2026-12-09", kind: .checkOut))
        #expect(outVideoURL.lastPathComponent == "2026-12-09-out.mp4")
        #expect(store.data.checkins["2026-12-09"]?.checkOut == CheckOut(
            time: outTime,
            photoFile: "2026-12-09-out.jpg",
            videoFile: "2026-12-09-out.mp4"
        ))

        // Đọc lại từ JSON giữ đầy đủ videoFile.
        let reloaded = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        #expect(reloaded.data == store.data)
        #expect(reloaded.videoURL(for: "2026-12-09", kind: .checkIn) != nil)
        #expect(reloaded.videoURL(for: "2026-12-09", kind: .checkOut) != nil)

        let withAudio = try await VideoProcessor.export(
            sourceURL: sourceURL, compact: true, cropToSelfie: true, includeAudio: true
        )
        defer { try? FileManager.default.removeItem(at: withAudio.tempURL) }
        let audibleAsset = AVURLAsset(url: withAudio.tempURL)
        let audibleTracks = try await audibleAsset.loadTracks(withMediaType: .audio)
        let audioDuration = try await #require(audibleTracks.first).load(.timeRange).duration.seconds
        #expect(abs(audioDuration - 5.0) <= 0.05)
        let audibleDuration = try await audibleAsset.load(.duration).seconds
        #expect(abs(audibleDuration - 5.0) <= 0.05)
    }

    @Test func compactModeProducesSmallerVideoThanStandard() async throws {
        let sourceURL = rootURL.appending(path: "source-hd.mp4", directoryHint: .notDirectory)
        try await SimulatorVideo.makeClip(
            to: sourceURL,
            size: CGSize(width: 1280, height: 720),
            fps: 24,
            palette: SimulatorVideo.goldenDay
        )

        let normalRoot = rootURL.appending(path: "normal", directoryHint: .isDirectory)
        let compactRoot = rootURL.appending(path: "compact", directoryHint: .isDirectory)

        let normalStore = AttendanceStore(rootDirectory: normalRoot, calendar: calendar)
        try await normalStore.checkIn(video: sourceURL, at: wed)
        let normalVideo = try #require(normalStore.videoURL(for: "2026-12-09", kind: .checkIn))
        let normalBytes = try FileManager.default.attributesOfItem(atPath: normalVideo.path(percentEncoded: false))[.size] as? Int ?? 0

        let compactStore = AttendanceStore(rootDirectory: compactRoot, calendar: calendar)
        compactStore.setCompactPhotos(true)
        try await compactStore.checkIn(video: sourceURL, at: wed)
        let compactVideo = try #require(compactStore.videoURL(for: "2026-12-09", kind: .checkIn))
        let compactBytes = try FileManager.default.attributesOfItem(atPath: compactVideo.path(percentEncoded: false))[.size] as? Int ?? 0

        #expect(normalBytes > 0)
        #expect(compactBytes > 0)
        #expect(compactBytes < normalBytes)
        print("VIDEO_SIZE_BYTES standard=\(normalBytes) compact=\(compactBytes)")
    }

    @Test func retakingVideoWithPhotoDeletesOldVideoAndClearsMetadata() async throws {
        let sourceURL = rootURL.appending(path: "source-retake.mp4", directoryHint: .notDirectory)
        try await SimulatorVideo.makeClip(to: sourceURL, durationSeconds: 2.0, size: CGSize(width: 480, height: 640), fps: 20)

        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        try await store.checkIn(video: sourceURL, at: wed)
        try await store.checkOut(video: sourceURL, at: date(2026, 12, 9, 17, 30))

        #expect(FileManager.default.fileExists(atPath: path("checkins/2026-12-09.mp4")))
        #expect(FileManager.default.fileExists(atPath: path("checkins/2026-12-09-out.mp4")))

        // Chụp lại ảnh vào → xoá video vào, giữ video ra.
        try store.checkIn(photo: makeImage(width: 200, height: 300), at: wed)
        #expect(store.data.checkins["2026-12-09"]?.videoFile == nil)
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-12-09.mp4")))
        #expect(store.videoURL(for: "2026-12-09", kind: .checkIn) == nil)
        #expect(FileManager.default.fileExists(atPath: path("checkins/2026-12-09-out.mp4")))

        // Chụp lại ảnh ra → xoá video ra.
        try store.checkOut(photo: makeImage(width: 200, height: 300), at: date(2026, 12, 9, 17, 30))
        #expect(store.data.checkins["2026-12-09"]?.checkOut?.videoFile == nil)
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-12-09-out.mp4")))
        #expect(!store.hasVideo(for: "2026-12-09"))
    }

    @Test func pruneDeletesExpiredVideosAndCountsVideoOnlyDays() async throws {
        let sourceURL = rootURL.appending(path: "source-prune.mp4", directoryHint: .notDirectory)
        try await SimulatorVideo.makeClip(to: sourceURL, durationSeconds: 1.5, size: CGSize(width: 320, height: 480), fps: 15)

        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        // Ngày 1: có cả video vào + video ra.
        try await store.checkIn(video: sourceURL, at: date(2026, 11, 1, 9))
        try await store.checkOut(video: sourceURL, at: date(2026, 11, 1, 18))
        // Ngày 2: giả lập chỉ còn file video trên đĩa (ảnh .jpg đã bị xoá trước).
        try await store.checkIn(video: sourceURL, at: date(2026, 11, 2, 9))
        try FileManager.default.removeItem(atPath: path("checkins/2026-11-02.jpg"))
        // Ngày mới: giữ lại.
        try await store.checkIn(video: sourceURL, at: date(2026, 12, 9, 9))

        let today = date(2026, 12, 10, 12)
        #expect(store.daysWithExpiredPhotos(retentionDays: 30, today: today) == ["2026-11-01", "2026-11-02"])

        store.setPhotoRetentionDays(30)
        #expect(store.pruneExpiredPhotos(today: today) == ["2026-11-01", "2026-11-02"])
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-11-01.jpg")))
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-11-01.mp4")))
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-11-01-out.jpg")))
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-11-01-out.mp4")))
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-11-02.mp4")))
        #expect(FileManager.default.fileExists(atPath: path("checkins/2026-12-09.mp4")))
        // Bản ghi giờ vẫn giữ nguyên.
        #expect(store.data.checkins["2026-11-01"]?.time == date(2026, 11, 1, 9))
        #expect(store.data.checkins["2026-11-01"]?.checkOut?.time == date(2026, 11, 1, 18))
        #expect(store.data.checkins["2026-11-02"]?.time == date(2026, 11, 2, 9))
        #expect(store.pruneExpiredPhotos(today: today).isEmpty)
    }

    @Test func invalidVideoThrowsAndLeavesNoJunkFiles() async throws {
        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let badURL = rootURL.appending(path: "corrupt.mp4", directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try Data("not a video".utf8).write(to: badURL)

        await #expect(throws: AttendanceStoreError.videoExportFailed) {
            try await store.checkIn(video: badURL, at: wed)
        }
        #expect(store.data.checkins.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-12-09.jpg")))
        #expect(!FileManager.default.fileExists(atPath: path("checkins/2026-12-09.mp4")))
    }

    @Test func legacyJSONWithCheckOutWithoutVideoFileDecodesCleanly() throws {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let inTimestamp = wed.timeIntervalSinceReferenceDate
        let outTimestamp = date(2026, 12, 9, 17, 45).timeIntervalSinceReferenceDate
        let legacyJSON = """
        {
          "checkins": {
            "2026-12-09": {
              "photoFile": "2026-12-09.jpg",
              "time": \(inTimestamp),
              "checkOut": {
                "photoFile": "2026-12-09-out.jpg",
                "time": \(outTimestamp)
              }
            }
          }
        }
        """
        try Data(legacyJSON.utf8).write(to: rootURL.appending(path: "attendance.json"))

        let store = AttendanceStore(rootDirectory: rootURL, calendar: calendar)
        let checkIn = try #require(store.data.checkins["2026-12-09"])
        #expect(checkIn.videoFile == nil)
        #expect(checkIn.checkOut?.videoFile == nil)
        #expect(checkIn.checkOut?.photoFile == "2026-12-09-out.jpg")
        #expect(!store.hasVideo(for: "2026-12-09"))
    }
}
