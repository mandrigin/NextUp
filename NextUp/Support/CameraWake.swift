import AVFoundation
import Foundation

// All session and frame state is confined to one serial queue. No audio input,
// preview, file output or network path. Only motion and availability reach the UI.
final class CameraWake: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Event: Sendable { case ready, motion, unavailable }
    private let report: @MainActor @Sendable (Event) -> Void
    private let queue = DispatchQueue(label: "NextUp.camera", qos: .utility)
    private let threshold: Int
    private var session: AVCaptureSession?
    private var detector = MotionDetector()
    private var lastFrame = 0.0
    private var watchdog: DispatchSourceTimer?

    init(threshold: Int, report: @escaping @MainActor @Sendable (Event) -> Void) {
        self.threshold = threshold
        self.report = report
    }

    private func send(_ event: Event) {
        Task { @MainActor in report(event) }
    }

    func start() {
        queue.async { self.configure() }
    }

    func stop() {
        queue.async {
            self.watchdog?.cancel()
            self.watchdog = nil
            self.session?.stopRunning()
            self.session = nil
        }
    }

    private func configure() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera) else { return send(.unavailable) }
        let session = AVCaptureSession()
        if session.canSetSessionPreset(.low) { session.sessionPreset = .low }
        guard session.canAddInput(input) else { return send(.unavailable) }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { return send(.unavailable) }
        session.addOutput(output)
        self.session = session
        session.startRunning()
        guard session.isRunning else { return send(.unavailable) }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: 3)
        timer.setEventHandler { [weak self] in
            guard let self, ProcessInfo.processInfo.systemUptime - self.lastFrame > 4 else { return }
            self.send(.unavailable)
        }
        watchdog = timer
        timer.resume()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard session != nil, now - lastFrame >= 0.2,
              let image = CMSampleBufferGetImageBuffer(sampleBuffer),
              CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(image) else { return }
        let width = CVPixelBufferGetWidth(image)
        let height = CVPixelBufferGetHeight(image)
        let stride = CVPixelBufferGetBytesPerRow(image)
        var grid = [Int]()
        grid.reserveCapacity(32 * 24)
        for row in 0..<24 {
            let line = base.advanced(by: ((2 * row + 1) * height / 48) * stride).assumingMemoryBound(to: UInt8.self)
            for column in 0..<32 {
                let i = ((2 * column + 1) * width / 64) * 4
                grid.append((Int(line[i]) + 2 * Int(line[i + 1]) + Int(line[i + 2])) / 4)
            }
        }
        if lastFrame == 0 { send(.ready) }
        lastFrame = now
        if detector.observe(grid, threshold: threshold) { send(.motion) }
    }
}
