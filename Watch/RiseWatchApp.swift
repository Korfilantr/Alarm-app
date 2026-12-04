import SwiftUI
import WatchKit

@MainActor
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        WatchConnectivityManager.shared.activate()
    }

    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        // The system relaunches Rise to hand over the scheduled smart-alarm session;
        // the delegate has to be set right here or the session ends.
        SmartWake.shared.adopt(extendedRuntimeSession)
    }
}

@main
struct RiseWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { SmartWake.shared.armIfNeeded() }
                }
        }
    }
}

private let sun = Color(red: 1.0, green: 0.62, blue: 0.20)
private let ember = Color(red: 1.0, green: 0.38, blue: 0.24)

struct WatchRootView: View {
    @ObservedObject private var wake = SmartWake.shared
    @ObservedObject private var squats = WatchSquats.shared

    var body: some View {
        Group {
            if wake.state == .ringing {
                RingingView()
            } else if squats.active {
                WatchSquatView()
            } else {
                HomeView()
            }
        }
        .onAppear { wake.armIfNeeded() }
    }
}

struct HomeView: View {
    @ObservedObject private var wake = SmartWake.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let plan = wake.plan {
                    Text(plan.windowEnd.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(.caption2.weight(.bold)).foregroundStyle(sun)
                    Text(plan.windowEnd.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [ember, sun], startPoint: .leading, endPoint: .trailing))
                    if plan.isSmart {
                        Text("Window from \(plan.windowStart.formatted(date: .omitted, time: .shortened))")
                            .font(.footnote)
                        statusLine
                        if wake.state == .idle || !wake.isArmedForCurrentPlan {
                            Button("Arm smart alarm") { wake.armIfNeeded() }
                                .tint(sun)
                        } else if wake.state == .armed {
                            Button("Disarm", role: .destructive) { wake.disarm() }
                        }
                    } else {
                        Text("Regular alarm. The phone alarm shows up here.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Rise").font(.title2.bold()).foregroundStyle(sun)
                    Text("Open Rise on your iPhone to set an alarm.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let message = wake.lastMessage {
                    Text(message).font(.caption2).foregroundStyle(.orange)
                }
                Divider().padding(.vertical, 4)
                Button {
                    WatchSquats.shared.begin(SquatRequest(target: 15, strictness: .normal))
                } label: {
                    Label("Count squats", systemImage: "figure.strengthtraining.functional")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch wake.state {
        case .armed:
            Label("Armed", systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green)
        case .listening:
            Label("Listening (\(wake.epochs.count / 2) min)", systemImage: "waveform.path.ecg").font(.footnote).foregroundStyle(sun)
        case .done:
            Label("Done for today", systemImage: "sun.max.fill").font(.footnote)
        default:
            Label("Not armed", systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange)
        }
    }
}

struct RingingView: View {
    @ObservedObject private var wake = SmartWake.shared

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 44))
                .foregroundStyle(sun)
                .symbolEffect(.pulse)
            Text("Good morning").font(.headline)
            if let m = wake.lastMessage { Text(m).font(.caption2).foregroundStyle(.secondary) }
            Button("I'm awake") { wake.stopRinging(fromPhone: false) }
                .tint(sun)
        }
    }
}

struct WatchSquatView: View {
    @ObservedObject private var squats = WatchSquats.shared

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: min(1, CGFloat(squats.reps) / CGFloat(max(1, squats.target))))
                    .stroke(sun, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(squats.reps)")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .contentTransition(.numericText())
            }
            .frame(width: 110, height: 110)
            Text("of \(squats.target) squats").font(.footnote).foregroundStyle(.secondary)
            Button("Stop") { squats.cancel() }.font(.footnote)
        }
        .animation(.spring, value: squats.reps)
    }
}
