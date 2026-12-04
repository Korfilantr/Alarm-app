import SwiftUI
import UIKit
import AVFoundation
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var store: RiseStore
    @EnvironmentObject var alarms: AlarmService
    @EnvironmentObject var watch: PhoneConnectivity
    @Environment(\.dismiss) private var dismiss
    @State private var notificationsAllowed: Bool?
    @State private var testSeconds = 30
    @State private var showSquatTest = false
    @State private var squatTestMethod: SquatMethod = .camera

    var body: some View {
        NavigationStack {
            Form {
                Section("Permissions") {
                    statusRow("Alarms", ok: alarms.authorization == .authorized) {
                        Task { _ = await alarms.requestAuthorization(); await alarms.reschedule() }
                    }
                    statusRow("Notifications (check-ins)", ok: notificationsAllowed ?? false) {
                        Task {
                            _ = await CheckInNotifier.requestAuthorization()
                            await refreshNotifications()
                        }
                    }
                    statusRow("Camera (squats)", ok: AVCaptureDevice.authorizationStatus(for: .video) == .authorized) {
                        AVCaptureDevice.requestAccess(for: .video) { _ in }
                    }
                    Button("Open iOS Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }

                Section {
                    LabeledContent("Paired", value: watch.isPaired ? "Yes" : "No")
                    LabeledContent("Rise watch app", value: watch.isWatchAppInstalled ? "Installed" : "Not installed")
                    LabeledContent("Reachable now", value: watch.isReachable ? "Yes" : "No")
                } header: {
                    Text("Apple Watch")
                } footer: {
                    Text("Without the watch app, alarms and check-ins still appear on your watch as mirrored alerts. The smart window and watch squat counting need the watch app.")
                }

                Section("Try it") {
                    Stepper("Test alarm in \(testSeconds) s", value: $testSeconds, in: 10...300, step: 10)
                    Button("Schedule test alarm") { Task { await alarms.testAlarm(in: testSeconds) } }
                    Picker("Squat counter", selection: $squatTestMethod) {
                        ForEach(SquatMethod.allCases) { Text($0.label).tag($0) }
                    }
                    Button("Try squat counter") { showSquatTest = true }
                    Button("Run whole morning routine now") {
                        let pid = store.nextWake()?.preset.id ?? store.presets.first?.id
                        store.beginMorningIfNeeded(presetID: pid, scheduledWake: Date())
                        dismiss()
                        store.showMorningFlow = true
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))")
                    if let next = store.scheduled {
                        LabeledContent("Next alarm", value: "\(next.wakeDate.dayLabel) \(next.wakeDate.shortTime)")
                    }
                    Button("Re-plan alarms") { Task { await alarms.reschedule() } }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await refreshNotifications() }
            .fullScreenCover(isPresented: $showSquatTest) {
                SquatStepView(target: 5, method: squatTestMethod, strictness: .normal) { _ in showSquatTest = false }
                    .overlay(alignment: .topTrailing) {
                        Button { showSquatTest = false } label: {
                            Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white.opacity(0.8))
                        }
                        .padding()
                    }
            }
        }
    }

    private func refreshNotifications() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsAllowed = settings.authorizationStatus == .authorized
    }

    private func statusRow(_ title: String, ok: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text(title)
            Spacer()
            if !ok { Button("Allow", action: action).buttonStyle(.bordered) }
        }
    }
}
