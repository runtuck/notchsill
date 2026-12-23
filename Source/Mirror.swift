// The camera mirror. The camera runs only while the Mirror tab is open in front of you: it stops when the panel closes,
// the display sleeps or the Mac locks. Nothing is recorded; frames go straight from macOS to the screen.

import AVFoundation
import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class MirrorModel {
    enum Status: Equatable { case off, asking, running, denied, noCamera, failed }

    private(set) var status: Status = .off
    @ObservationIgnored let layer = AVCaptureVideoPreviewLayer()
    @ObservationIgnored private var session: AVCaptureSession?
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Starting and stopping run on one queue, in order, so a quick open and close can't leave the camera on.
    @ObservationIgnored private let queue = DispatchQueue(label: "io.github.runtuck.notchsill.camera")
    #if SNAPSHOT || UITEST
    var demoImage: NSImage?
    #endif

    init() { layer.videoGravity = .resizeAspectFill }

    func start() {
        guard !wanted else { return }
        #if SNAPSHOT || UITEST
        if demoImage != nil { status = .running; return }
        #endif
        wanted = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: run()
        case .notDetermined:
            status = .asking
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        // Closed while macOS was asking: stay off.
                        guard self.wanted else { return }
                        if ok { self.run() } else { self.status = .denied }
                    }
                }
            }
        default: status = .denied
        }
    }

    private func run() {
        guard wanted, session == nil else { return }
        guard let camera = AVCaptureDevice.default(for: .video) else { status = .noCamera; return }
        let s = AVCaptureSession()
        s.beginConfiguration()
        if s.canSetSessionPreset(.high) { s.sessionPreset = .high }
        guard let input = try? AVCaptureDeviceInput(device: camera), s.canAddInput(input) else { status = .failed; return }
        s.addInput(input)
        s.commitConfiguration()
        layer.session = s
        if let c = layer.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
        observers.append(NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: s, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.wanted else { return }; self.stop(); self.status = .failed }
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: camera, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.wanted else { return }; self.stop(); self.status = .noCamera }
        })
        session = s
        status = .running
        nonisolated(unsafe) let live = s
        queue.async { live.startRunning() }
    }

    func stop() {
        wanted = false
        status = .off
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        guard let s = session else { return }
        session = nil
        layer.session = nil
        nonisolated(unsafe) let dead = s
        queue.async {
            dead.stopRunning()
            for input in dead.inputs { dead.removeInput(input) }
        }
    }
}

struct CameraLayer: NSViewRepresentable {
    let mirror: MirrorModel

    final class Host: NSView {
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.sublayers?.forEach { $0.frame = bounds }
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> Host {
        let v = Host()
        v.wantsLayer = true
        v.layer?.addSublayer(mirror.layer)
        return v
    }

    func updateNSView(_ v: Host, context: Context) { v.needsLayout = true }
}
