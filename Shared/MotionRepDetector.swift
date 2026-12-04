import Foundation

/// Counts squats from vertical acceleration of a device held at the chest or worn on the wrist.
///
/// Input is the component of user acceleration along gravity, in g, positive when the
/// device accelerates downward. One squat produces this shape:
///   descent starts (+), descent brakes (-), ascent starts (-), ascent brakes (+)
/// so a rep is: a positive peak, then a sustained negative phase, then a positive peak,
/// all within a plausible duration.
struct MotionRepDetector {
    enum Phase { case idle, descending, bottom }

    private(set) var reps = 0
    private var phase: Phase = .idle
    private var filtered = 0.0
    private var phaseStart: TimeInterval = 0
    private var repStart: TimeInterval = 0
    private var lastRepEnd: TimeInterval = -10

    let threshold: Double
    let minDuration: TimeInterval = 0.7
    let maxDuration: TimeInterval = 5.0

    init(strictness: Strictness) {
        switch strictness {
        case .easy: threshold = 0.08
        case .normal: threshold = 0.12
        case .strict: threshold = 0.17
        }
    }

    /// Feed one sample. Returns true when a new rep was counted.
    mutating func add(verticalAcceleration a: Double, at t: TimeInterval) -> Bool {
        filtered = filtered * 0.75 + a * 0.25
        let v = filtered

        if phase != .idle && t - repStart > maxDuration {
            phase = .idle
        }

        switch phase {
        case .idle:
            if v > threshold && t - lastRepEnd > 0.4 {
                phase = .descending
                repStart = t
                phaseStart = t
            }
        case .descending:
            if v < -threshold {
                phase = .bottom
                phaseStart = t
            }
        case .bottom:
            if v > threshold && t - phaseStart > 0.15 {
                let duration = t - repStart
                phase = .idle
                lastRepEnd = t
                if duration >= minDuration && duration <= maxDuration {
                    reps += 1
                    return true
                }
            }
        }
        return false
    }

    mutating func reset() {
        reps = 0
        phase = .idle
        filtered = 0
    }
}
