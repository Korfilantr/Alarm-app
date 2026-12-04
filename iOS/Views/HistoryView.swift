import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: RiseStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if store.logs.isEmpty {
                        Card {
                            Label("No mornings yet", systemImage: "sunrise")
                                .font(.headline)
                            Text("After each alarm, Rise records when you woke, how long it took to get going and whether you kept your check-ins.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    } else {
                        statsCard
                        ForEach(store.logs) { log in MorningCard(log: log) }
                    }
                }
                .padding()
            }
            .background(Theme.sky.ignoresSafeArea())
            .navigationTitle("Mornings")
        }
    }

    private var recent: [MorningLog] { Array(store.logs.prefix(14)) }

    private var statsCard: some View {
        let done = recent.filter { $0.routineDoneAt != nil }.count
        let reAlarms = recent.map(\.reAlarms).reduce(0, +)
        let planned = recent.map(\.checkInsPlanned).reduce(0, +)
        let acked = recent.map(\.checkInsAcked).reduce(0, +)
        let minutes: [Double] = recent.compactMap { log in
            guard let stop = log.stoppedAt, let done = log.routineDoneAt else { return nil }
            return done.timeIntervalSince(stop) / 60
        }
        let avg = minutes.isEmpty ? nil : minutes.reduce(0, +) / Double(minutes.count)
        return Card {
            Text("Last \(recent.count) mornings").font(.headline)
            HStack {
                stat("\(done)/\(recent.count)", "routines done")
                stat(avg.map { String(format: "%.0f min", $0) } ?? "–", "alarm to done")
                stat("\(reAlarms)", "re-alarms")
                stat(planned > 0 ? "\(acked)/\(planned)" : "–", "check-ins")
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(Theme.sun)
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

struct MorningCard: View {
    let log: MorningLog

    var body: some View {
        Card {
            HStack {
                Text(log.scheduledWake.formatted(.dateTime.weekday(.wide).day().month()))
                    .font(.headline)
                Spacer()
                Text(log.presetName).font(.caption).foregroundStyle(.secondary)
            }
            row("alarm", "Alarm set for", log.scheduledWake)
            row("waveform.path.ecg", "Smart wake", log.smartWakeAt)
            row("stop.circle", "Stopped", log.stoppedAt)
            row("lightbulb.max", "Lights", log.lightsAt)
            row(log.squatMethod?.symbol ?? "figure.strengthtraining.functional", "Squats done", log.squatsDoneAt)
            row("checkmark.seal", "Routine done", log.routineDoneAt)
            HStack(spacing: 8) {
                if log.reAlarms > 0 { StepChip(symbol: "arrow.uturn.backward", text: "\(log.reAlarms) re-alarm\(log.reAlarms == 1 ? "" : "s")") }
                if log.checkInsPlanned > 0 {
                    StepChip(symbol: "applewatch", text: "\(log.checkInsAcked)/\(log.checkInsPlanned) check-ins",
                             active: log.checkInsAcked == log.checkInsPlanned)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ symbol: String, _ title: String, _ date: Date?) -> some View {
        if let date {
            HStack {
                Image(systemName: symbol).frame(width: 22).foregroundStyle(Theme.sun)
                Text(title).font(.subheadline)
                Spacer()
                Text(date.shortTime).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}
