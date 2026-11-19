import Foundation

/// The accent glow around the pill's rim, by what the pill is doing. Colour
/// is kept for state: at rest there is none.
enum PillGlow: Equatable {
    case none
    /// Hold-to-talk: breathes with the microphone level (0…1).
    case listening(level: Double)
    /// Asked, nothing back yet: a highlight travels round the rim and the
    /// question shimmers.
    case thinking
    /// The answer is streaming in: a steady glow.
    case answering

    struct Look: Equatable {
        /// The halo's strength.
        var opacity: Double
        /// How far the halo spreads (its blur).
        var radius: CGFloat
        /// A highlight goes round the rim.
        var travels: Bool
        /// The question text shimmers.
        var shimmers: Bool

        /// Whether drawing it needs a running timeline. Listening follows the
        /// level with springs instead, so only thinking does.
        var animates: Bool { travels || shimmers }
    }

    /// How it looks. Under Reduce Motion every state is a still glow.
    func look(reduceMotion: Bool) -> Look {
        switch self {
        case .none:
            Look(opacity: 0, radius: 12, travels: false, shimmers: false)
        case .listening(let level):
            reduceMotion
                ? Look(opacity: 0.55, radius: 14, travels: false, shimmers: false)
                : Look(opacity: 0.35 + 0.45 * level, radius: 10 + 10 * level, travels: false, shimmers: false)
        case .thinking:
            reduceMotion
                ? Look(opacity: 0.4, radius: 14, travels: false, shimmers: false)
                : Look(opacity: 0.3, radius: 14, travels: true, shimmers: true)
        case .answering:
            Look(opacity: 0.3, radius: 12, travels: false, shimmers: false)
        }
    }
}

extension PillModel {
    /// The rim glow for what's happening now.
    var glow: PillGlow {
        switch phase {
        case .listening: .listening(level: micLevel)
        case .thinking: .thinking
        case .answering: .answering
        default: .none
        }
    }
}

/// Microphone loudness for the listening glow: the RMS of a buffer of samples,
/// mapped from about −50 dBFS (silence, 0) to −10 dBFS (a close, loud voice, 1).
enum MicLevel {
    static let floor: Float = -50
    static let ceiling: Float = -10

    static func rms(_ samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        return (sum / Float(samples.count)).squareRoot()
    }

    static func level(rms: Float) -> Double {
        guard rms > 0 else { return 0 }
        let decibels = 20 * log10(rms)
        return Double(min(max((decibels - floor) / (ceiling - floor), 0), 1))
    }
}
