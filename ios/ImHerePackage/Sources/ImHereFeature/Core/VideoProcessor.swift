import AVFoundation
import UIKit

/// Xuất video ngắn (.mp4 H.264, tối đa 5 giây) và cắt khung ảnh đại diện ở ~0.5 giây.
enum VideoProcessor {
    static let maxDurationSeconds: Double = 5.0
    static let thumbnailTargetSeconds: Double = 0.5

    static let standardPreset = AVAssetExportPreset1280x720
    static let compactPreset = AVAssetExportPreset640x480

    struct ExportedVideo: Sendable {
        let tempURL: URL
        let thumbnail: UIImage
    }

    /// Xuất lại video thành `.mp4` H.264, giữ âm thanh nếu được yêu cầu, cắt tối đa 5 giây,
    /// đồng thời trích ảnh đại diện ở ~0.5s (tự xoay theo `preferredTransform`).
    /// Chạy ngoài main thread; lỗi thì tự dọn file tạm và ném `AttendanceStoreError.videoExportFailed`.
    static func export(
        sourceURL: URL, compact: Bool, cropToSelfie: Bool = false, includeAudio: Bool = false
    ) async throws -> ExportedVideo {
        let tempURL = FileManager.default.temporaryDirectory
            .appending(path: "imhere-export-\(UUID().uuidString).mp4", directoryHint: .notDirectory)

        do {
            let asset = AVURLAsset(url: sourceURL)
            let duration = try await asset.load(.duration)
            let durationSeconds = CMTimeGetSeconds(duration)
            guard durationSeconds.isFinite, durationSeconds > 0 else {
                throw AttendanceStoreError.videoExportFailed
            }

            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard let sourceVideoTrack = videoTracks.first else {
                throw AttendanceStoreError.videoExportFailed
            }
            let preferredTransform = try await sourceVideoTrack.load(.preferredTransform)

            let clampedSeconds = min(durationSeconds, maxDurationSeconds)
            let timeRange = CMTimeRange(
                start: .zero,
                duration: CMTime(seconds: clampedSeconds, preferredTimescale: 600)
            )
            let composition = AVMutableComposition()
            guard let compositionTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw AttendanceStoreError.videoExportFailed
            }
            try compositionTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: .zero)
            compositionTrack.preferredTransform = preferredTransform

            if includeAudio, let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first {
                let audioRange = timeRange.intersection(try await sourceAudio.load(.timeRange))
                if audioRange.duration > .zero {
                    guard let audio = composition.addMutableTrack(
                        withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid
                    ) else { throw AttendanceStoreError.videoExportFailed }
                    try audio.insertTimeRange(audioRange, of: sourceAudio, at: audioRange.start)
                }
            }

            let preset = cropToSelfie ? AVAssetExportPresetHighestQuality : (compact ? compactPreset : standardPreset)
            guard let session = AVAssetExportSession(asset: composition, presetName: preset) else {
                throw AttendanceStoreError.videoExportFailed
            }
            if cropToSelfie {
                let sourceSize = try await sourceVideoTrack.load(.naturalSize)
                let bounds = CGRect(origin: .zero, size: sourceSize).applying(preferredTransform)
                let outputSize = SelfieFraming.outputSize(fitting: bounds.size, maxHeight: compact ? 640 : 1020)
                guard outputSize.width > 0, outputSize.height > 0 else {
                    throw AttendanceStoreError.videoExportFailed
                }
                let transform = preferredTransform.concatenating(SelfieFraming.aspectFill(from: bounds, to: outputSize))
                let frameRate = try await sourceVideoTrack.load(.nominalFrameRate)
                let framesPerSecond = frameRate.isFinite && frameRate > 0 ? min(120, max(1, frameRate.rounded())) : 30
                let frameDuration = CMTime(value: 1, timescale: Int32(framesPerSecond))
                session.videoComposition = selfieComposition(
                    track: compositionTrack,
                    transform: transform,
                    size: outputSize,
                    timeRange: timeRange,
                    frameDuration: frameDuration
                )
            }
            session.shouldOptimizeForNetworkUse = true
            try await session.export(to: tempURL, as: .mp4)

            let thumbnail = try await generateThumbnail(from: tempURL)
            return ExportedVideo(tempURL: tempURL, thumbnail: thumbnail)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            if error is AttendanceStoreError {
                throw error
            }
            throw AttendanceStoreError.videoExportFailed
        }
    }

    static func hasAudio(_ url: URL) async throws -> Bool {
        try await !AVURLAsset(url: url).loadTracks(withMediaType: .audio).isEmpty
    }

    private static func selfieComposition(
        track: AVCompositionTrack,
        transform: CGAffineTransform,
        size: CGSize,
        timeRange: CMTimeRange,
        frameDuration: CMTime
    ) -> AVVideoComposition {
        if #available(iOS 26.0, *) {
            var layer = AVVideoCompositionLayerInstruction.Configuration(assetTrack: track)
            layer.setTransform(transform, at: .zero)
            let instruction = AVVideoCompositionInstruction(configuration: .init(
                layerInstructions: [AVVideoCompositionLayerInstruction(configuration: layer)],
                timeRange: timeRange
            ))
            return AVVideoComposition(configuration: .init(
                frameDuration: frameDuration, instructions: [instruction], renderSize: size
            ))
        }
        return legacySelfieComposition(
            track: track, transform: transform, size: size, timeRange: timeRange, frameDuration: frameDuration
        )
    }

    @available(iOS, deprecated: 26.0)
    private static func legacySelfieComposition(
        track: AVCompositionTrack,
        transform: CGAffineTransform,
        size: CGSize,
        timeRange: CMTimeRange,
        frameDuration: CMTime
    ) -> AVVideoComposition {
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(transform, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = timeRange
        instruction.layerInstructions = [layer]
        let crop = AVMutableVideoComposition()
        crop.instructions = [instruction]
        crop.renderSize = size
        crop.frameDuration = frameDuration
        return crop
    }

    static func generateThumbnail(from videoURL: URL) async throws -> UIImage {
        let asset = AVURLAsset(url: videoURL)
        let duration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        let targetSeconds = (seconds.isFinite && seconds > 0.6)
            ? thumbnailTargetSeconds
            : max(0, (seconds.isFinite ? seconds : 0) * 0.5)

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)

        let targetTime = CMTime(seconds: targetSeconds, preferredTimescale: 600)
        let cgImage: CGImage
        do {
            cgImage = try await generator.image(at: targetTime).image
        } catch {
            cgImage = try await generator.image(at: .zero).image
        }
        return UIImage(cgImage: cgImage)
    }
}
