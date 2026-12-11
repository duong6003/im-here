import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

enum DualMovieFrame {
    static let size = CGSize(width: 504, height: 720)

    static func composite(main: CIImage, inset: CIImage, corner: PiPCorner) -> CIImage {
        let canvas = CGRect(origin: .zero, size: size)
        let placement = PhotoPiPStyle.camera.rect(in: size, corner: corner)
        let frame = CGRect(x: placement.minX, y: size.height - placement.maxY,
                           width: placement.width, height: placement.height)
        let inner = frame.insetBy(dx: 2, dy: 2)
        let background = fill(main, into: canvas)
        let border = roundedRectangle(frame, radius: 18).composited(over: background)
        let blend = CIFilter.blendWithAlphaMask()
        blend.inputImage = fill(inset, into: inner)
        blend.backgroundImage = border
        blend.maskImage = roundedRectangle(inner, radius: 16)
        return (blend.outputImage ?? border).cropped(to: canvas)
    }

    private static func fill(_ image: CIImage, into rect: CGRect) -> CIImage {
        let transform = SelfieFraming.aspectFill(from: image.extent, to: rect.size)
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY))
        return image.transformed(by: transform).cropped(to: rect)
    }

    private static func roundedRectangle(_ rect: CGRect, radius: Float) -> CIImage {
        let filter = CIFilter.roundedRectangleGenerator()
        filter.extent = rect
        filter.radius = radius
        filter.color = .white
        return filter.outputImage ?? CIImage(color: .white).cropped(to: rect)
    }
}

/// The session actor and the AVFoundation delegates both use the session's serial executor.
/// The writer finishes only after the delegates have stopped appending samples.
final class DualMovieRecorder: NSObject, @unchecked Sendable,
    AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let primary: AVCaptureVideoDataOutput
    private let secondary: AVCaptureVideoDataOutput
    private let audio: AVCaptureAudioDataOutput?
    private let corner: PiPCorner
    private let writer: AVAssetWriter
    private let picture: AVAssetWriterInput
    private let sound: AVAssetWriterInput?
    private let buffers: AVAssetWriterInputPixelBufferAdaptor
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
    private let limit = CMTime(seconds: VideoProcessor.maxDurationSeconds, preferredTimescale: 600)
    private let started: @Sendable () -> Void
    private var continuation: CheckedContinuation<Void, any Error>?
    private var firstFrame: CMTime?
    private var lastFrame: CMTime?
    private var frameDuration = CMTime(value: 1, timescale: 30)
    private var insetFrame: (pixels: CVPixelBuffer, time: CMTime)?
    private var startupPair: (main: CMTime, inset: CMTime)?
    private var rendererPrepared = false

    init(
        url: URL, primary: AVCaptureVideoDataOutput, secondary: AVCaptureVideoDataOutput,
        audio: AVCaptureAudioDataOutput?, corner: PiPCorner, started: @escaping @Sendable () -> Void
    ) throws {
        self.primary = primary
        self.secondary = secondary
        self.audio = audio
        self.corner = corner
        self.started = started
        let width = Int(DualMovieFrame.size.width)
        let height = Int(DualMovieFrame.size.height)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_500_000],
        ])
        picture.expectsMediaDataInRealTime = true
        guard writer.canAdd(picture) else { throw SelfieCameraSession.Failure.configuration("dual video writer") }
        writer.add(picture)
        if let audio {
            guard let settings = audio.recommendedAudioSettingsForAssetWriter(writingTo: .mov) else {
                throw SelfieCameraSession.Failure.configuration("dual video audio settings")
            }
            let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
            sound.expectsMediaDataInRealTime = true
            guard writer.canAdd(sound) else { throw SelfieCameraSession.Failure.configuration("dual video audio writer") }
            writer.add(sound)
            self.sound = sound
        } else {
            sound = nil
        }
        self.writer = writer
        self.picture = picture
        buffers = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ])
    }

    func start(on queue: DispatchQueue, untilStopped: CheckedContinuation<Void, any Error>) {
        guard writer.startWriting() else {
            untilStopped.resume(throwing: writer.error ?? SelfieCameraSession.Failure.capture("start dual movie writer"))
            return
        }
        continuation = untilStopped
        primary.setSampleBufferDelegate(self, queue: queue)
        secondary.setSampleBufferDelegate(self, queue: queue)
        audio?.setSampleBufferDelegate(self, queue: queue)
    }

    func stop() {
        guard let continuation else { return }
        stopReceiving()
        guard let firstFrame, let lastFrame, writer.status == .writing else {
            let error = writer.error ?? SelfieCameraSession.Failure.capture("no dual video frames")
            writer.cancelWriting()
            continuation.resume(throwing: error)
            return
        }
        writer.endSession(atSourceTime: min(lastFrame + frameDuration, firstFrame + limit))
        picture.markAsFinished()
        sound?.markAsFinished()
        continuation.resume()
    }

    func finish() async throws {
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw writer.error ?? SelfieCameraSession.Failure.capture("finish dual movie writer")
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        consume(sample, from: output)
    }

    func consume(_ sample: CMSampleBuffer, from output: AVCaptureOutput) {
        guard continuation != nil else { return }
        let time = sample.presentationTimeStamp
        if output === audio {
            guard let firstFrame, let sound, sound.isReadyForMoreMediaData,
                  time >= firstFrame, time < firstFrame + limit else { return }
            if !sound.append(sample) { fail("append dual video audio") }
            return
        }
        guard let pixels = sample.imageBuffer else { return }
        if output === secondary {
            insetFrame = (pixels, time)
            return
        }
        // The cameras can start at different phases. Use the newest inset within a few frames.
        guard let inset = insetFrame, abs((time - inset.time).seconds) <= 0.15 else { return }
        appendFrame(main: pixels, inset: inset.pixels, time: time, insetTime: inset.time, duration: sample.duration)
    }

    private func appendFrame(main: CVPixelBuffer, inset: CVPixelBuffer, time: CMTime, insetTime: CMTime, duration: CMTime) {
        if let firstFrame, time >= firstFrame + limit {
            stop()
            return
        }
        guard lastFrame.map({ $0 < time }) ?? true, picture.isReadyForMoreMediaData else { return }

        let isFirstFrame = firstFrame == nil
        if isFirstFrame {
            if !rendererPrepared {
                prepareRenderer(main: main, inset: inset)
                rendererPrepared = true
            }
            guard hasSteadyStartup(main: time, inset: insetTime) else { return }
            writer.startSession(atSourceTime: time)
        }
        guard let pool = buffers.pixelBufferPool else {
            fail("dual movie pixel buffer pool")
            return
        }
        var result: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &result) == kCVReturnSuccess, let result else {
            if isFirstFrame { fail("allocate first dual video frame") }
            return
        }
        let image = DualMovieFrame.composite(main: CIImage(cvPixelBuffer: main),
                                            inset: CIImage(cvPixelBuffer: inset), corner: corner)
        context.render(image, to: result, bounds: image.extent, colorSpace: colorSpace)
        guard buffers.append(result, withPresentationTime: time) else {
            fail("append dual video frame")
            return
        }
        if duration.isNumeric, duration > .zero { frameDuration = duration }
        lastFrame = time
        if isFirstFrame {
            firstFrame = time
            started()
        }
    }

    private func hasSteadyStartup(main: CMTime, inset: CMTime) -> Bool {
        // Allow two frame intervals at the session's 30 fps, plus delivery jitter.
        let gap = CMTime(value: 3, timescale: 40)
        guard CMTimeAbsoluteValue(main - inset) <= gap else {
            startupPair = nil
            return false
        }
        let previous = startupPair
        guard previous.map({ $0.inset < inset && $0.main < main }) ?? true else { return false }
        startupPair = (main, inset)
        guard let previous else { return false }
        return main - previous.main <= gap && inset - previous.inset <= gap
    }

    private func prepareRenderer(main: CVPixelBuffer, inset: CVPixelBuffer) {
        let image = DualMovieFrame.composite(main: CIImage(cvPixelBuffer: main),
                                            inset: CIImage(cvPixelBuffer: inset), corner: corner)
        var scratch: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
        guard CVPixelBufferCreate(nil, Int(image.extent.width), Int(image.extent.height),
                                  kCVPixelFormatType_32BGRA, attributes, &scratch) == kCVReturnSuccess,
              let scratch else { return }
        let destination = CIRenderDestination(pixelBuffer: scratch)
        destination.colorSpace = colorSpace
        try? context.prepareRender(image, from: image.extent, to: destination, at: .zero)
    }

    private func fail(_ event: String) {
        guard let continuation else { return }
        stopReceiving()
        let error = writer.error ?? SelfieCameraSession.Failure.capture(event)
        writer.cancelWriting()
        continuation.resume(throwing: error)
    }

    private func stopReceiving() {
        continuation = nil
        primary.setSampleBufferDelegate(nil, queue: nil)
        secondary.setSampleBufferDelegate(nil, queue: nil)
        audio?.setSampleBufferDelegate(nil, queue: nil)
        insetFrame = nil
    }
}
