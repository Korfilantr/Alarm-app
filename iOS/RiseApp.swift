import SwiftUI

@main
struct RiseApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store = RiseStore.shared
    @StateObject private var alarms = AlarmService.shared
    @StateObject private var watch = PhoneConnectivity.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(alarms)
                .environmentObject(watch)
                .preferredColorScheme(.dark)
                .tint(Theme.sun)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { appBecameActive() }
                }
                .task {
                    alarms.startObserving()
                    appBecameActive()
                }
        }
    }

    private func appBecameActive() {
        store.reload()
        Task { await alarms.reschedule() }
        if store.routinePending { store.showMorningFlow = true }
    }
}

struct RootView: View {
    @EnvironmentObject var store: RiseStore
    @EnvironmentObject var alarms: AlarmService

    var body: some View {
        TabView {
            Tab("Tonight", systemImage: "alarm.fill") { TonightView() }
            Tab("Routines", systemImage: "list.bullet.rectangle.portrait") { RoutinesView() }
            Tab("Mornings", systemImage: "sunrise.fill") { HistoryView() }
        }
        .fullScreenCover(isPresented: $store.showMorningFlow) {
            MorningFlowView()
                .environmentObject(store)
                .environmentObject(alarms)
        }
        .fullScreenCover(isPresented: Binding(get: { !store.hasOnboarded }, set: { _ in })) {
            OnboardingView()
                .environmentObject(store)
                .environmentObject(alarms)
        }
        .onChange(of: alarms.alertingAlarmIDs) { _, ids in
            // An alarm is ringing while Rise is open: offer the routine right away.
            if !ids.isEmpty, store.hasOnboarded {
                let s = store.scheduled
                store.beginMorningIfNeeded(presetID: s?.presetID, scheduledWake: s?.wakeDate)
                if store.routinePending { store.showMorningFlow = true }
            }
        }
    }
}

struct OnboardingView: View {
    @EnvironmentObject var store: RiseStore
    @EnvironmentObject var alarms: AlarmService
    @State private var page = 0

    var body: some View {
        ZStack {
            Theme.sky.ignoresSafeArea()
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: icons[page])
                    .font(.system(size: 84))
                    .foregroundStyle(Theme.sunrise)
                    .contentTransition(.symbolEffect(.replace))
                Text(titles[page]).font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text(bodies[page]).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer()
                Button(page == titles.count - 1 ? "Allow and start" : "Next") {
                    if page < titles.count - 1 {
                        withAnimation { page += 1 }
                    } else {
                        Task {
                            _ = await alarms.requestAuthorization()
                            _ = await CheckInNotifier.requestAuthorization()
                            store.hasOnboarded = true
                            await alarms.reschedule()
                        }
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding(28)
        }
        .preferredColorScheme(.dark)
    }

    private let icons = ["sunrise.fill", "applewatch.radiowaves.left.and.right", "figure.strengthtraining.functional", "checkmark.shield.fill"]
    private let titles = ["Wake up at the right moment", "Rings everywhere", "Then actually get up", "Two permissions"]
    private let bodies = [
        "Set a wake time and a smart window. Your watch listens for a restless moment in the window and wakes you then, never later than your wake time.",
        "Alarms ring on your iPhone and Apple Watch, even in silent mode and Focus.",
        "Lights on, squats counted by the camera, your phone or your watch, then quick check-ins. Go back to bed and the alarm comes back.",
        "Rise needs permission for alarms and for check-in notifications. You can change everything later in Routines.",
    ]
}
