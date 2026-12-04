import SwiftUI
import AlarmKit

// Test build: proves AlarmKit works in a sideloaded build on Damir's iPhone.

struct RiseMetadata: AlarmMetadata {}

@MainActor
final class AlarmTester: ObservableObject {
    @Published var status = "Not tested yet"
    @Published var seconds = 60

    func authorize() async {
        do {
            let state = try await AlarmManager.shared.requestAuthorization()
            status = "Authorization: \(state)"
        } catch {
            status = "Authorization failed: \(error.localizedDescription)"
        }
    }

    func schedule() async {
        await authorize()
        let fireDate = Date().addingTimeInterval(TimeInterval(seconds))
        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle")
        let alert = AlarmPresentation.Alert(title: "Rise test alarm", stopButton: stop)
        let attributes = AlarmAttributes<RiseMetadata>(
            presentation: AlarmPresentation(alert: alert),
            tintColor: .orange
        )
        let configuration = AlarmManager.AlarmConfiguration<RiseMetadata>(
            schedule: .fixed(fireDate),
            attributes: attributes
        )
        do {
            _ = try await AlarmManager.shared.schedule(id: UUID(), configuration: configuration)
            status = "Scheduled for \(fireDate.formatted(date: .omitted, time: .standard)). Lock the phone, flip silent on, and wait."
        } catch {
            status = "Scheduling failed: \(error.localizedDescription)"
        }
    }
}

@main
struct RiseApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @StateObject private var tester = AlarmTester()

    var body: some View {
        NavigationStack {
            Form {
                Section("AlarmKit test") {
                    Stepper("Ring in \(tester.seconds) s", value: $tester.seconds, in: 15...600, step: 15)
                    Button("Schedule test alarm") { Task { await tester.schedule() } }
                    Text(tester.status).font(.footnote).foregroundStyle(.secondary)
                }
                Section("Watch test") {
                    Text("Open Rise on the watch and use “Schedule smart alarm”. It should ring on the watch about one minute after the session starts.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Rise test build")
        }
    }
}
