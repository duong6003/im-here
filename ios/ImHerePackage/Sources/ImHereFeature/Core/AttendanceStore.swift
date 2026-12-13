import Darwin
import Foundation
import Observation
import UIKit
import os

public enum AttendanceStoreError: Error, Equatable, Sendable {
    case imageEncodingFailed
    case videoExportFailed
    case notCheckedIn
    case checkOutBeforeCheckIn
}

@MainActor @Observable
public final class AttendanceStore {
    public private(set) var data: AttendanceData {
        didSet { bestStreakCache = nil }
    }
    public private(set) var lastBackupDate: Date?

    /// Gọi sau mỗi lần dữ liệu đổi (không gọi lúc khởi tạo).
    @ObservationIgnored
    public var onChange: (@MainActor (AttendanceData) -> Void)?

    public let calendar: Calendar

    @ObservationIgnored private var dataURL: URL
    @ObservationIgnored private var photosDirectory: URL
    @ObservationIgnored private let personalDataURL: URL
    @ObservationIgnored private let personalPhotosDirectory: URL
    @ObservationIgnored private let backupDefaults: UserDefaults?
    @ObservationIgnored private let backupArchive = AttendanceBackupArchive()
    @ObservationIgnored private var mediaRevision = 0
    @ObservationIgnored private var bestStreakCache: (day: Date, value: Int)?

    private static let lastBackupDateKey = "lastBackupDate"
    private nonisolated static let maxPhotoSide: CGFloat = 1600
    private nonisolated static let jpegQuality: CGFloat = 0.8
    private nonisolated static let compactPhotoSide: CGFloat = 800
    private nonisolated static let compactJpegQuality: CGFloat = 0.6
    private static let logger = Logger(subsystem: "io.github.duong6003.imhere", category: "AttendanceStore")

    /// - Parameter rootDirectory: nếu có, JSON (`attendance.json`) và ảnh/video (`checkins/`) nằm dưới thư mục này
    ///   (dùng cho test). Mặc định: JSON ở `Application Support/ImHere/`, ảnh/video ở `Documents/checkins/`.
    public init(
        rootDirectory: URL? = nil,
        calendar: Calendar = .current,
        backupDefaults: UserDefaults? = nil
    ) {
        self.calendar = calendar
        let defaults = backupDefaults ?? (rootDirectory == nil ? .standard : nil)
        self.backupDefaults = defaults
        lastBackupDate = defaults?.object(forKey: Self.lastBackupDateKey) as? Date
        let fileManager = FileManager.default
        if let rootDirectory {
            dataURL = rootDirectory.appending(path: "attendance.json", directoryHint: .notDirectory)
            photosDirectory = rootDirectory.appending(path: "checkins", directoryHint: .isDirectory)
        } else {
            let support = Self.userDirectory(.applicationSupportDirectory, fileManager: fileManager)
            let documents = Self.userDirectory(.documentDirectory, fileManager: fileManager)
            let legacyURL = support
                .appending(path: "ImHere", directoryHint: .isDirectory)
                .appending(path: "attendance.json", directoryHint: .notDirectory)
            dataURL = Self.resolveDataURL(legacy: legacyURL, shared: SharedStorage.dataURL, fileManager: fileManager)
            // Ảnh/video giữ trong Documents của app: widget không cần, khỏi phải chuyển file nặng.
            photosDirectory = documents.appending(path: "checkins", directoryHint: .isDirectory)
        }
        data = Self.load(from: dataURL, fileManager: fileManager)
        personalDataURL = dataURL
        personalPhotosDirectory = photosDirectory
    }

    public func switchWorkspace(
        groupId: String?,
        companySchedule: (startHour: Int, startMinute: Int, endHour: Int, endMinute: Int)? = nil
    ) {
        let fileManager = FileManager.default
        if let groupId {
            let support = Self.userDirectory(.applicationSupportDirectory, fileManager: fileManager)
            let dir = support.appending(path: "ImHere/workspaces/\(groupId)", directoryHint: .isDirectory)
            dataURL = dir.appending(path: "attendance.json", directoryHint: .notDirectory)
            photosDirectory = dir.appending(path: "checkins", directoryHint: .isDirectory)
        } else {
            dataURL = personalDataURL
            photosDirectory = personalPhotosDirectory
        }
        var loaded = Self.load(from: dataURL, fileManager: fileManager)
        if let companySchedule {
            loaded.workStartHour = companySchedule.startHour
            loaded.workStartMinute = companySchedule.startMinute
            loaded.workEndHour = companySchedule.endHour
            loaded.workEndMinute = companySchedule.endMinute
        }
        data = loaded
    }

    // MARK: - Truy vấn

    public func streak(today: Date = .now) -> Int {
        StreakRules.streak(data, today: today, calendar: calendar)
    }

    public func bestStreak(today: Date = .now) -> Int {
        let snapshot = data
        let day = calendar.startOfDay(for: today)
        if let bestStreakCache, bestStreakCache.day == day { return bestStreakCache.value }
        let value = StreakRules.bestStreak(snapshot, today: day, calendar: calendar)
        bestStreakCache = (day, value)
        return value
    }

    public func isCheckedIn(on day: Date) -> Bool {
        data.checkins[calendar.dayKey(for: day)] != nil
    }

    public func isOff(_ day: Date) -> Bool {
        data.offDays.contains(calendar.dayKey(for: day))
    }

    public func isOvertime(_ day: Date) -> Bool {
        data.overtimeDays.contains(calendar.dayKey(for: day))
    }

    public func isDue(_ day: Date) -> Bool {
        StreakRules.isDue(data, day: day, calendar: calendar)
    }

    public func photoURL(for key: DayKey) -> URL {
        let name = data.checkins[key]?.photoFile
        return photosDirectory.appending(
            path: name.flatMap { $0.isEmpty ? nil : $0 } ?? Self.photoFileName(for: key), directoryHint: .notDirectory
        )
    }

    public func checkOutPhotoURL(for key: DayKey) -> URL? {
        guard let fileName = data.checkins[key]?.checkOut?.photoFile, !fileName.isEmpty else { return nil }
        return photosDirectory.appending(path: fileName, directoryHint: .notDirectory)
    }

    func secondaryPhotoURL(for key: DayKey, kind: PhotoKind) -> URL? {
        guard let name = data.checkins[key]?.secondaryFile(for: kind), !name.isEmpty else { return nil }
        let url = photosDirectory.appending(path: name, directoryHint: .notDirectory)
        return Self.fileExists(url) ? url : nil
    }

    /// Đường dẫn file video vào/ra nếu ngày đó có video và file còn tồn tại trên đĩa.
    public func videoURL(for key: DayKey, kind: PhotoKind) -> URL? {
        let fileName: String? = switch kind {
        case .checkIn: data.checkins[key]?.videoFile
        case .checkOut: data.checkins[key]?.checkOut?.videoFile
        }
        guard let fileName, !fileName.isEmpty else { return nil }
        let url = photosDirectory.appending(path: fileName, directoryHint: .notDirectory)
        return Self.fileExists(url) ? url : nil
    }

    /// Ngày này có ít nhất một clip (vào hoặc ra) còn tồn tại trên đĩa.
    public func hasVideo(for key: DayKey) -> Bool {
        videoURL(for: key, kind: .checkIn) != nil || videoURL(for: key, kind: .checkOut) != nil
    }

    // MARK: - Hành động

    /// Chụp lại giữ giờ đến gốc và mốc ra về đã lưu.
    public func checkIn(photo: UIImage, at time: Date = .now) throws {
        try saveMedia(CapturedPhoto(image: photo), kind: .checkIn, at: time)
    }

    @discardableResult
    public func checkIn(video: URL, at time: Date = .now) async throws -> UIImage {
        try await saveVideo(video, kind: .checkIn, at: time)
    }

    public func checkOut(photo: UIImage, at time: Date = .now) throws {
        try saveMedia(CapturedPhoto(image: photo), kind: .checkOut, at: time)
    }

    @discardableResult
    public func checkOut(video: URL, at time: Date = .now) async throws -> UIImage {
        try validateCheckOut(data.checkins[calendar.dayKey(for: time)], at: time)
        return try await saveVideo(video, kind: .checkOut, at: time)
    }

    private func saveVideo(_ source: URL, kind: PhotoKind, at time: Date) async throws -> UIImage {
        let compact = data.compactPhotos
        let video = try await VideoProcessor.export(sourceURL: source, compact: compact)
        defer { try? FileManager.default.removeItem(at: video.tempURL) }
        let photo = try await Self.preparePhoto(CapturedPhoto(image: video.thumbnail), compact: compact)
        try saveMedia(photo, kind: kind, at: time, video: video.tempURL)
        return video.thumbnail
    }

    struct PreparedPhoto: Sendable {
        let photo: CapturedPhoto
        let primaryJPEG: Data
        let secondaryJPEG: Data?
    }

    nonisolated static func preparePhoto(_ photo: CapturedPhoto, compact: Bool) async throws -> PreparedPhoto {
        let encoder = Task.detached(priority: .userInitiated) {
            try encodePhoto(photo, compact: compact)
        }
        let encoded = try await encoder.value
        try Task.checkCancellation()
        return encoded
    }

    private nonisolated static func encodePhoto(_ photo: CapturedPhoto, compact: Bool) throws -> PreparedPhoto {
        let primary = try jpegData(from: photo.image, compact: compact)
        let secondary = try photo.secondary.map { try jpegData(from: $0, compact: compact) }
        return PreparedPhoto(photo: photo, primaryJPEG: primary, secondaryJPEG: secondary)
    }

    private func validateCheckOut(_ existing: CheckIn?, at time: Date) throws {
        guard let existing else { throw AttendanceStoreError.notCheckedIn }
        if let arrival = existing.arrivalTime, time <= arrival {
            throw AttendanceStoreError.checkOutBeforeCheckIn
        }
    }

    func saveMedia(_ photo: CapturedPhoto, kind: PhotoKind, at time: Date, video: URL? = nil) throws {
        if kind == .checkOut { try validateCheckOut(data.checkins[calendar.dayKey(for: time)], at: time) }
        try saveMedia(Self.encodePhoto(photo, compact: data.compactPhotos), kind: kind, at: time, video: video)
    }

    func saveMedia(_ prepared: PreparedPhoto, kind: PhotoKind, at time: Date, video: URL? = nil) throws {
        let photo = prepared.photo
        let key = calendar.dayKey(for: time)
        let previous = data.checkins[key]
        if kind == .checkOut { try validateCheckOut(previous, at: time) }

        let base = kind == .checkIn ? key : "\(key)-out"
        let photoName = "\(base).jpg"
        let secondaryName = photo.secondary.map { _ in "\(base)-pip.jpg" }
        let videoName = video.map { _ in "\(base).mp4" }
        let corner = photo.mode == .dual ? photo.corner : nil
        let mode: CameraCaptureMode? = photo.mode == .front ? nil : photo.mode
        let facing: CameraFacing? = mode == nil ? nil : photo.primaryCamera
        var updated = data
        switch kind {
        case .checkIn:
            updated.checkins[key] = CheckIn(
                time: previous?.arrivalTime ?? time, photoFile: photoName, videoFile: videoName,
                checkOut: previous?.checkOut, secondaryPhotoFile: secondaryName,
                cameraMode: mode, primaryCamera: facing, pipCorner: corner
            )
        case .checkOut:
            updated.checkins[key]?.checkOut = CheckOut(
                time: time, photoFile: photoName, videoFile: videoName, secondaryPhotoFile: secondaryName,
                cameraMode: mode, primaryCamera: facing, pipCorner: corner
            )
        }

        var jpegFiles = [photoName: prepared.primaryJPEG]
        if let secondaryName, let secondary = prepared.secondaryJPEG {
            jpegFiles[secondaryName] = secondary
        }
        try commitMedia(jpegFiles, video: video, videoName: videoName, updated: updated)

        let previousVideo = kind == .checkIn ? previous?.videoFile : previous?.checkOut?.videoFile
        let previousPhoto = kind == .checkIn ? previous?.photoFile : previous?.checkOut?.photoFile
        let obsolete = [previousPhoto, previousVideo, previous?.secondaryFile(for: kind),
                        "\(base).mp4", "\(base)-pip.jpg"]
        let retained = Set([photoName, secondaryName, videoName].compactMap { $0 })
        for name in Set(obsolete.compactMap({ $0 })).subtracting(retained) where !name.isEmpty {
            // Imported backups can reference the same media from both milestones.
            guard !mediaNames(for: updated.checkins[key]).contains(name) else { continue }
            removeMediaIfPresent(name)
        }
        data = updated
        onChange?(data)
    }

    private func commitMedia(
        _ photos: [String: Data], video: URL?, videoName: String?, updated: AttendanceData
    ) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: photosDirectory, withIntermediateDirectories: true)
        let staging = photosDirectory.appending(path: ".capture-\(UUID())", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
        var keepRecoveryFiles = false
        defer { if !keepRecoveryFiles { try? fileManager.removeItem(at: staging) } }

        var names = photos.keys.sorted()
        for (name, bytes) in photos { try bytes.write(to: staging.appending(component: name)) }
        if let video, let videoName {
            try fileManager.copyItem(at: video, to: staging.appending(component: videoName))
            names.append(videoName)
        }

        let rollback = staging.appending(component: "previous", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: rollback, withIntermediateDirectories: false)
        var replaced: [String] = []
        mediaRevision &+= 1
        do {
            for name in names {
                let destination = photosDirectory.appending(component: name)
                if Self.fileExists(destination) {
                    try fileManager.linkItem(at: destination, to: rollback.appending(component: name))
                }
                try Self.renameMedia(staging.appending(component: name), to: destination)
                replaced.append(name)
            }
            try write(updated)
        } catch {
            for name in replaced {
                let destination = photosDirectory.appending(component: name)
                let saved = rollback.appending(component: name)
                do {
                    if Self.fileExists(saved) {
                        try Self.renameMedia(saved, to: destination)
                    } else {
                        try fileManager.removeItem(at: destination)
                    }
                } catch {
                    keepRecoveryFiles = true
                    Self.logger.error("Không khôi phục được tệp sau khi lưu ảnh: \(error.localizedDescription, privacy: .public)")
                }
            }
            throw error
        }
    }

    private static func renameMedia(_ source: URL, to destination: URL) throws {
        let result = source.withUnsafeFileSystemRepresentation { from in
            destination.withUnsafeFileSystemRepresentation { to in
                Darwin.rename(from, to)
            }
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Bật/tắt ngày nghỉ. Bật nghỉ thì bỏ tăng ca của ngày đó.
    public func toggleOff(_ day: Date) {
        let key = calendar.dayKey(for: day)
        update { data in
            if data.offDays.remove(key) == nil {
                data.offDays.insert(key)
                data.overtimeDays.remove(key)
            }
        }
    }

    /// Bật/tắt tăng ca. Bật tăng ca thì bỏ ngày nghỉ của ngày đó.
    public func toggleOvertime(_ day: Date) {
        let key = calendar.dayKey(for: day)
        update { data in
            if data.overtimeDays.remove(key) == nil {
                data.overtimeDays.insert(key)
                data.offDays.remove(key)
            }
        }
    }

    public func setWorkDays(_ days: Set<Int>) {
        update { $0.workDays = days }
    }

    /// Giờ được giữ trong 0–23, phút trong 0–59.
    public func setWorkStart(hour: Int, minute: Int) {
        let hour = min(max(hour, 0), 23)
        let minute = min(max(minute, 0), 59)
        update {
            $0.workStartHour = hour
            $0.workStartMinute = minute
        }
    }

    public func setRemindersOn(_ isOn: Bool) {
        update { $0.remindersOn = isOn }
    }

    /// Giờ được giữ trong 0–23, phút trong 0–59.
    public func setWorkEnd(hour: Int, minute: Int) {
        let hour = min(max(hour, 0), 23)
        let minute = min(max(minute, 0), 59)
        update {
            $0.workEndHour = hour
            $0.workEndMinute = minute
        }
    }

    public func setCheckoutRemindersOn(_ isOn: Bool) {
        update { $0.checkoutRemindersOn = isOn }
    }

    public func setReminderRepeats(_ count: Int) {
        update { $0.reminderRepeats = min(max(count, 0), ReminderPlanner.maxRepeats) }
    }

    public func setReminderRepeatMinutes(_ minutes: Int) {
        update { $0.reminderRepeatMinutes = min(max(minutes, 1), 120) }
    }

    public func setAlarmRemindersOn(_ isOn: Bool) {
        update { $0.alarmRemindersOn = isOn }
    }

    /// `nil` = giữ ảnh/video mãi. Chỉ lưu cài đặt; xoá thật bằng `pruneExpiredPhotos`.
    public func setPhotoRetentionDays(_ days: Int?) {
        update { $0.photoRetentionDays = days }
    }

    /// Ảnh nhẹ: cạnh dài 800px, JPEG 0.6; video nhẹ: 640×480. Chỉ áp cho lần chụp/quay sau khi bật.
    public func setCompactPhotos(_ isOn: Bool) {
        update { $0.compactPhotos = isOn }
    }

    // MARK: - Dọn ảnh & video cũ

    /// Các ngày còn file ảnh hoặc video vào/ra trên đĩa và cũ hơn `retentionDays` ngày tính từ đầu ngày `today`.
    public func daysWithExpiredPhotos(retentionDays: Int, today: Date = .now) -> [DayKey] {
        expiredMedia(retentionDays: retentionDays, today: today).keys.sorted()
    }

    /// Xoá file ảnh và video vào/ra của các ngày quá hạn theo `photoRetentionDays`. Giờ vào/ra, ngày nghỉ và streak giữ nguyên.
    /// Trả về các ngày đã xoá để giao diện bỏ ảnh thu nhỏ đang nhớ.
    @discardableResult
    public func pruneExpiredPhotos(today: Date = .now) -> [DayKey] {
        guard let retentionDays = data.photoRetentionDays else { return [] }
        let mediaByDay = expiredMedia(retentionDays: retentionDays, today: today)
        guard !mediaByDay.isEmpty else { return [] }
        var removed = Set<String>()
        for name in Set(mediaByDay.values.joined()) {
            let url = photosDirectory.appending(component: name, directoryHint: .notDirectory)
            do {
                try FileManager.default.removeItem(at: url)
                removed.insert(name)
            } catch {
                Self.logger.error("Không xoá được tệp cũ: \(error.localizedDescription, privacy: .public)")
            }
        }
        guard !removed.isEmpty else { return [] }
        mediaRevision &+= 1
        let expired = mediaByDay.keys.filter { mediaByDay[$0]?.isDisjoint(with: removed) == false }.sorted()
        var updated = data
        var metadataChanged = false

        for key in expired {
            if var checkIn = updated.checkins[key] {
                if let name = checkIn.videoFile, !Self.fileExists(photosDirectory.appending(component: name)) {
                    checkIn.videoFile = nil
                    metadataChanged = true
                }
                if let name = checkIn.checkOut?.videoFile, !Self.fileExists(photosDirectory.appending(component: name)) {
                    checkIn.checkOut?.videoFile = nil
                    metadataChanged = true
                }
                updated.checkins[key] = checkIn
            }
        }

        if metadataChanged {
            data = updated
            do {
                try write(updated)
            } catch {
                Self.logger.error("Không lưu được attendance.json sau khi dọn video cũ: \(error.localizedDescription, privacy: .public)")
            }
            onChange?(data)
        }
        return expired
    }

    private func expiredMedia(retentionDays: Int, today: Date) -> [DayKey: Set<String>] {
        let todayStart = calendar.startOfDay(for: today)
        guard let cutoff = calendar.date(byAdding: .day, value: -retentionDays, to: todayStart),
              let contents = try? FileManager.default.contentsOfDirectory(atPath: photosDirectory.path(percentEncoded: false)),
              !contents.isEmpty else { return [:] }
        let existing = Set(contents)
        var expired: [DayKey: Set<String>] = [:]
        var retained = Set<String>()
        for (key, checkIn) in data.checkins {
            let names = mediaNames(for: checkIn) + legacyMediaNames(for: key)
            let present = Set(names.filter(existing.contains))
            guard !present.isEmpty else { continue }
            if let day = calendar.date(for: key), day < cutoff {
                expired[key] = present
            } else {
                retained.formUnion(present)
            }
        }
        return expired.compactMapValues { names in
            let removable = names.subtracting(retained)
            return removable.isEmpty ? nil : removable
        }
    }

    private func mediaNames(for checkIn: CheckIn?) -> [String] {
        [checkIn?.photoFile, checkIn?.videoFile, checkIn?.secondaryPhotoFile,
         checkIn?.checkOut?.photoFile, checkIn?.checkOut?.videoFile, checkIn?.checkOut?.secondaryPhotoFile]
            .compactMap { $0 }.filter { !$0.isEmpty }
    }

    private func legacyMediaNames(for key: DayKey) -> [String] {
        [
            Self.photoFileName(for: key), "\(key)-out.jpg",
            "\(key).mp4", "\(key)-out.mp4", "\(key)-pip.jpg", "\(key)-out-pip.jpg",
        ]
    }

    private func removeMediaIfPresent(_ name: String) {
        let url = photosDirectory.appending(path: name, directoryHint: .notDirectory)
        guard Self.fileExists(url) else { return }
        mediaRevision &+= 1
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Self.logger.error("Không xoá được tệp cũ: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func fileExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    // MARK: - Lưu trữ

    /// Áp thay đổi, lưu xuống đĩa (lỗi chỉ được ghi log) và báo `onChange` nếu dữ liệu thật sự đổi.
    private func update(_ change: (inout AttendanceData) -> Void) {
        var updated = data
        change(&updated)
        guard updated != data else { return }
        data = updated
        do {
            try write(updated)
        } catch {
            Self.logger.error("Không lưu được attendance.json: \(error.localizedDescription, privacy: .public)")
        }
        onChange?(data)
    }

    private func write(_ data: AttendanceData) throws {
        try FileManager.default.createDirectory(
            at: dataURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(data).write(to: dataURL, options: .atomic)
    }

    /// JSON nằm trong App Group để widget đọc được. Lần đầu chép file cũ sang (giữ nguyên bản cũ làm dự phòng);
    /// không có App Group hoặc chép lỗi thì dùng tiếp file cũ để không mất dữ liệu.
    static func resolveDataURL(legacy: URL, shared: URL?, fileManager: FileManager) -> URL {
        guard let shared else { return legacy }
        let sharedExists = fileManager.fileExists(atPath: shared.path(percentEncoded: false))
        guard !sharedExists, fileManager.fileExists(atPath: legacy.path(percentEncoded: false)) else { return shared }
        do {
            try fileManager.createDirectory(at: shared.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.copyItem(at: legacy, to: shared)
            return shared
        } catch {
            logger.error("Không chép được attendance.json sang App Group: \(error.localizedDescription, privacy: .public)")
            return legacy
        }
    }

    private static func load(from url: URL, fileManager: FileManager) -> AttendanceData {
        guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else { return AttendanceData() }
        do {
            return try JSONDecoder().decode(AttendanceData.self, from: Data(contentsOf: url))
        } catch {
            logger.error("attendance.json hỏng, đổi tên và dùng dữ liệu mặc định: \(error.localizedDescription, privacy: .public)")
            preserveCorruptFile(at: url, fileManager: fileManager)
            return AttendanceData()
        }
    }

    private static func preserveCorruptFile(at url: URL, fileManager: FileManager) {
        let corruptURL = url.deletingLastPathComponent()
            .appending(path: "attendance.corrupt.json", directoryHint: .notDirectory)
        do {
            if fileManager.fileExists(atPath: corruptURL.path(percentEncoded: false)) {
                try fileManager.removeItem(at: corruptURL)
            }
            try fileManager.moveItem(at: url, to: corruptURL)
        } catch {
            logger.error("Không đổi tên được file hỏng: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func userDirectory(_ directory: FileManager.SearchPathDirectory, fileManager: FileManager) -> URL {
        if let url = fileManager.urls(for: directory, in: .userDomainMask).first { return url }
        return fileManager.temporaryDirectory
    }

    private static func photoFileName(for key: DayKey) -> String { "\(key).jpg" }

    nonisolated static func jpegData(from photo: UIImage, compact: Bool = false) throws -> Data {
        // `size` tính bằng point; đổi sang pixel thật rồi thu về cạnh dài tối đa (1600px, hoặc 800px khi ảnh nhẹ).
        let maxSide = compact ? compactPhotoSide : maxPhotoSide
        let quality = compact ? compactJpegQuality : jpegQuality
        let pixelSize = CGSize(width: photo.size.width * photo.scale, height: photo.size.height * photo.scale)
        let longest = max(pixelSize.width, pixelSize.height)
        guard longest > 0 else { throw AttendanceStoreError.imageEncodingFailed }
        let ratio = min(1, maxSide / longest)
        let target = CGSize(
            width: max(1, (pixelSize.width * ratio).rounded()),
            height: max(1, (pixelSize.height * ratio).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let jpeg = renderer.jpegData(withCompressionQuality: quality) { _ in
            photo.draw(in: CGRect(origin: .zero, size: target))
        }
        guard !jpeg.isEmpty else { throw AttendanceStoreError.imageEncodingFailed }
        return jpeg
    }
}

extension AttendanceStore {
    /// Tạo tệp tạm để chia sẻ. Bên gọi có thể xoá thư mục tạm chứa tệp sau khi chia sẻ xong.
    public func createBackup() async throws -> URL {
        try await createBackup(recordingCompletion: true)
    }

    /// Trình lưu tệp hoãn ghi mốc cho đến khi người dùng lưu thành công.
    func createBackup(recordingCompletion: Bool) async throws -> URL {
        let snapshot = data
        let revision = mediaRevision
        var namingCalendar = Calendar(identifier: .gregorian)
        namingCalendar.timeZone = calendar.timeZone
        let preferences = AttendanceBackupPreferences(defaults: backupDefaults)
        let url = try await backupArchive.create(
            data: snapshot, preferences: preferences, mediaDirectory: photosDirectory,
            day: namingCalendar.dayKey(for: .now)
        )
        do {
            try Task.checkCancellation()
            guard data == snapshot, mediaRevision == revision else { throw AttendanceBackupError.dataChanged }
        } catch {
            await backupArchive.remove(url.deletingLastPathComponent())
            throw error
        }

        if recordingCompletion { recordBackupCompletion() }
        return url
    }

    func recordBackupCompletion() {
        let now = Date()
        backupDefaults?.set(now, forKey: Self.lastBackupDateKey)
        lastBackupDate = now
    }

    public func inspectBackup(at url: URL) async throws -> AttendanceBackupSummary {
        try await backupArchive.inspect(url)
    }

    public func restoreBackup(from url: URL, matching summary: AttendanceBackupSummary) async throws {
        let snapshot = data
        let revision = mediaRevision
        let stagingName = ".imin-restore-\(UUID().uuidString)"
        let stagedAttendance = dataURL.deletingLastPathComponent().appending(path: "\(stagingName).json")
        let stagedMedia = photosDirectory.deletingLastPathComponent().appending(path: stagingName)
        let restored = try await backupArchive.stage(
            url, matching: summary, attendance: stagedAttendance, media: stagedMedia
        )
        do {
            try Task.checkCancellation()
            guard data == snapshot, mediaRevision == revision else { throw AttendanceBackupError.dataChanged }
            try installBackup(attendance: stagedAttendance, media: stagedMedia)
        } catch {
            await backupArchive.remove(stagedAttendance)
            if error as? AttendanceBackupError != .rollbackFailed {
                await backupArchive.remove(stagedMedia)
            }
            throw error
        }

        mediaRevision &+= 1
        restored.preferences.apply(to: backupDefaults)
        data = restored.data
        ThumbnailCache.shared.forget(Array(data.checkins.keys))
        onChange?(data)
        await backupArchive.remove(stagedMedia)
    }

    private func installBackup(attendance: URL, media: URL) throws {
        let liveMedia = photosDirectory.path
        let stagedMedia = media.path
        let hasMedia = Self.fileExists(photosDirectory)

        // The app and widget read JSON in the App Group, while media lives in Documents.
        // Exchange media first so the old directory is available until JSON has been replaced.
        let flags = UInt32(hasMedia ? RENAME_SWAP : RENAME_EXCL)
        guard renamex_np(stagedMedia, liveMedia, flags) == 0 else {
            throw AttendanceBackupError.cannotRestore
        }
        guard rename(attendance.path, dataURL.path) == 0 else {
            guard renamex_np(liveMedia, stagedMedia, flags) == 0 else {
                throw AttendanceBackupError.rollbackFailed
            }
            throw AttendanceBackupError.cannotRestore
        }
    }
}
