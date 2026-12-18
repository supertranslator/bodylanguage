import Foundation

/// One measured quantity tracked over time.
enum Signal: String, CaseIterable {
    case lipThickness, cornerLift, smileAsymmetry, browHeight, browAsymmetry, eyeOpen
    case yaw, pitch, roll, headSpeed

    /// Smallest spread treated as real. Stops a nearly motionless stretch
    /// from turning landmark noise into a "large" deviation.
    var scaleFloor: Double {
        switch self {
        case .lipThickness: return 0.012
        case .cornerLift: return 0.012
        case .smileAsymmetry: return 0.010
        case .browHeight: return 0.014
        case .browAsymmetry: return 0.010
        case .eyeOpen: return 0.03
        case .yaw, .pitch, .roll: return 2.5
        case .headSpeed: return 0.2
        }
    }

    /// Shortest run that counts as an observation, in seconds.
    var minimumDuration: Double {
        switch self {
        case .yaw, .pitch, .roll: return 0.3
        case .eyeOpen: return 0.5          // shorter dips are blinks
        case .headSpeed: return 0.0
        default: return 0.06
        }
    }

    /// Deviation (in baseline spreads) needed to start an observation.
    var enterThreshold: Double { self == .headSpeed ? 4.5 : 3.0 }
}

/// A visible behaviour the app can name.
enum Cue: String, CaseIterable, Comparable {
    case lipsPressed, smile, mouthCornersDown, oneSidedSmile
    case browsRaised, browsLowered, oneBrowRaised
    case eyesWidened, eyesNarrowed, blinkBurst
    case headTurn, headTilt, headPitch, suddenHeadMovement

    static func < (a: Cue, b: Cue) -> Bool { a.rawValue < b.rawValue }

    /// Which cue a deviation of `signal` maps to. `above` is true when the
    /// value went above this person's baseline. Returns nil for directions
    /// that carry no reading (for example lips looking fuller than usual).
    static func from(_ signal: Signal, above: Bool) -> Cue? {
        switch signal {
        case .lipThickness: return above ? nil : .lipsPressed
        case .cornerLift: return above ? .smile : .mouthCornersDown
        case .smileAsymmetry: return .oneSidedSmile
        case .browHeight: return above ? .browsRaised : .browsLowered
        case .browAsymmetry: return .oneBrowRaised
        case .eyeOpen: return above ? .eyesWidened : .eyesNarrowed
        case .yaw: return .headTurn
        case .roll: return .headTilt
        case .pitch: return .headPitch
        case .headSpeed: return above ? .suddenHeadMovement : nil
        }
    }

    /// Plain description of what was seen. No interpretation.
    var seen: String {
        switch self {
        case .lipsPressed: return "Lips pressed together"
        case .smile: return "Mouth corners lifted"
        case .mouthCornersDown: return "Mouth corners pulled down"
        case .oneSidedSmile: return "One mouth corner lifted more than the other"
        case .browsRaised: return "Eyebrows raised"
        case .browsLowered: return "Eyebrows lowered"
        case .oneBrowRaised: return "One eyebrow raised"
        case .eyesWidened: return "Eyes opened wider"
        case .eyesNarrowed: return "Eyes narrowed"
        case .blinkBurst: return "Blinking sped up"
        case .headTurn: return "Head turned to the side"
        case .headTilt: return "Head tilted"
        case .headPitch: return "Head dipped or lifted"
        case .suddenHeadMovement: return "Sudden head movement"
        }
    }
}

/// One detected deviation from the person's own baseline.
struct Observation: Equatable {
    var cue: Cue
    var start: Double
    var end: Double
    /// Peak size of the deviation, in multiples of the person's normal spread.
    var strength: Double

    var duration: Double { end - start }

    var summary: String {
        let d = duration < 0.1 ? "under 0.1 s" : String(format: "%.1f s", duration)
        if cue == .blinkBurst {
            return "\(cue.seen): about \(String(format: "%.1f", strength))× this person's usual rate"
        }
        return "\(cue.seen) for \(d), about \(String(format: "%.0f", strength))× their usual variation"
    }
}
