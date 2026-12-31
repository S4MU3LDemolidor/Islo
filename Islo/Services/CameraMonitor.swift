import AVFoundation
import Observation

/// Runs the camera and microphone for the mirror. Both are off unless someone asks to see themselves.
@Observable
final class CameraMonitor {
    enum State { case off, starting, on, denied, missing }

    struct Camera: Identifiable, Equatable {
        var id: String
        var name: String
    }

    private(set) var state: State = .off
    private(set) var cameras: [Camera] = []
    private(set) var level = 0.0
    private(set) var hearsMicrophone = false
    var selectedID: String? { didSet { defaults.set(selectedID, forKey: "camera.selected") } }

    @ObservationIgnored let worker = CaptureWorker()
    @ObservationIgnored private let audio: AudioMonitor
    @ObservationIgnored private let defaults: UserDefaults
    /// Goes up each time the mirror is switched on or off, so a slow start can tell it's no longer wanted.
    @ObservationIgnored private var request = 0

    init(audio: AudioMonitor, defaults: UserDefaults = .standard) {
        self.audio = audio
        self.defaults = defaults
        selectedID = defaults.string(forKey: "camera.selected")
        worker.onLevel = { [weak self] level in
            Task { @MainActor in self?.level = level }
        }
        for change in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: change, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.devicesChanged() }
            }
        }
    }

    var isActive: Bool { state == .on || state == .starting }

    private var current: Camera? { cameras.first { $0.id == selectedID } ?? cameras.first }
    var selectedName: String { current?.name ?? "" }

    func selectNext() {
        guard let current, let index = cameras.firstIndex(of: current) else { return }
        select(cameras[(index + 1) % cameras.count])
    }

    func turnOn() {
        guard !isActive else { return }
        request += 1
        let current = request
        state = .starting
        Task {
            let mayFilm = await Prompts.during { await AVCaptureDevice.requestAccess(for: .video) }
            guard current == request else { return }
            guard mayFilm else { return state = .denied }
            refreshCameras()
            guard let camera = self.current else { return state = .missing }

            let mayListen = await Prompts.during { await AVCaptureDevice.requestAccess(for: .audio) }
            guard current == request else { return }
            hearsMicrophone = mayListen
            audio.isMetering = mayListen
            await worker.start(cameraID: camera.id, listens: mayListen)
            // Closed while the camera was warming up: make sure the green light goes off.
            guard current == request else { return worker.stop() }
            state = .on
        }
    }

    func turnOff() {
        guard state != .off else { return }
        request += 1
        state = .off
        level = 0
        worker.stop { [weak self] in
            Task { @MainActor in
                guard let self, self.state == .off else { return }
                self.audio.isMetering = false
            }
        }
    }

    func select(_ camera: Camera) {
        selectedID = camera.id
        guard state == .on else { return }
        Task { await worker.start(cameraID: camera.id, listens: hearsMicrophone) }
    }

    /// Falls back to another camera when the one in use is unplugged.
    private func devicesChanged() {
        guard state == .on else { return }
        let before = current
        refreshCameras()
        guard let now = current else {
            turnOff()
            return state = .missing
        }
        if now != before { Task { await worker.start(cameraID: now.id, listens: hearsMicrophone) } }
    }

    #if DEBUG
    func simulate(level: Double) {
        (state, hearsMicrophone, self.level) = (.on, true, level)
    }
    #endif

    private func refreshCameras() {
        cameras = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified
        ).devices.map { Camera(id: $0.uniqueID, name: $0.localizedName) }
    }

    /// Turns a level in decibels into 0...1, where normal speech sits around the middle.
    nonisolated static func meter(decibels: Float) -> Double {
        min(max(Double(decibels + 52) / 46, 0), 1)
    }
}

/// Owns the capture session. Everything that touches it runs on one background queue, because starting a camera is slow.
nonisolated final class CaptureWorker: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    var onLevel: (@Sendable (Double) -> Void)?

    private let queue = DispatchQueue(label: "app.islo.camera", qos: .userInitiated)
    private var lastReport = Date.distantPast
    private var peak: Float = -160

    func start(cameraID: String, listens: Bool) async {
        await withCheckedContinuation { done in
            queue.async { [self] in
                configure(cameraID: cameraID, listens: listens)
                if !session.isRunning { session.startRunning() }
                done.resume()
            }
        }
    }

    func stop(_ finished: (@Sendable () -> Void)? = nil) {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
            session.inputs.forEach(session.removeInput)
            session.outputs.forEach(session.removeOutput)
            finished?()
        }
    }

    private func configure(cameraID: String, listens: Bool) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
        if let camera = AVCaptureDevice(uniqueID: cameraID), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) {
            session.addInput(input)
        }
        guard listens, let microphone = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: microphone), session.canAddInput(input) else { return }
        session.addInput(input)
        let output = AVCaptureAudioDataOutput()
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        peak = max(peak, connection.audioChannels.map(\.averagePowerLevel).max() ?? -160)
        guard -lastReport.timeIntervalSinceNow > 0.06 else { return }
        onLevel?(CameraMonitor.meter(decibels: peak))
        (lastReport, peak) = (.now, -160)
    }
}
