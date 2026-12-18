import Foundation

/// A hedged reading of a set of cues. `possible` is a hypothesis, never a
/// fact; `alternatives` are other ordinary explanations for the same thing.
struct CueReading: Equatable {
    var title: String
    var possible: String
    var alternatives: [String]
}

/// The app's vocabulary: which combinations of visible cues map to which
/// possible readings. Rules are tried from most to least specific, so a
/// combination wins over the single cues it is made of.
///
/// Wording rules for every entry: say "possible", never claim to know a
/// feeling or intent, never mention lying, always give alternatives.
enum CueDictionary {
    struct Rule {
        var cues: Set<Cue>
        var reading: CueReading
    }

    static func reading(for cues: Set<Cue>) -> CueReading {
        let best = rules
            .filter { $0.cues.isSubset(of: cues) }
            .max { $0.cues.count < $1.cues.count }
        return best?.reading ?? fallback
    }

    static let fallback = CueReading(
        title: "Unusual movement",
        possible: "Something changed in how this person was holding their face or head.",
        alternatives: ["Ordinary movement while speaking", "A camera or lighting change"])

    static let rules: [Rule] = combinations + singles

    private static func r(_ cues: Set<Cue>, _ title: String, _ possible: String, _ alternatives: [String]) -> Rule {
        Rule(cues: cues, reading: CueReading(title: title, possible: possible, alternatives: alternatives))
    }

    private static let combinations: [Rule] = [
        r([.lipsPressed, .headTurn], "Possible holding back",
          "Pressed lips together with turning away can go with keeping a reaction or disagreement to oneself.",
          ["Thinking before answering", "Looking at something off-camera", "Habit"]),
        r([.lipsPressed, .browsLowered], "Possible tension or disapproval",
          "Pressed lips with lowered brows often appear with frustration, disapproval or strong concentration.",
          ["Concentrating", "Bright light", "Physical discomfort"]),
        r([.lipsPressed, .smile], "Tight-lipped smile",
          "A smile with the lips kept pressed can be polite or restrained rather than relaxed.",
          ["Their usual way of smiling", "Self-consciousness about teeth", "Suppressing a laugh"]),
        r([.smile, .eyesNarrowed], "Smile reaching the eyes",
          "When a smile also narrows the eyes, it is more often felt than purely polite.",
          ["Squinting at light", "A practised on-camera smile"]),
        r([.browsRaised, .eyesWidened], "Possible surprise",
          "Raised brows with widened eyes commonly appear with surprise or sudden interest.",
          ["Emphasising a point while speaking", "Reacting to something off-camera"]),
        r([.browsRaised, .headTilt], "Possible curiosity or doubt",
          "Raised brows with a head tilt often go with a question, curiosity or mild doubt.",
          ["Listening closely", "Adjusting posture"]),
        r([.browsLowered, .eyesNarrowed], "Possible scrutiny or displeasure",
          "Lowered brows with narrowed eyes can go with scrutiny, doubt, concentration or displeasure.",
          ["Bright light", "Trying to see or hear better", "Concentrating"]),
        r([.oneSidedSmile, .oneBrowRaised], "Possible scepticism",
          "A lopsided smile with one raised brow is often read as scepticism or wry amusement.",
          ["Their habitual expression", "Playfulness"]),
        r([.blinkBurst, .lipsPressed], "Possible rise in tension",
          "Faster blinking together with pressed lips can go with stress or mental effort.",
          ["Dry eyes", "Bright lights", "Preparing to speak"]),
        r([.blinkBurst, .headTurn], "Possible discomfort or thinking",
          "Faster blinking while turning away can go with discomfort or working out an answer.",
          ["Dry eyes", "Looking at something off-camera"]),
        r([.suddenHeadMovement, .browsRaised], "Possible startled reaction",
          "A quick head movement with raised brows can be a startled or strongly engaged reaction.",
          ["Emphasising speech", "Camera movement"]),
        r([.eyesNarrowed, .headPitch], "Possible look downward",
          "The head dipped and the eyes appeared to narrow, which usually means looking down.",
          ["Reading notes", "Thinking", "Avoiding eye contact"]),
        r([.mouthCornersDown, .browsLowered], "Possible displeasure or sadness",
          "Down-turned mouth corners with lowered brows often appear with displeasure, worry or sadness.",
          ["Concentrating", "Their resting expression"]),
    ]

    private static let singles: [Rule] = [
        r([.lipsPressed], "Lip press",
          "Pressing the lips can go with holding something back, tension or concentration.",
          ["Dry lips", "Habit", "Swallowing"]),
        r([.smile], "Smile",
          "The mouth corners lifted, which usually signals warmth, amusement or politeness.",
          ["A social or on-camera smile", "Part of forming a word"]),
        r([.mouthCornersDown], "Mouth corners down",
          "Down-turned corners can go with displeasure, doubt or sadness.",
          ["Part of forming a word", "A shrug-like \"not sure\" expression"]),
        r([.oneSidedSmile], "One-sided smile",
          "A lopsided lift of one mouth corner is often read as scepticism, amusement or contempt.",
          ["A naturally uneven smile", "Speaking out of one side of the mouth", "Head angle"]),
        r([.browsRaised], "Brow raise",
          "Raised brows often mark surprise, a question or emphasis.",
          ["Emphasis while speaking", "Trying to see better"]),
        r([.browsLowered], "Brow lowering",
          "Lowered brows can go with concentration, confusion or displeasure.",
          ["Bright light", "Thinking hard"]),
        r([.oneBrowRaised], "Single brow raise",
          "One raised brow is often read as doubt, curiosity or playfulness.",
          ["Habit", "Head angle"]),
        r([.eyesWidened], "Eyes widened",
          "Wider eyes can go with surprise, alarm or strong interest.",
          ["Emphasis while speaking", "Change in lighting"]),
        r([.eyesNarrowed], "Eyes narrowed",
          "Narrowed eyes can go with scrutiny, doubt, or the start of a smile.",
          ["Bright light", "Tiredness", "Trying to focus"]),
        r([.blinkBurst], "Faster blinking",
          "A burst of blinking can go with stress, mental effort or the start of speaking.",
          ["Dry eyes", "Bright lights", "Contact lenses"]),
        r([.headTurn], "Head turn",
          "Turning the head away can mean attention moved elsewhere or a pause to think.",
          ["Looking at another person", "Something happening off-camera"]),
        r([.headTilt], "Head tilt",
          "A head tilt often goes with listening, curiosity or uncertainty.",
          ["Adjusting posture", "Habit"]),
        r([.headPitch], "Head dip or lift",
          "A change in head height can be a nod, looking down to think, or a lifted chin.",
          ["Reading notes", "Adjusting posture"]),
        r([.suddenHeadMovement], "Sudden head movement",
          "A quick head movement can be a strong reaction, emphasis or a turn toward something.",
          ["Camera movement", "Emphasis while speaking"]),
    ]
}
