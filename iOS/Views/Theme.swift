import SwiftUI

enum Theme {
    static let sun = Color(red: 1.0, green: 0.62, blue: 0.20)
    static let ember = Color(red: 1.0, green: 0.38, blue: 0.24)
    static let dusk = Color(red: 0.42, green: 0.30, blue: 0.85)
    static let night = Color(red: 0.05, green: 0.05, blue: 0.10)
    static let card = Color.white.opacity(0.07)
    static let stroke = Color.white.opacity(0.10)

    static let sunrise = LinearGradient(colors: [ember, sun], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let sky = LinearGradient(colors: [Color(red: 0.10, green: 0.08, blue: 0.22), night],
                                    startPoint: .top, endPoint: .bottom)
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.sunrise, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color.white.opacity(configuration.isPressed ? 0.16 : 0.10), in: Capsule())
    }
}

struct StepChip: View {
    let symbol: String
    let text: String
    var active = true

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(active ? Theme.sun.opacity(0.18) : Color.white.opacity(0.06), in: Capsule())
        .foregroundStyle(active ? Theme.sun : .secondary)
    }
}

extension Date {
    var shortTime: String { formatted(date: .omitted, time: .shortened) }
    var dayLabel: String {
        let cal = Calendar.current
        if cal.isDateInToday(self) { return "Today" }
        if cal.isDateInTomorrow(self) { return "Tomorrow" }
        return formatted(.dateTime.weekday(.wide).day().month())
    }
}

extension TimeInterval {
    var hoursMinutes: String {
        let total = Int(self / 60)
        let h = total / 60, m = total % 60
        return h > 0 ? "\(h) h \(m) min" : "\(m) min"
    }
}
