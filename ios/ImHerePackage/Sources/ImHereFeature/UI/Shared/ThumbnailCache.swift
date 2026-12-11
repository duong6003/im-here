import Observation
import ImageIO
import UIKit

/// Ảnh selfie thu nhỏ, cache trong bộ nhớ theo key (ngày + loại ảnh + giờ + revision + cỡ).
/// Tra cache đồng bộ trên main actor; đọc file + thu nhỏ chạy ngoài main actor.
@MainActor
@Observable
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    /// Cạnh dài tối đa (pixel) của từng cỡ ảnh.
    enum Size: Int, Sendable {
        case cell = 300
        case card = 1000
        case full = 1600
    }

    /// Tăng mỗi khi chụp lại để buộc ảnh cũ không hiện lại (vì chụp lại ảnh vào giữ nguyên giờ đến).
    private(set) var revisions: [String: Int] = [:]
    private var primingRevision = 0

    @ObservationIgnored
    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 400
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    @ObservationIgnored
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    private nonisolated static let decoders: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    private static func slotKey(dayKey: DayKey, kind: PhotoKind) -> String {
        "\(dayKey)|\(kind.rawValue)"
    }

    func revision(for dayKey: DayKey, kind: PhotoKind) -> Int {
        revisions[Self.slotKey(dayKey: dayKey, kind: kind)] ?? 0
    }

    /// Đánh dấu ảnh của ngày/loại này vừa thay đổi; trả về revision mới để nạp sẵn cache.
    @discardableResult
    func bumpRevision(dayKey: DayKey, kind: PhotoKind) -> Int {
        let slot = Self.slotKey(dayKey: dayKey, kind: kind)
        let next = (revisions[slot] ?? 0) + 1
        revisions[slot] = next
        return next
    }

    /// Ảnh của các ngày này vừa bị xoá khỏi đĩa: buộc nạp lại để hiện ô trống thay vì ảnh cũ còn nhớ.
    func forget(_ dayKeys: [DayKey]) {
        for dayKey in dayKeys {
            bumpRevision(dayKey: dayKey, kind: .checkIn)
            bumpRevision(dayKey: dayKey, kind: .checkOut)
        }
    }

    func key(dayKey: DayKey, kind: PhotoKind, time: Date, size: Size, secondary: Bool = false) -> String {
        let rev = revision(for: dayKey, kind: kind)
        return "\(dayKey)|\(kind.rawValue)|\(time.timeIntervalSince1970)|r\(rev)|\(size.rawValue)\(secondary ? "|pip" : "")"
    }

    func cached(_ key: String) -> UIImage? {
        // A view may have rendered before the asynchronous prime filled the cache.
        _ = primingRevision
        return cache.object(forKey: key as NSString)
    }

    /// Ảnh thu nhỏ từ file; `nil` nếu thiếu file hoặc không đọc được.
    func image(at url: URL, key: String, size: Size) async -> UIImage? {
        if let hit = cached(key) { return hit }
        if let running = inFlight[key] { return await running.value }
        let maxSide = CGFloat(size.rawValue)
        let task = Task {
            await withCheckedContinuation { continuation in
                Self.decoders.addOperation {
                    continuation.resume(returning: Self.load(url: url, maxSide: maxSide))
                }
            }
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image { store(image, key: key) }
        return image
    }

    /// Đưa sẵn ảnh vừa chụp vào cache để thẻ hiện ngay, không chờ đọc lại file.
    func prime(_ photo: UIImage, key: String, size: Size) async {
        let maxSide = CGFloat(size.rawValue)
        let image = await Task.detached(priority: .userInitiated) {
            Self.downscale(photo, maxSide: maxSide)
        }.value
        guard let image else { return }
        store(image, key: key)
        primingRevision &+= 1
    }

    private func store(_ image: UIImage, key: String) {
        guard let bitmap = image.cgImage else { return }
        cache.setObject(image, forKey: key as NSString, cost: bitmap.bytesPerRow * bitmap.height)
    }

    private nonisolated static func load(url: URL, maxSide: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxSide),
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options).map { UIImage(cgImage: $0) }
    }

    private nonisolated static func downscale(_ image: UIImage, maxSide: CGFloat) -> UIImage? {
        let pixel = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longest = max(pixel.width, pixel.height)
        guard longest > 0 else { return nil }
        let ratio = min(1, maxSide / longest)
        let target = CGSize(
            width: max(1, (pixel.width * ratio).rounded()),
            height: max(1, (pixel.height * ratio).rounded())
        )
        return image.preparingThumbnail(of: target) ?? image.preparingForDisplay() ?? image
    }
}
