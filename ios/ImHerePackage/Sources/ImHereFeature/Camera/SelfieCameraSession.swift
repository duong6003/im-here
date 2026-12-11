import AVFoundation
import SwiftUI
import UIKit

/// AVFoundation owns the preview connection on the session executor. UIKit only hosts and sizes the layer.
final class SelfieCameraPreviewSource: @unchecked Sendable {
    fileprivate let session: AVCaptureSession
    private let front = AVCaptureVideoPreviewLayer()
    private let back = AVCaptureVideoPreviewLayer()

    @MainActor
    init(mode: CameraCaptureMode) {
        #if targetEnvironment(simulator)
        session = AVCaptureSession()
        #else
        session = mode == .dual ? AVCaptureMultiCamSession() : AVCaptureSession()
        #endif
        front.videoGravity = .resizeAspectFill
        back.videoGravity = .resizeAspectFill
    }

    fileprivate func layer(for facing: CameraFacing) -> AVCaptureVideoPreviewLayer {
        facing == .front ? front : back
    }

    var notificationSource: AnyObject { session }
}

struct SelfieCameraPreview: UIViewRepresentable {
    let source: SelfieCameraPreviewSource
    let facing: CameraFacing
    let fadeDuration: Double
    let onFocus: ((CGPoint, CGPoint) -> Void)?

    func makeUIView(context: Context) -> PreviewView {
        PreviewView(layer: source.layer(for: facing))
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.setPreviewLayer(source.layer(for: facing), fadeDuration: fadeDuration)
        view.onFocus = onFocus
    }

    final class PreviewView: UIView {
        private var previewLayer: AVCaptureVideoPreviewLayer
        var onFocus: ((CGPoint, CGPoint) -> Void)?

        init(layer: AVCaptureVideoPreviewLayer) {
            previewLayer = layer
            super.init(frame: .zero)
            self.layer.addSublayer(layer)
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(focus(_:))))
        }

        func setPreviewLayer(_ preview: AVCaptureVideoPreviewLayer, fadeDuration: Double) {
            guard previewLayer !== preview || preview.superlayer !== layer else { return }
            if previewLayer !== preview {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = fadeDuration
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                layer.add(fade, forKey: "camera-switch")
                if previewLayer.superlayer === layer { previewLayer.removeFromSuperlayer() }
                previewLayer = preview
            }
            layer.addSublayer(preview)
            setNeedsLayout()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard previewLayer.superlayer === layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer.frame = bounds
            CATransaction.commit()
        }

        @objc private func focus(_ gesture: UITapGestureRecognizer) {
            let point = gesture.location(in: self)
            let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: point)
            onFocus?(point, devicePoint)
        }
    }
}

actor SelfieCameraSession {
    enum Failure: LocalizedError {
        case missingCamera
        case configuration(String)
        case notRunning
        case capture(String)

        var errorDescription: String? {
            switch self {
            case .missingCamera: "Failure.missingCamera"
            case .configuration(let step): "Failure.configuration at \(step)"
            case .notRunning: "Failure.notRunning: isRunning=false isInterrupted=false after startRunning"
            case .capture(let reason): "Failure.capture: \(reason)"
            }
        }
    }

    // startRunning/stopRunning block, so camera work has a dedicated serial executor.
    private let queue = DispatchSerialQueue(label: "imin.selfie-camera")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    nonisolated let preview: SelfieCameraPreviewSource
    nonisolated let mode: CameraCaptureMode
    private var session: AVCaptureSession { preview.session }
    private let movies = AVCaptureMovieFileOutput()
    private var cameras: [CameraFacing: Camera] = [:]
    private var capturingPhoto = false
    private var movieDelegate: MovieDelegate?
    private var dualMovie: DualMovieRecorder?
    private var preparedDualVideo: DualVideoOutputs?

    private struct DualVideoOutputs {
        let front = AVCaptureVideoDataOutput()
        let back = AVCaptureVideoDataOutput()

        var all: [AVCaptureOutput] { [front, back] }

        subscript(facing: CameraFacing) -> AVCaptureVideoDataOutput {
            facing == .front ? front : back
        }
    }

    private final class Camera {
        let device: AVCaptureDevice
        let layer: AVCaptureVideoPreviewLayer
        let photos = AVCapturePhotoOutput()
        var videoPort: AVCaptureInput.Port?
        var rotation: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?
        var desiredRotation: CGFloat = 90

        init(device: AVCaptureDevice, layer: AVCaptureVideoPreviewLayer) {
            self.device = device
            self.layer = layer
        }
    }

    init(preview: SelfieCameraPreviewSource, mode: CameraCaptureMode) {
        self.preview = preview
        self.mode = mode
    }

    static func availableModes() -> [CameraCaptureMode] {
        #if targetEnvironment(simulator)
        return [.front, .back, .dual]
        #else
        let hasFront = device(for: .front) != nil
        let hasBack = device(for: .back) != nil
        var modes: [CameraCaptureMode] = []
        if hasFront { modes.append(.front) }
        if hasBack { modes.append(.back) }
        if AVCaptureMultiCamSession.isMultiCamSupported, dualDevices() != nil { modes.append(.dual) }
        return modes
        #endif
    }

    private static func device(for facing: CameraFacing) -> AVCaptureDevice? {
        if facing == .front {
            return AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    private static func dualDevices() -> (front: AVCaptureDevice, back: AVCaptureDevice)? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .builtInTrueDepthCamera], mediaType: .video, position: .unspecified
        )
        guard let back = device(for: .back) else { return nil }
        let fronts = [device(for: .front), AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)]
        for front in fronts.compactMap({ $0 }) {
            if discovery.supportedMultiCamDeviceSets.contains(where: { $0.contains(front) && $0.contains(back) }) {
                return (front, back)
            }
        }
        return nil
    }

    func start() throws -> Bool {
        try Task.checkCancellation()
        if cameras.isEmpty { try configure() }
        try Task.checkCancellation()
        if !session.isRunning { session.startRunning() }
        let isRunning = session.isRunning
        guard isRunning || session.isInterrupted else { throw Failure.notRunning }
        return isRunning
    }

    func stop() {
        stopMovie()
        if session.isRunning { session.stopRunning() }
    }

    private func configure() throws {
        let movieFacing: CameraFacing = mode == .back ? .back : .front
        try configureGraph(movieFacing: movieFacing)
        if mode != .dual, let camera = cameras[movieFacing] {
            // The single-camera preview uses AVFoundation's implicit connection after commit.
            camera.layer.session = session
            guard let previewConnection = camera.layer.connection else {
                session.beginConfiguration()
                clearGraph()
                session.commitConfiguration()
                throw Failure.configuration("preview connection missing")
            }
            let connections = [previewConnection, camera.photos.connection(with: .video), movies.connection(with: .video)]
            for connection in connections.compactMap({ $0 }) { configure(connection, facing: movieFacing) }
        }
        if let connection = movies.connection(with: .video),
           movies.supportedOutputSettingsKeys(for: connection).contains(AVVideoCodecKey),
           movies.availableVideoCodecTypes.contains(.h264) {
            movies.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.h264], for: connection)
        }
        movies.maxRecordedDuration = CMTime(seconds: VideoProcessor.maxDurationSeconds, preferredTimescale: 600)

        for (facing, camera) in cameras {
            let coordinator = AVCaptureDevice.RotationCoordinator(device: camera.device, previewLayer: camera.layer)
            camera.rotation = coordinator
            camera.observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) {
                [weak self] _, change in
                guard let angle = change.newValue else { return }
                Task { await self?.updateRotation(angle: angle, facing: facing) }
            }
            updateRotation(angle: coordinator.videoRotationAngleForHorizonLevelPreview, facing: facing)
        }
    }

    private func configureGraph(movieFacing: CameraFacing) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        do {
            if let multiCam = session as? AVCaptureMultiCamSession {
                guard let devices = Self.dualDevices() else { throw Failure.missingCamera }
                try addMultiCamCamera(devices.front, facing: .front)
                try addMultiCamCamera(devices.back, facing: .back)
                if multiCam.hardwareCost > 1 {
                    for input in session.inputs.compactMap({ $0 as? AVCaptureDeviceInput }) {
                        try setMultiCamFormat(for: input, maxWidth: 1280, maxHeight: 960)
                    }
                }
                guard multiCam.hardwareCost <= 1 else { throw Failure.configuration("MultiCam hardware budget") }
                // Attach video outputs before the live preview starts to avoid reconfiguring it at the shutter.
                prepareDualVideoOutputs(in: multiCam)
            } else {
                guard let device = Self.device(for: movieFacing) else { throw Failure.missingCamera }
                if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
                try addSingleCamera(device, facing: movieFacing)
            }
        } catch {
            clearGraph()
            throw error
        }
    }

    private func clearGraph() {
        preparedDualVideo = nil
        for facing in [CameraFacing.front, .back] { preview.layer(for: facing).session = nil }
        for connection in session.connections { session.removeConnection(connection) }
        for output in session.outputs { session.removeOutput(output) }
        for input in session.inputs { session.removeInput(input) }
        cameras.removeAll()
    }

    private func addSingleCamera(_ device: AVCaptureDevice, facing: CameraFacing) throws {
        let camera = Camera(device: device, layer: preview.layer(for: facing))
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw Failure.configuration("canAddInput") }
        session.addInput(input)
        guard session.canAddOutput(camera.photos) else { throw Failure.configuration("canAddOutput(photos)") }
        session.addOutput(camera.photos)
        guard session.canAddOutput(movies) else { throw Failure.configuration("canAddOutput(movies)") }
        session.addOutput(movies)
        cameras[facing] = camera
    }

    private func addMultiCamCamera(_ device: AVCaptureDevice, facing: CameraFacing) throws {
        let camera = Camera(device: device, layer: preview.layer(for: facing))
        let input = try AVCaptureDeviceInput(device: device)
        try setMultiCamFormat(for: input, maxWidth: 1920, maxHeight: 1440)
        guard session.canAddInput(input) else { throw Failure.configuration("canAddInput") }
        session.addInputWithNoConnections(input)
        guard let port = input.ports.first(where: { $0.mediaType == .video }) else {
            throw Failure.configuration("video port")
        }
        camera.layer.setSessionWithNoConnection(session)
        try connect(AVCaptureConnection(inputPort: port, videoPreviewLayer: camera.layer), facing: facing)
        try addOutput(camera.photos, port: port, facing: facing)
        camera.videoPort = port
        cameras[facing] = camera
    }

    private func setMultiCamFormat(for input: AVCaptureDeviceInput, maxWidth: Int32, maxHeight: Int32) throws {
        let device = input.device
        let candidates = device.formats.filter { format in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return format.isMultiCamSupported && size.width <= maxWidth && size.height <= maxHeight
                && format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
        }
        let binned = candidates.filter(\.isVideoBinned)
        let formats = maxWidth <= 1280 && !binned.isEmpty ? binned : candidates
        guard let format = formats.max(by: { lhs, rhs in
            let left = CMVideoFormatDescriptionGetDimensions(lhs.formatDescription)
            let right = CMVideoFormatDescriptionGetDimensions(rhs.formatDescription)
            return left.width * left.height < right.width * right.height
        }) else {
            throw Failure.configuration("MultiCam format")
        }
        try device.lockForConfiguration()
        device.activeFormat = format
        device.unlockForConfiguration()
        input.videoMinFrameDurationOverride = CMTime(value: 1, timescale: 30)
    }

    private func addOutput(_ output: AVCaptureOutput, port: AVCaptureInput.Port, facing: CameraFacing) throws {
        guard session.canAddOutput(output) else { throw Failure.configuration("canAddOutput") }
        session.addOutputWithNoConnections(output)
        try connect(AVCaptureConnection(inputPorts: [port], output: output), facing: facing)
    }

    private func connect(_ connection: AVCaptureConnection, facing: CameraFacing) throws {
        guard session.canAddConnection(connection) else { throw Failure.configuration("canAddConnection") }
        session.addConnection(connection)
        configure(connection, facing: facing)
    }

    private func configure(_ connection: AVCaptureConnection, facing: CameraFacing) {
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = facing == .front
        }
        if connection.isVideoStabilizationSupported {
            connection.preferredVideoStabilizationMode = .off
        }
    }

    private func updateRotation(angle: CGFloat, facing: CameraFacing) {
        guard let camera = cameras[facing] else { return }
        camera.desiredRotation = angle
        guard !capturingPhoto, movieDelegate == nil, dualMovie == nil else { return }
        let angle = ((angle / 90).rounded() * 90).truncatingRemainder(dividingBy: 360)
        let movie = facing == (mode == .back ? .back : .front) ? movies.connection(with: .video) : nil
        let preparedVideo = preparedDualVideo?[facing].connection(with: .video)
        for connection in [camera.layer.connection, camera.photos.connection(with: .video), movie, preparedVideo].compactMap({ $0 }) {
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        }
    }

    func focus(at point: CGPoint, facing: CameraFacing) {
        guard let device = cameras[facing]?.device, session.isRunning,
              (0...1).contains(point.x), (0...1).contains(point.y) else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = point
                device.exposureMode = .continuousAutoExposure
            }
        } catch {
            // Capture still works with the current focus and exposure.
        }
    }

    func takePhoto(primary: CameraFacing, corner: PiPCorner) async throws -> CapturedPhoto {
        try Task.checkCancellation()
        let facings = mode == .dual ? [primary, primary.other] : [primary]
        let outputs = try facings.map { facing in
            guard let output = cameras[facing]?.photos else { throw Failure.missingCamera }
            _ = try captureConnection(for: output, inFlight: capturingPhoto || dualMovie != nil, event: "takePhoto preflight")
            return output
        }

        capturingPhoto = true
        defer {
            capturingPhoto = false
            refreshRotation()
        }
        let (results, continuation) = AsyncStream<(CameraFacing, Result<Data, any Error>)>.makeStream()
        let delegates = facings.map { facing in
            PhotoDelegate { result in continuation.yield((facing, result)) }
        }
        // Submit both shutters on the session executor before awaiting either result.
        for (output, delegate) in zip(outputs, delegates) {
            let settings = AVCapturePhotoSettings()
            if mode == .dual { settings.photoQualityPrioritization = .speed }
            output.capturePhoto(with: settings, delegate: delegate)
        }

        // Keep draining callbacks if the UI cancels so a retake cannot overlap a pending shutter.
        let count = outputs.count
        let images = await Task {
            var received: [CameraFacing: Result<Data, any Error>] = [:]
            for await (facing, result) in results {
                received[facing] = result
                if received.count == count { break }
            }
            return received
        }.value
        withExtendedLifetime(delegates) { continuation.finish() }
        try Task.checkCancellation()

        func image(for facing: CameraFacing) throws -> UIImage {
            guard let result = images[facing], let image = UIImage(data: try result.get()) else {
                throw Failure.capture("photo data missing or unreadable")
            }
            return SelfieFraming.cropPhoto(image)
        }
        return try CapturedPhoto(
            image: image(for: primary), secondary: mode == .dual ? image(for: primary.other) : nil,
            primaryCamera: primary, corner: corner
        )
    }

    private func refreshRotation() {
        for (facing, camera) in cameras { updateRotation(angle: camera.desiredRotation, facing: facing) }
    }

    func record(to url: URL, includeAudio: Bool, started: @escaping @Sendable () -> Void) async throws {
        try Task.checkCancellation()
        let connection = try captureConnection(for: movies, inFlight: movieDelegate != nil, event: "record preflight")
        let audioInput = try includeAudio ? connectMicrophone() : nil
        defer {
            movieDelegate = nil
            if let audioInput {
                session.beginConfiguration()
                session.removeInput(audioInput)
                session.commitConfiguration()
            }
            refreshRotation()
        }
        try Task.checkCancellation()
        let cameraType = cameras[mode == .back ? .back : .front]?.device.deviceType.rawValue ?? "unknown"
        let codec = movies.outputSettings(for: connection)[AVVideoCodecKey] as? String ?? "default"
        CameraDiagnostics.log(
            "record startRecording device=\(cameraType) preset=\(session.sessionPreset.rawValue) "
                + "codec=\(codec) rotation=\(connection.videoRotationAngle) maxSeconds=\(movies.maxRecordedDuration.seconds)",
            level: .info
        )
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let delegate = MovieDelegate(continuation, started: started)
            movieDelegate = delegate
            movies.startRecording(to: url, recordingDelegate: delegate)
        }
    }

    func recordDual(
        to url: URL, primary: CameraFacing, corner: PiPCorner, includeAudio: Bool,
        started: @escaping @Sendable () -> Void
    ) async throws {
        try Task.checkCancellation()
        guard mode == .dual, session.isRunning, !session.isInterrupted,
              !capturingPhoto, dualMovie == nil else {
            throw Failure.capture("dual camera not ready")
        }
        let prepared = preparedDualVideo
        let audioOutput = includeAudio ? AVCaptureAudioDataOutput() : nil
        let outputs: DualVideoOutputs
        let microphone: AVCaptureDeviceInput?
        if let prepared {
            outputs = prepared
            microphone = try audioOutput.map(addDualMovieAudio)
        } else {
            outputs = DualVideoOutputs()
            microphone = try configureDualMovie(outputs, audio: audioOutput)
        }
        defer {
            dualMovie = nil
            if prepared == nil {
                restoreDualPhotoOutputs(removing: outputs.all + [audioOutput].compactMap { $0 }, microphone: microphone)
            } else {
                if let audioOutput, let microphone {
                    session.beginConfiguration()
                    session.removeOutput(audioOutput)
                    session.removeInput(microphone)
                    session.commitConfiguration()
                }
                refreshRotation()
            }
        }

        let recorder = try DualMovieRecorder(url: url, primary: outputs[primary], secondary: outputs[primary.other],
                                             audio: audioOutput, corner: corner, started: started)
        try Task.checkCancellation()
        dualMovie = recorder
        // Bound startup and capture if the device stops delivering frames from either lens.
        let startupTimeout = Task {
            do {
                try await Task.sleep(for: .seconds(VideoProcessor.maxDurationSeconds + 3))
                if dualMovie === recorder { recorder.stop() }
            } catch is CancellationError {}
        }
        defer { startupTimeout.cancel() }
        try await withCheckedThrowingContinuation { continuation in
            recorder.start(on: queue, untilStopped: continuation)
        }
        try await recorder.finish()
    }

    private func prepareDualVideoOutputs(in multiCam: AVCaptureMultiCamSession) {
        let outputs = DualVideoOutputs()
        do {
            try connectDualVideoOutputs(outputs)
            guard multiCam.hardwareCost <= 1 else { throw Failure.configuration("combined dual video and photo hardware budget") }
            preparedDualVideo = outputs
        } catch {
            // Keep the photo graph usable on devices that can't run all outputs together.
            for output in outputs.all where session.outputs.contains(output) { session.removeOutput(output) }
            CameraDiagnostics.log("Use on-demand dual video outputs", error: error, level: .info)
        }
    }

    private func connectDualVideoOutputs(_ outputs: DualVideoOutputs) throws {
        for facing in [CameraFacing.front, .back] {
            guard let camera = cameras[facing], let port = camera.videoPort else { throw Failure.missingCamera }
            let output = outputs[facing]
            output.alwaysDiscardsLateVideoFrames = true
            if output.availableVideoPixelFormatTypes.contains(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) {
                output.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                ]
            }
            try addOutput(output, port: port, facing: facing)
            let angle = ((camera.desiredRotation / 90).rounded() * 90).truncatingRemainder(dividingBy: 360)
            if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }

    private func addDualMovieAudio(_ audio: AVCaptureAudioDataOutput) throws -> AVCaptureDeviceInput {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddOutput(audio) else { throw Failure.configuration("dual video audio output") }
        session.addOutputWithNoConnections(audio)
        do {
            return try connectMicrophone(to: audio)
        } catch {
            session.removeOutput(audio)
            throw error
        }
    }

    private func configureDualMovie(_ outputs: DualVideoOutputs, audio: AVCaptureAudioDataOutput?) throws -> AVCaptureDeviceInput? {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for camera in cameras.values { session.removeOutput(camera.photos) }
        var microphone: AVCaptureDeviceInput?
        do {
            try connectDualVideoOutputs(outputs)
            microphone = try audio.map(addDualMovieAudio)
            if let multiCam = session as? AVCaptureMultiCamSession, multiCam.hardwareCost > 1 {
                throw Failure.configuration("dual video hardware budget")
            }
            return microphone
        } catch {
            restoreDualPhotoOutputs(removing: outputs.all + [audio].compactMap { $0 }, microphone: microphone)
            throw error
        }
    }

    private func restoreDualPhotoOutputs(removing outputs: [AVCaptureOutput], microphone: AVCaptureDeviceInput?) {
        session.beginConfiguration()
        for output in outputs where session.outputs.contains(output) { session.removeOutput(output) }
        if let microphone { session.removeInput(microphone) }
        do {
            for (facing, camera) in cameras {
                guard let port = camera.videoPort else { throw Failure.missingCamera }
                try addOutput(camera.photos, port: port, facing: facing)
            }
        } catch {
            CameraDiagnostics.log("Restore dual photo capture", error: error)
            clearGraph()
        }
        session.commitConfiguration()
        refreshRotation()
    }

    private func connectMicrophone(to output: AVCaptureOutput? = nil) throws -> AVCaptureDeviceInput {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let device = AVCaptureDevice.default(for: .audio) else {
            throw Failure.configuration("microphone unavailable")
        }
        let input = try AVCaptureDeviceInput(device: device)
        guard let port = input.ports.first(where: { $0.mediaType == .audio }) else {
            throw Failure.configuration("microphone port unavailable")
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input) else { throw Failure.configuration("canAddInput(audio)") }
        session.addInputWithNoConnections(input)
        let connection = AVCaptureConnection(inputPorts: [port], output: output ?? movies)
        guard session.canAddConnection(connection) else {
            session.removeInput(input)
            throw Failure.configuration("canAddConnection(audio)")
        }
        session.addConnection(connection)
        return input
    }

    private func captureConnection(for output: AVCaptureOutput, inFlight: Bool, event: String) throws -> AVCaptureConnection {
        let connection = output.connection(with: .video)
        let isRunning = session.isRunning
        let isInterrupted = session.isInterrupted
        let isEnabled = connection?.isEnabled == true
        let isActive = connection?.isActive == true
        guard let connection, isRunning, !isInterrupted, !inFlight, isEnabled, isActive else {
            let failure = Failure.capture(
                "isRunning=\(isRunning) isInterrupted=\(isInterrupted) inFlight=\(inFlight) "
                    + "videoConnection=\(connection != nil) isEnabled=\(isEnabled) isActive=\(isActive)"
            )
            CameraDiagnostics.log(event, error: failure)
            throw failure
        }
        return connection
    }

    func stopMovie() {
        dualMovie?.stop()
        if movies.isRecording { movies.stopRecording() }
    }
}

private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: @Sendable (Result<Data, any Error>) -> Void
    // AVFoundation calls all photo delegate methods on one queue.
    private var processed: Result<Data, any Error>?

    init(_ completion: @escaping @Sendable (Result<Data, any Error>) -> Void) {
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        if let error {
            CameraDiagnostics.log("PhotoDelegate didFinishProcessingPhoto", error: error)
            processed = .failure(error)
        } else if let data = photo.fileDataRepresentation() {
            processed = .success(data)
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: (any Error)?
    ) {
        if let error {
            CameraDiagnostics.log("PhotoDelegate didFinishCapture", error: error)
            completion(.failure(error))
        } else if let processed {
            completion(processed)
        } else {
            let failure = SelfieCameraSession.Failure.capture("photo data missing")
            CameraDiagnostics.log("PhotoDelegate didFinishCapture", error: failure)
            completion(.failure(failure))
        }
    }
}

private final class MovieDelegate: NSObject, AVCaptureFileOutputRecordingDelegate {
    let completion: CheckedContinuation<Void, any Error>
    let started: @Sendable () -> Void

    init(_ completion: CheckedContinuation<Void, any Error>, started: @escaping @Sendable () -> Void) {
        self.completion = completion
        self.started = started
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        started()
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo fileURL: URL, from connections: [AVCaptureConnection], error: (any Error)?) {
        guard let error else {
            completion.resume()
            return
        }
        let finished = (error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        CameraDiagnostics.log("MovieDelegate didFinishRecording successfullyFinished=\(finished)", error: error,
                              level: finished ? .info : .error)
        completion.resume(with: finished ? .success(()) : .failure(error))
    }
}
