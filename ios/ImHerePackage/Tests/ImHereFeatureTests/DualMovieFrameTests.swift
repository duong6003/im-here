import AVFoundation
import CoreImage
import Testing
@testable import ImHereFeature

@Test func videoInsetFollowsAllFourCorners() {
    let canvas = CGRect(origin: .zero, size: DualMovieFrame.size)
    let main = CIImage(color: .blue).cropped(to: canvas)
    let inset = CIImage(color: .red).cropped(to: canvas)
    let context = CIContext()
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)

    for corner in PiPCorner.allCases {
        let frame = DualMovieFrame.composite(main: main, inset: inset, corner: corner)
        #expect(frame.extent == canvas)
        let placement = PhotoPiPStyle.camera.rect(in: canvas.size, corner: corner)
        let center = CGRect(x: Int(placement.midX), y: Int(canvas.height - placement.midY), width: 1, height: 1)
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(frame, toBitmap: &pixel, rowBytes: 4, bounds: center, format: .RGBA8, colorSpace: colorSpace)
        #expect(pixel == [255, 0, 0, 255])

        let background = CGRect(x: Int(canvas.midX), y: Int(canvas.midY), width: 1, height: 1)
        context.render(frame, toBitmap: &pixel, rowBytes: 4, bounds: background, format: .RGBA8, colorSpace: colorSpace)
        #expect(pixel == [0, 0, 255, 255])
    }
}

@Test func dualMovieWriterEncodesTwoSyntheticCameraFeeds() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mov")
    defer { try? FileManager.default.removeItem(at: url) }
    try await DualMovieFixture().record(to: url)
    let asset = AVURLAsset(url: url)
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    let size = try await track.load(.naturalSize)
    #expect(size == DualMovieFrame.size)
    let duration = try await asset.load(.duration).seconds
    #expect(duration > 0.4 && duration <= VideoProcessor.maxDurationSeconds)
    #expect(try await asset.loadTracks(withMediaType: .audio).isEmpty)
}

@Test func dualMovieStartsAfterAnIsolatedInsetFrame() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mov")
    defer { try? FileManager.default.removeItem(at: url) }
    try await DualMovieFixture().record(to: url, insetStartupGap: true)

    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let firstFrame = try await generator.image(at: .zero).image
    let placement = PhotoPiPStyle.camera.rect(in: DualMovieFrame.size, corner: .bottomTrailing)
    let center = CGRect(x: Int(placement.midX), y: Int(DualMovieFrame.size.height - placement.midY), width: 1, height: 1)
    var pixel = [UInt8](repeating: 0, count: 4)
    CIContext().render(CIImage(cgImage: firstFrame), toBitmap: &pixel, rowBytes: 4, bounds: center,
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    #expect(pixel[1] > pixel[0], "The saved clip starts with the running inset feed after the startup gap")
}

private actor DualMovieFixture {
    private let queue = DispatchSerialQueue(label: "imin.dual-camera-fixture")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    func record(to url: URL, insetStartupGap: Bool = false) async throws {
        let front = AVCaptureVideoDataOutput()
        let back = AVCaptureVideoDataOutput()
        let recorder = try DualMovieRecorder(
            url: url, primary: front, secondary: back, audio: nil, corner: .bottomTrailing, started: {}
        )
        let main = try makePixels(color: .blue)
        let inset = try makePixels(color: .red)
        let runningInset = insetStartupGap ? try makePixels(color: .green) : inset
        let frames = Task {
            defer { recorder.stop() }
            for index in 0..<24 {
                let time = CMTime(value: Int64(index), timescale: 30)
                if index == 0 {
                    recorder.consume(try sample(buffer: inset, at: time), from: back)
                } else if !insetStartupGap || index >= 7 {
                    recorder.consume(try sample(buffer: runningInset, at: time), from: back)
                }
                recorder.consume(try sample(buffer: main, at: time), from: front)
                try await Task.sleep(for: .milliseconds(25))
            }
        }
        try await withCheckedThrowingContinuation { recorder.start(on: queue, untilStopped: $0) }
        try await frames.value
        try await recorder.finish()
    }

    private func makePixels(color: CIColor) throws -> CVPixelBuffer {
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(nil, 120, 160, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pixels)
        let buffer = try #require(pixels)
        let rect = CGRect(x: 0, y: 0, width: 120, height: 160)
        CIContext().render(CIImage(color: color).cropped(to: rect), to: buffer)
        return buffer
    }

    private func sample(buffer: CVPixelBuffer, at time: CMTime) throws -> CMSampleBuffer {
        var description: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &description)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: time,
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        let format = try #require(description)
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: buffer, formatDescription: format,
            sampleTiming: &timing, sampleBufferOut: &sample
        )
        try #require(status == noErr)
        return try #require(sample)
    }
}
