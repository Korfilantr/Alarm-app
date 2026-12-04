import Foundation
import AVFoundation
import Vision
import SwiftUI
import CoreMotion

/// Counts squats from the camera using on-device body pose (Vision).
/// A rep is: standing (knee angle above `standAngle`) -> down (below `downAngle`) -> standing.
final class CameraSquatCounter: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @MainActor @Published var reps = 0
    @MainActor @Published var kneeAngle: Double?
    @MainActor @Published var hint = "Step back until your whole body is in view"
    @MainActor @Published var joints: [CGPoint] = []          // normalized, top-left origin, for the overlay
    @MainActor @Published var bones: [(CGPoint, CGPoint)] = []
    @MainActor @Published var isDown = false
    @MainActor @Published var cameraDenied = false

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "rise.camera")
    private let request = VNDetectHumanBodyPoseRequest()
    private var useFront = true
    private var configured = false

    // Only touched on `queue`.
    private var down = false
    private var count = 0
    private var frame = 0
    private var lastSeen = Date.distantPast
    private var downAngle: Double = 110
    private let standAngle: Double = 155

    func configure(strictness: Strictness, front: Bool) {
        queue.async {
            switch strictness {
            case .easy: self.downAngle = 125
            case .normal: self.downAngle = 110
            case .strict: self.downAngle = 95
            }
            self.useFront = front
        }
    }

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                Task { @MainActor in self.cameraDenied = true }
                return
            }
            self.queue.async {
                self.setUpIfNeeded()
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    func reset() {
        queue.async {
            self.count = 0
            self.down = false
        }
        Task { @MainActor in self.reps = 0 }
    }

    func switchCamera() {
        queue.async {
            self.useFront.toggle()
            self.configured = false
            self.session.beginConfiguration()
            for input in self.session.inputs { self.session.removeInput(input) }
            for output in self.session.outputs { self.session.removeOutput(output) }
            self.session.commitConfiguration()
            self.setUpIfNeeded()
        }
    }

    var isFront: Bool { useFront }

    private func setUpIfNeeded() {
        guard !configured else { return }
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        let position: AVCaptureDevice.Position = useFront ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        if let connection = output.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if useFront, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
        }
        session.commitConfiguration()
        configured = true
    }

    // MARK: Frames

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        frame += 1
        guard frame % 2 == 0, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let width = Double(CVPixelBufferGetWidth(pixelBuffer))
        let height = Double(CVPixelBufferGetHeight(pixelBuffer))
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return
        }
        guard let observation = request.results?.first,
              let points = try? observation.recognizedPoints(.all) else {
            publish(angle: nil, joints: [], bones: [], hint: "Step back until your whole body is in view")
            return
        }

        func p(_ name: VNHumanBodyPoseObservation.JointName) -> VNRecognizedPoint? {
            guard let pt = points[name], pt.confidence > 0.3 else { return nil }
            return pt
        }
        // Angle at b between a and c, in pixel space so the aspect ratio doesn't distort it.
        func angle(_ a: VNRecognizedPoint, _ b: VNRecognizedPoint, _ c: VNRecognizedPoint) -> Double {
            let x1 = Double(a.location.x - b.location.x) * width, y1 = Double(a.location.y - b.location.y) * height
            let x2 = Double(c.location.x - b.location.x) * width, y2 = Double(c.location.y - b.location.y) * height
            let dot: Double = x1 * x2 + y1 * y2
            let mag: Double = (x1 * x1 + y1 * y1).squareRoot() * (x2 * x2 + y2 * y2).squareRoot()
            guard mag > 0 else { return 180 }
            let cosine: Double = Swift.max(-1.0, Swift.min(1.0, dot / mag))
            return Foundation.acos(cosine) * 180.0 / Double.pi
        }

        var angles: [Double] = []
        if let h = p(.leftHip), let k = p(.leftKnee), let a = p(.leftAnkle) { angles.append(angle(h, k, a)) }
        if let h = p(.rightHip), let k = p(.rightKnee), let a = p(.rightAnkle) { angles.append(angle(h, k, a)) }

        // Overlay
        let chain: [(VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName)] = [
            (.leftShoulder, .rightShoulder), (.leftShoulder, .leftHip), (.rightShoulder, .rightHip), (.leftHip, .rightHip),
            (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
            (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        ]
        func norm(_ pt: VNRecognizedPoint) -> CGPoint { CGPoint(x: pt.location.x, y: 1 - pt.location.y) }
        var segs: [(CGPoint, CGPoint)] = []
        for (a, b) in chain {
            if let pa = p(a), let pb = p(b) { segs.append((norm(pa), norm(pb))) }
        }
        let dots = points.values.filter { $0.confidence > 0.3 }.map(norm)

        guard !angles.isEmpty else {
            publish(angle: nil, joints: dots, bones: segs, hint: "Make sure your hips, knees and ankles are in view")
            return
        }
        lastSeen = Date()
        let knee = angles.min() ?? 180
        var counted = false
        if !down && knee < downAngle {
            down = true
        } else if down && knee > standAngle {
            down = false
            count += 1
            counted = true
        }
        let hint = down ? "Now stand up" : (knee > standAngle ? "Squat down" : "Lower…")
        let current = count
        let isDown = down
        Task { @MainActor in
            self.kneeAngle = knee
            self.joints = dots
            self.bones = segs
            self.hint = hint
            self.isDown = isDown
            if counted { self.reps = current }
        }
    }

    private func publish(angle: Double?, joints: [CGPoint], bones: [(CGPoint, CGPoint)], hint: String) {
        Task { @MainActor in
            self.kneeAngle = angle
            self.joints = joints
            self.bones = bones
            self.hint = hint
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            if let c = previewLayer.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 {
                c.videoRotationAngle = 90
            }
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// Counts squats with the phone held against the chest, using its motion sensors.
final class PhoneMotionSquatCounter: ObservableObject {
    @Published var reps = 0
    private let motion = CMMotionManager()
    private var detector = MotionRepDetector(strictness: .normal)

    func start(strictness: Strictness) {
        detector = MotionRepDetector(strictness: strictness)
        reps = 0
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 50.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let m = data else { return }
            let g = m.gravity
            let u = m.userAcceleration
            let vertical = u.x * g.x + u.y * g.y + u.z * g.z
            if self.detector.add(verticalAcceleration: vertical, at: m.timestamp) {
                self.reps = self.detector.reps
            }
        }
    }

    func stop() { motion.stopDeviceMotionUpdates() }
}
