import SwiftUI
import UIKit

struct MorningFlowView: View {
    @EnvironmentObject var store: RiseStore
    @EnvironmentObject var alarms: AlarmService
    @Environment(\.scenePhase) private var scenePhase

    enum Step: Equatable { case lights, squats, done }

    @State private var step: Step = .lights
    @State private var lightsLaunched = false
    @State private var leftForShortcuts = false
    @State private var confirmSkip = false
    @State private var finishing = false

    private var preset: WakePreset? { store.sessionPreset }

    var body: some View {
        ZStack {
            Theme.sky.ignoresSafeArea()
            switch step {
            case .lights: lightsStep
            case .squats:
                if let r = preset?.routine {
                    SquatStepView(target: r.squatCount, method: r.squatMethod, strictness: r.strictness) { method in
                        var s = store.session
                        s?.squatsDone = true
                        store.session = s
                        store.updateCurrentLog {
                            $0.squatsDoneAt = Date()
                            $0.squatMethod = method
                        }
                        advance()
                    }
                }
            case .done: doneStep
            }
        }
        .overlay(alignment: .bottom) {
            if step != .done {
                Button("Skip today") { confirmSkip = true }
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.bottom, 8)
            }
        }
        .confirmationDialog("Skip the routine today?", isPresented: $confirmSkip, titleVisibility: .visible) {
            Button("Skip today (sick or travelling)", role: .destructive) {
                Task {
                    await alarms.skipRoutine()
                    store.showMorningFlow = false
                }
            }
        } message: {
            Text("No more re-alarms or check-ins this morning.")
        }
        .onAppear(perform: begin)
        .onOpenURL { url in
            if url.host == Lights.callbackHost { lightsFinished() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && lightsLaunched { leftForShortcuts = true }
            if phase == .active && step == .lights && leftForShortcuts { lightsFinished() }
        }
        .preferredColorScheme(.dark)
    }

    private func begin() {
        store.updateCurrentLog { if $0.routineStartedAt == nil { $0.routineStartedAt = Date() } }
        if let r = preset?.routine, r.stayUpGuard {
            Task { await alarms.armGuard(minutes: r.routineTimeoutMinutes) }
        }
        alarms.stopAllAlerting()
        step = firstStep()
        if step == .done { finish() }
    }

    private func firstStep() -> Step {
        guard let s = store.session, let r = preset?.routine else { return .done }
        if r.lightsEnabled && !s.lightsDone { return .lights }
        if r.squatsEnabled && !s.squatsDone { return .squats }
        return .done
    }

    private func advance() {
        withAnimation(.spring) { step = firstStep() }
        if step == .done { finish() }
    }

    private func finish() {
        guard !finishing else { return }
        finishing = true
        Task { await alarms.routineCompleted() }
    }

    // MARK: Lights

    private var lightsStep: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "lightbulb.max.fill")
                .font(.system(size: 80))
                .foregroundStyle(Theme.sunrise)
                .symbolEffect(.pulse)
            Text("Lights on").font(.largeTitle.bold())
            Text(lightsLaunched ? "Running “\(preset?.routine.lightsShortcut ?? "")”…" : "Running your lights shortcut")
                .foregroundStyle(.secondary)
            Spacer()
            Button("Lights are on") { lightsFinished() }
                .buttonStyle(PrimaryButtonStyle())
            Button("Run shortcut again") { launchLights() }
                .buttonStyle(SecondaryButtonStyle())
        }
        .padding(24)
        .padding(.bottom, 24)
        .task {
            if !lightsLaunched { launchLights() }
        }
    }

    private func launchLights() {
        lightsLaunched = true
        Task {
            let ok = await Lights.run(shortcut: preset?.routine.lightsShortcut ?? "")
            if !ok { store.lastError = "Couldn't open the Shortcuts app for the lights." }
        }
    }

    private func lightsFinished() {
        guard step == .lights else { return }
        var s = store.session
        s?.lightsDone = true
        store.session = s
        store.updateCurrentLog { $0.lightsAt = Date() }
        advance()
    }

    // MARK: Done

    private var doneStep: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "sun.max.fill")
                .font(.system(size: 90))
                .foregroundStyle(Theme.sunrise)
                .symbolEffect(.bounce, value: step)
            Text("You're up").font(.largeTitle.bold())
            if let times = store.session?.checkInTimes.filter({ $0 > Date() }), !times.isEmpty {
                Text("Check-ins at \(times.map(\.shortTime).joined(separator: " and ")). Tap I'm up when your watch buzzes.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            } else {
                Text("Have a good day.").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Close") { store.showMorningFlow = false }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
    }
}

/// Counts squats with the chosen method until `target` is reached.
struct SquatStepView: View {
    let target: Int
    @State var method: SquatMethod
    let strictness: Strictness
    let onDone: (SquatMethod) -> Void

    @StateObject private var camera = CameraSquatCounter()
    @StateObject private var phone = PhoneMotionSquatCounter()
    @ObservedObject private var watch = PhoneConnectivity.shared
    @State private var completed = false

    init(target: Int, method: SquatMethod, strictness: Strictness, onDone: @escaping (SquatMethod) -> Void) {
        self.target = target
        self._method = State(initialValue: method)
        self.strictness = strictness
        self.onDone = onDone
    }

    private var reps: Int {
        switch method {
        case .camera: return camera.reps
        case .phone: return phone.reps
        case .watch: return watch.watchSquatCount
        }
    }

    var body: some View {
        ZStack {
            if method == .camera {
                CameraPreview(session: camera.session).ignoresSafeArea()
                SkeletonOverlay(joints: camera.joints, bones: camera.bones, highlight: camera.isDown)
                    .ignoresSafeArea()
                LinearGradient(colors: [.black.opacity(0.7), .clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
            VStack(spacing: 16) {
                methodPicker
                Spacer()
                counter
                Text(instruction)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                if method == .camera, camera.cameraDenied {
                    Text("Camera access is off. Allow it in Settings, or switch to another method above.")
                        .font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
                }
                if method == .watch && !watch.isWatchAppInstalled {
                    Text("The Rise watch app isn't installed. Switch to Camera or Phone above.")
                        .font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
                }
                Spacer()
                if method == .camera {
                    Button { camera.switchCamera() } label: {
                        Label("Switch camera", systemImage: "arrow.triangle.2.circlepath.camera")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .frame(width: 220)
                }
            }
            .padding()
            .padding(.bottom, 28)
        }
        .onAppear { start(method) }
        .onDisappear { stopAll() }
        .onChange(of: method) { old, new in
            stop(old)
            start(new)
        }
        .onChange(of: reps) { _, value in checkDone(value) }
        .onChange(of: watch.watchSquatsDone) { _, done in if done && method == .watch { checkDone(target) } }
    }

    private var methodPicker: some View {
        Picker("Method", selection: $method) {
            ForEach(SquatMethod.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private var counter: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 18)
            Circle()
                .trim(from: 0, to: min(1, CGFloat(reps) / CGFloat(max(1, target))))
                .stroke(Theme.sunrise, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring, value: reps)
            VStack(spacing: 0) {
                Text("\(min(reps, target))")
                    .font(.system(size: 88, weight: .heavy, design: .rounded))
                    .contentTransition(.numericText())
                    .animation(.spring, value: reps)
                Text("of \(target) squats").font(.headline).foregroundStyle(.secondary)
            }
        }
        .frame(width: 240, height: 240)
    }

    private var instruction: String {
        switch method {
        case .camera: return camera.hint
        case .phone: return "Hold your phone flat against your chest and squat"
        case .watch: return watch.isReachable ? "Squat with your watch on. It counts each rep." : "Open Rise on your watch to start counting"
        }
    }

    private func start(_ m: SquatMethod) {
        switch m {
        case .camera:
            camera.configure(strictness: strictness, front: true)
            camera.reset()
            camera.start()
        case .phone:
            phone.start(strictness: strictness)
        case .watch:
            watch.watchSquatCount = 0
            watch.watchSquatsDone = false
            PhoneConnectivity.shared.send(WCKey.startSquats, payload: SquatRequest(target: target, strictness: strictness).jsonData())
        }
    }

    private func stop(_ m: SquatMethod) {
        switch m {
        case .camera: camera.stop()
        case .phone: phone.stop()
        case .watch: PhoneConnectivity.shared.send(WCKey.cancelSquats)
        }
    }

    private func stopAll() {
        camera.stop()
        phone.stop()
    }

    private func checkDone(_ value: Int) {
        guard !completed, value >= target else { return }
        completed = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        stopAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { onDone(method) }
    }
}

struct SkeletonOverlay: View {
    let joints: [CGPoint]
    let bones: [(CGPoint, CGPoint)]
    let highlight: Bool
    /// Camera frames are 720x1280 portrait, shown aspect-fill.
    private let imageSize = CGSize(width: 720, height: 1280)

    var body: some View {
        Canvas { context, size in
            let scale = max(size.width / imageSize.width, size.height / imageSize.height)
            let w = imageSize.width * scale, h = imageSize.height * scale
            let dx = (size.width - w) / 2, dy = (size.height - h) / 2
            func map(_ p: CGPoint) -> CGPoint { CGPoint(x: dx + p.x * w, y: dy + p.y * h) }
            let color: Color = highlight ? Theme.sun : .white
            for (a, b) in bones {
                var path = Path()
                path.move(to: map(a))
                path.addLine(to: map(b))
                context.stroke(path, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            }
            for j in joints {
                let p = map(j)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }
}
