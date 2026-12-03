import AVFoundation
import CoreImage
import AppKit

enum CameraPhase: Equatable {
    case idle, requesting, starting, live, denied, failed(String)
}
private final class PhotoDelivery: NSObject, AVCapturePhotoCaptureDelegate {
    let finish: (Result<Data, Error>) -> Void
    private var result: Result<Data, Error>?
    init(_ finish: @escaping (Result<Data, Error>) -> Void) { self.finish = finish }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error { result = .failure(error) }
        else if let data = photo.fileDataRepresentation() { result = .success(data) }
        else { result = .failure(MirrorError("The camera returned an empty photo. Try the shutter again.")) }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        finish(error.map { .failure($0) } ?? result ?? .failure(MirrorError("The capture was interrupted. Please try again.")))
    }
}

private final class FrameRenderer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let queue = DispatchQueue(label: "com.adityacyber.adimirror.frames", qos: .userInteractive)
    var epoch = 0
    var look = Look.original
    var amount = 0.75
    var thumbnails = false
    let handShutter = VictoryShutter()
    var handShutterEnabled = true
    var source: CVPixelBuffer?
    private var lastPreview = 0.0, lastThumbs = 0.0
    var deliver: ((Int, CGImage, [Look: CGImage]?) -> Void)?
    func reset(_ next: Int) {
        epoch = next; source = nil; lastPreview = 0; lastThumbs = 0; handShutter.reset()
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard epoch != 0, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        source = buffer
        let now = ProcessInfo.processInfo.systemUptime
        if handShutterEnabled { handShutter.sample(buffer,token: epoch,now: now) }
        guard now - lastPreview >= 1.0/32 else { return }
        lastPreview = now
        autoreleasepool {
            let raw = CIImage(cvPixelBuffer: buffer).oriented(.upMirrored)
            let scale = min(1, 1440 / max(raw.extent.width,raw.extent.height))
            let base = raw.transformed(by: .init(scaleX: scale, y: scale))
            let image = look.apply(base, amount: amount)
            guard let cg = Imaging.context.createCGImage(image, from: image.extent, format: .RGBA8,
                                                         colorSpace: Imaging.color, deferred: false) else { return }
            var tiles: [Look: CGImage]?
            if thumbnails && now - lastThumbs >= 0.55 {
                lastThumbs = now
                let factor = 100 / max(base.extent.width,base.extent.height)
                let tiny = base.transformed(by: .init(scaleX: factor, y: factor))
                var values: [Look: CGImage] = [:]
                for look in Look.allCases {
                    let tile = look.apply(tiny, amount: amount)
                    values[look] = Imaging.context.createCGImage(tile, from: tile.extent, format: .RGBA8,
                                                                 colorSpace: Imaging.color, deferred: false)
                }
                tiles = values
            }
            deliver?(epoch, cg, tiles)
        }
    }
}
// Coalesce frames when the main thread is busy. Only the newest preview waits for presentation.
private final class FrameMailbox {
    private let lock = NSLock()
    private var latest: (Int, CGImage, [Look:CGImage]?)?
    var receive: ((Int, CGImage, [Look:CGImage]?) -> Void)?
    func put(_ epoch: Int, _ frame: CGImage, _ tiles: [Look:CGImage]?) {
        lock.lock()
        let scheduled = latest != nil
        let retained = latest?.0 == epoch ? latest?.2 : nil
        latest = (epoch, frame, tiles ?? retained)
        lock.unlock()
        if !scheduled {
            DispatchQueue.main.async {
                self.lock.lock(); let value = self.latest; self.latest = nil; self.lock.unlock()
                if let value { self.receive?(value.0, value.1, value.2) }
            }
        }
    }
}
final class PreviewFrames: ObservableObject {
    @Published var image: CGImage?
    @Published var tiles: [Look: CGImage] = [:]
}
final class Camera: NSObject, ObservableObject {
    @Published private(set) var phase = CameraPhase.idle
    @Published private(set) var aspect: CGFloat = 16/9
    @Published private(set) var capturing = 0
    @Published private(set) var effects = CameraEffects()
    private var watchedDevice: AVCaptureDevice?
    private var effectsObservation: EffectsObservation?
    let frames = PreviewFrames()
    private let session = AVCaptureSession()
    private let control = DispatchQueue(label: "com.adityacyber.adimirror.session", qos: .userInitiated)
    private let renderer = FrameRenderer()
    private let mailbox = FrameMailbox()
    private var photo: AVCapturePhotoOutput?
    private var delegates: [Int64: PhotoDelivery] = [:]
    private var observers: [NSObjectProtocol] = []
    private var epoch = 0
    private var needed = false
    private let gate = NSLock()
    private var allowed = 0
    private var startTimeout: DispatchWorkItem?
    var report: ((String) -> Void)?
    var onVictory: (() -> Void)?
    var onGestureError: (() -> Void)?
    private let permissionStatus: () -> AVAuthorizationStatus
    private let requestPermission: (@escaping (Bool) -> Void) -> Void
    init(permissionStatus: @escaping () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .video) },
         requestPermission: @escaping (@escaping (Bool) -> Void) -> Void = { AVCaptureDevice.requestAccess(for: .video, completionHandler: $0) }) {
        self.permissionStatus = permissionStatus
        self.requestPermission = requestPermission
        super.init()
        renderer.handShutter.fire = { [weak self] token in
            DispatchQueue.main.async {
                guard let self, self.isAllowed(token), self.phase == .live else { return }
                self.onVictory?()
            }
        }
        renderer.handShutter.failed = { [weak self] token in
            DispatchQueue.main.async { if self?.isAllowed(token) == true { self?.onGestureError?() } }
        }
        renderer.deliver = { [weak mailbox] in mailbox?.put($0,$1,$2) }
        mailbox.receive = { [weak self] token, image, tiles in
            guard let self, self.needed, self.epoch == token, self.phase == .starting || self.phase == .live else { return }
            if self.phase != .live {
                self.startTimeout?.cancel()
                self.phase = .live
            }
            let ratio = CGFloat(image.width) / CGFloat(image.height)
            if abs(self.aspect - ratio) > 0.001 { self.aspect = ratio }
            self.frames.image = image
            if let tiles { self.frames.tiles = tiles }
        }
        let nc = NotificationCenter.default
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification,
                     AVCaptureSession.interruptionEndedNotification, AVCaptureDevice.wasDisconnectedNotification,
                     AVCaptureDevice.wasConnectedNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, self.needed else { return }
                if let owner = note.object as? AVCaptureSession, owner !== self.session { return }
                switch note.name {
                case AVCaptureSession.interruptionEndedNotification, AVCaptureDevice.wasConnectedNotification:
                    if case .failed = self.phase { self.retry() }
                case AVCaptureDevice.wasDisconnectedNotification:
                    let disconnected = (note.object as? AVCaptureDevice)?.uniqueID
                    self.control.async {
                        guard self.session.inputs.compactMap({ ($0 as? AVCaptureDeviceInput)?.device.uniqueID }).contains(where: { $0 == disconnected }) else { return }
                        DispatchQueue.main.async { if self.needed { self.fail("The camera was disconnected. Reconnect it and try again.") } }
                    }
                default:
                    let error = note.userInfo?[AVCaptureSessionErrorKey] as? Error
                    self.fail(error?.localizedDescription ?? "The camera is busy. Finish using it in the other app, then retry.")
                }
            })
        }
    }
    deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    private func permit(_ value: Int) { gate.lock(); allowed = value; gate.unlock() }
    private func isAllowed(_ value: Int) -> Bool { gate.lock(); defer { gate.unlock() }; return value != 0 && allowed == value }
    func setNeeded(_ value: Bool) {
        guard needed != value else { return }
        needed = value
        epoch += 1
        permit(value ? epoch : 0)
        if value { authorize(epoch) }
        else {
            startTimeout?.cancel()
            effects = CameraEffects()
            frames.image = nil; frames.tiles = [:]; phase = .idle
            control.async { self.stop() }
        }
    }
    func retry() { guard needed else { return }; setNeeded(false); setNeeded(true) }
    private func fail(_ message: String) {
        permit(0)
        startTimeout?.cancel()
        frames.image = nil; frames.tiles = [:]; phase = .failed(message)
        control.async { self.stop() }
    }
    private func authorize(_ token: Int) {
        switch permissionStatus() {
        case .authorized: start(token)
        case .notDetermined:
            phase = .requesting
            requestPermission { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self, self.isAllowed(token) else { return }
                    if granted { self.start(token) } else { self.phase = .denied }
                }
            }
        default: phase = .denied
        }
    }
    private func start(_ token: Int) {
        phase = .starting
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.isAllowed(token), self.phase == .starting else { return }
            self.fail("The camera has not delivered a frame. Check its connection or close another camera app, then retry.")
        }
        startTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now()+10, execute: timeout)
        control.async {
            guard self.isAllowed(token) else { return }
            do {
                let device = try self.configure()
                CameraEffects.prepare(device)
                if let still = self.photo, let maximum = device.activeFormat.supportedMaxPhotoDimensions.max(by: {
                    Int64($0.width)*Int64($0.height) < Int64($1.width)*Int64($1.height)
                }) { still.maxPhotoDimensions = maximum }
                self.watchedDevice = device
                self.effectsObservation = EffectsObservation(device: device) { [weak self, weak device] in
                    guard let self, let device else { return }
                    self.control.async { self.refreshEffects(device, token) }
                }
                self.refreshEffects(device, token)
                guard self.isAllowed(token) else { self.stop(); return }
                self.renderer.queue.sync { self.renderer.reset(token) }
                self.session.startRunning()
            } catch {
                self.stop()
                DispatchQueue.main.async {
                    if self.isAllowed(token) { self.fail(error.localizedDescription) }
                }
            }
        }
    }
    private func stop() {
        effectsObservation = nil; watchedDevice = nil
        if session.isRunning { session.stopRunning() }
        renderer.queue.sync { renderer.reset(0) }
        session.beginConfiguration()
        session.outputs.forEach(session.removeOutput)
        session.inputs.forEach(session.removeInput)
        photo = nil
        session.commitConfiguration()
    }
    private func refreshEffects(_ device: AVCaptureDevice, _ token: Int) {
        guard isAllowed(token), device === watchedDevice else { return }
        let value = CameraEffects(device: device)
        DispatchQueue.main.async {
            if self.isAllowed(token), self.effects != value { self.effects = value }
        }
    }
    func setCenterStage(_ enabled: Bool) {
        let token = epoch
        control.async {
            guard self.isAllowed(token), let device = self.watchedDevice, device.activeFormat.isCenterStageSupported else { return }
            AVCaptureDevice.centerStageControlMode = .cooperative
            AVCaptureDevice.isCenterStageEnabled = enabled
            self.refreshEffects(device, token)
        }
    }
    private func configure() throws -> AVCaptureDevice {
        let device = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified).devices.first
            ?? AVCaptureDevice.default(for: .video)
        guard let device else { throw MirrorError("No camera was found. Connect a camera and try again.") }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw MirrorError("The camera is unavailable. Close another camera app and retry.") }
        session.addInput(input)
        if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
        else if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
        let video = AVCaptureVideoDataOutput()
        video.alwaysDiscardsLateVideoFrames = true
        video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        video.setSampleBufferDelegate(renderer, queue: renderer.queue)
        guard session.canAddOutput(video) else { throw MirrorError("The camera could not provide a live preview.") }
        session.addOutput(video)
        let still = AVCapturePhotoOutput()
        if session.canAddOutput(still) {
            session.addOutput(still)
            photo = still
        }
        for connection in session.connections where connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        return device
    }
    func setFilter(_ look: Look, _ amount: Double) { renderer.queue.async { self.renderer.look = look; self.renderer.amount = amount } }
    func setVictoryShutter(_ enabled: Bool) {
        renderer.queue.async {
            self.renderer.handShutterEnabled = enabled
            self.renderer.handShutter.reset()
        }
    }
    func setThumbnails(_ active: Bool) {
        renderer.queue.async { self.renderer.thumbnails = active }
        if !active { frames.tiles = [:] }
    }
    func shoot(_ receive: @escaping (Data) -> Void) {
        guard needed, phase == .live else { return }
        let token = epoch
        capturing += 1
        let finish: (Result<Data, Error>) -> Void = { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.capturing -= 1
                switch result { case .success(let data): receive(data); case .failure(let error): self.report?(error.localizedDescription) }
            }
        }
        control.async {
            guard self.isAllowed(token), self.session.isRunning else {
                finish(.failure(MirrorError("The preview closed before the camera could take this photo."))); return
            }
            if let photo = self.photo, photo.availablePhotoCodecTypes.contains(.jpeg),
               let device = self.watchedDevice, !CameraEffects.needsVideoFrame(device) {
                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                if photo.maxPhotoDimensions.width > 0 { settings.maxPhotoDimensions = photo.maxPhotoDimensions }
                let id = settings.uniqueID
                let delivery = PhotoDelivery { result in
                    finish(result)
                    self.control.async { self.delegates[id] = nil }
                }
                self.delegates[id] = delivery
                photo.capturePhoto(with: settings, delegate: delivery)
            } else {
                // Preserve native video effects and support video-only cameras with the full current frame.
                self.renderer.queue.async {
                    guard self.isAllowed(token), let buffer = self.renderer.source,
                          let data = Imaging.context.jpegRepresentation(of: CIImage(cvPixelBuffer: buffer),
                            colorSpace: Imaging.color, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 1.0]) else {
                        finish(.failure(MirrorError("A camera frame was unavailable. Please try again."))); return
                    }
                    finish(.success(data))
                }
            }
        }
    }
}
