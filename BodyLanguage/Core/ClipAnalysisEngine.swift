import Foundation

/// One analysed video frame: when it was, how different the picture is from
/// the previous analysed frame (0...1, for cut detection), and the face
/// measurements if a face was found.
struct FrameSample {
    var time: Double
    var cutScore: Double
    var face: FaceMeasures?
}

struct AnalysisSettings {
    /// Shots shorter than this cannot give a trustworthy baseline and are skipped.
    var minShotSeconds = 4.0
    /// Expression measurements are ignored when the head is turned further than this.
    var maxYawDegrees = 35.0
    /// Faces smaller than this share of the frame height are too coarse to read.
    var minFaceHeightFraction = 0.08
    var maxMoments = 5
    /// A deviation ends once it falls back under this many baseline spreads.
    var exitThreshold = 2.0
    /// Observations closer together than this are treated as one moment.
    var mergeGapSeconds = 0.4
    var maxMomentSpanSeconds = 4.0
    var minMomentSeparationSeconds = 1.0
}

enum Confidence: String {
    case low, medium, high
}

/// A short stretch of the clip where this person's face or head departed
/// from their own baseline, with what was seen and a hedged reading.
struct Moment: Identifiable, Equatable {
    var id: Int
    var start: Double
    var end: Double
    var observations: [Observation]
    var score: Double
    /// How many times the same set of cues appeared anywhere in the clip.
    var occurrences: Int
    var reading: CueReading
    /// Confidence that the MOVEMENT happened. Says nothing about the reading.
    var confidence: Confidence
    /// Where the face was, for zoomed replay.
    var box: NormalizedBox
}

struct ClipReport: Equatable {
    var moments: [Moment]
    var duration: Double
    var analysedSeconds: Double
    var skippedSeconds: Double
    var shotCount: Int
    /// Share of analysed frames in which a face was found.
    var faceFraction: Double
    var notes: [String]
}

enum ClipAnalysisEngine {

    static func analyze(_ samples: [FrameSample], settings: AnalysisSettings = .init()) -> ClipReport {
        guard samples.count >= 2 else {
            return ClipReport(moments: [], duration: 0, analysedSeconds: 0, skippedSeconds: 0,
                              shotCount: 0, faceFraction: 0, notes: ["The clip is too short to analyse."])
        }
        let frameGap = Stats.median(zip(samples.dropFirst(), samples).map { $0.time - $1.time }) ?? (1.0 / 30)
        let duration = samples[samples.count - 1].time - samples[0].time + frameGap
        let starts = shotStarts(samples)

        var candidates: [Moment] = []
        var analysed = 0.0, skipped = 0.0
        for (n, a) in starts.enumerated() {
            let b = n + 1 < starts.count ? starts[n + 1] : samples.count
            let shot = Array(samples[a..<b])
            let shotDuration = Double(shot.count) * frameGap
            let usable = shot.filter { isReadable($0.face, settings) }.count
            guard shotDuration >= settings.minShotSeconds, usable * 2 >= shot.count else {
                skipped += shotDuration
                continue
            }
            analysed += shotDuration
            let observations = observe(shot, frameGap: frameGap, settings: settings)
            candidates += moments(from: observations, shot: shot, settings: settings)
        }

        // Rarity: how often the same combination of cues occurred in the clip.
        for i in candidates.indices {
            let signature = Set(candidates[i].observations.map(\.cue))
            let count = candidates.filter { Set($0.observations.map(\.cue)) == signature }.count
            candidates[i].occurrences = count
            if count == 1 { candidates[i].score *= 1.25 }
            if count >= 4 { candidates[i].score *= 0.6 }   // more likely a habit than a reaction
        }

        var chosen: [Moment] = []
        for m in candidates.sorted(by: { $0.score > $1.score }) where chosen.count < settings.maxMoments {
            let clear = chosen.allSatisfy {
                m.start >= $0.end + settings.minMomentSeparationSeconds
                    || $0.start >= m.end + settings.minMomentSeparationSeconds
            }
            if clear { chosen.append(m) }
        }
        chosen.sort { $0.start < $1.start }
        for i in chosen.indices { chosen[i].id = i }

        let faceFraction = Double(samples.filter { $0.face != nil }.count) / Double(samples.count)
        var notes: [String] = []
        if faceFraction == 0 {
            notes.append("No face was found in this clip.")
        } else if analysed == 0 {
            notes.append("No shot was long and clear enough to learn this person's normal behaviour. Try a clip where one face stays on screen for at least \(Int(settings.minShotSeconds)) seconds.")
        } else if chosen.isEmpty {
            notes.append("Nothing stood out from this person's normal behaviour in this clip.")
        }
        if starts.count > 1 {
            notes.append("\(starts.count - 1) camera cut\(starts.count == 2 ? "" : "s") found. Each shot is compared only with itself.")
        }
        if skipped >= 1, analysed > 0 {
            notes.append(String(format: "%.0f s skipped: shots too short, or the face too small or turned away.", skipped))
        }
        return ClipReport(moments: chosen, duration: duration, analysedSeconds: analysed,
                          skippedSeconds: skipped, shotCount: starts.count,
                          faceFraction: faceFraction, notes: notes)
    }

    // MARK: - Shots

    /// Indices where a new shot begins. A cut is either a large picture
    /// change or the tracked face jumping in place or size.
    static func shotStarts(_ samples: [FrameSample]) -> [Int] {
        let typical = Stats.median(samples.dropFirst().map(\.cutScore)) ?? 0
        let threshold = max(0.10, typical * 5)
        var starts = [0]
        for i in 1..<samples.count {
            var cut = samples[i].cutScore > threshold
            if let p = samples[i - 1].face, let c = samples[i].face {
                let jump = hypot(c.centerX - p.centerX, c.centerY - p.centerY) / p.eyeDistance
                let resize = abs(c.eyeDistance / p.eyeDistance - 1)
                if jump > 1.5 || resize > 0.35 { cut = true }
            }
            if cut { starts.append(i) }
        }
        return starts
    }

    private static func isReadable(_ face: FaceMeasures?, _ s: AnalysisSettings) -> Bool {
        guard let face else { return false }
        return abs(face.yaw) <= s.maxYawDegrees && face.faceHeightFraction >= s.minFaceHeightFraction
    }

    // MARK: - Observations within one shot

    static func observe(_ shot: [FrameSample], frameGap: Double, settings: AnalysisSettings) -> [Observation] {
        let shotDuration = Double(shot.count) * frameGap
        var out: [Observation] = []

        for signal in Signal.allCases {
            let raw: [Double?] = shot.indices.map { i in value(of: signal, at: i, in: shot, frameGap: frameGap, settings: settings) }
            let series = Stats.medianOfThree(raw)
            let present = series.compactMap { $0 }
            guard present.count >= 20, let center = Stats.median(present) else { continue }
            let scale = max(Stats.scaledMAD(present, around: center), signal.scaleFloor)

            var runStart: Int?
            var sign = 0.0, peak = 0.0
            func close(at endIndex: Int) {
                guard let s = runStart else { return }
                runStart = nil
                let start = shot[s].time, end = shot[endIndex].time + frameGap
                guard end - start >= signal.minimumDuration, end - start <= shotDuration * 0.4,
                      let cue = Cue.from(signal, above: sign > 0) else { return }
                out.append(Observation(cue: cue, start: start, end: end, strength: peak))
            }
            for i in series.indices {
                let z = series[i].map { ($0 - center) / scale }
                if runStart != nil {
                    if let z, z * sign >= settings.exitThreshold {
                        peak = max(peak, abs(z))
                    } else {
                        close(at: i - 1)
                    }
                }
                if runStart == nil, let z, abs(z) >= signal.enterThreshold {
                    runStart = i
                    sign = z > 0 ? 1 : -1
                    peak = abs(z)
                }
            }
            close(at: series.count - 1)
        }

        out += blinkBursts(shot, frameGap: frameGap, settings: settings)
        return out.sorted { $0.start < $1.start }
    }

    private static func value(of signal: Signal, at i: Int, in shot: [FrameSample],
                              frameGap: Double, settings: AnalysisSettings) -> Double? {
        guard let f = shot[i].face else { return nil }
        switch signal {
        case .yaw: return f.yaw
        case .pitch: return f.pitch
        case .roll: return f.roll
        case .headSpeed:
            guard i > 0, let p = shot[i - 1].face else { return nil }
            let dt = shot[i].time - shot[i - 1].time
            guard dt > 0 else { return nil }
            return hypot(f.centerX - p.centerX, f.centerY - p.centerY) / p.eyeDistance / dt
        default:
            guard isReadable(f, settings) else { return nil }
            switch signal {
            case .lipThickness: return f.lipThickness
            case .cornerLift: return f.cornerLift
            case .smileAsymmetry: return f.smileAsymmetry
            case .browHeight: return f.browHeight
            case .browAsymmetry: return f.browAsymmetry
            default: return f.eyeOpen
            }
        }
    }

    /// Blink times: brief closures of the eyes (well under the person's
    /// usual eye opening for at most half a second).
    static func blinkTimes(_ shot: [FrameSample], frameGap: Double, settings: AnalysisSettings) -> [Double] {
        let open: [Double?] = shot.map { isReadable($0.face, settings) ? $0.face?.eyeOpen : nil }
        guard let usual = Stats.median(open.compactMap { $0 }), usual > 0 else { return [] }
        var blinks: [Double] = []
        var start: Int?
        for i in open.indices {
            let closed = open[i].map { $0 < usual * 0.6 } ?? false
            if closed {
                if start == nil { start = i }
            } else if let s = start {
                start = nil
                // Must begin and end inside the shot, and be brief.
                if s > 0, Double(i - s) * frameGap <= 0.5 { blinks.append(shot[s].time) }
            }
        }
        return blinks
    }

    private static func blinkBursts(_ shot: [FrameSample], frameGap: Double, settings: AnalysisSettings) -> [Observation] {
        let shotDuration = Double(shot.count) * frameGap
        let blinks = blinkTimes(shot, frameGap: frameGap, settings: settings)
        guard shotDuration >= 15, blinks.count >= 4 else { return [] }
        let window = 4.0
        let expected = Double(blinks.count) / shotDuration * window
        var out: [Observation] = []
        var i = 0
        while i < blinks.count {
            let inWindow = blinks[i...].prefix { $0 <= blinks[i] + window }
            let ratio = Double(inWindow.count) / expected
            if inWindow.count >= 3, ratio >= 2.5 {
                out.append(Observation(cue: .blinkBurst, start: blinks[i],
                                       end: (inWindow.last ?? blinks[i]) + 0.2, strength: ratio))
                i += inWindow.count
            } else {
                i += 1
            }
        }
        return out
    }

    // MARK: - Moments

    static func moments(from observations: [Observation], shot: [FrameSample], settings: AnalysisSettings) -> [Moment] {
        var groups: [[Observation]] = []
        var groupStart = 0.0, groupEnd = 0.0
        for o in observations {
            if !groups.isEmpty, o.start <= groupEnd + settings.mergeGapSeconds,
               max(o.end, groupEnd) - groupStart <= settings.maxMomentSpanSeconds {
                groups[groups.count - 1].append(o)
                groupEnd = max(groupEnd, o.end)
            } else {
                groups.append([o])
                groupStart = o.start
                groupEnd = o.end
            }
        }

        return groups.map { group in
            // Keep the strongest observation of each cue.
            var strongest: [Cue: Observation] = [:]
            for o in group where o.strength > (strongest[o.cue]?.strength ?? 0) { strongest[o.cue] = o }
            let kept = strongest.values.sorted { $0.start == $1.start ? $0.cue < $1.cue : $0.start < $1.start }
            let start = group.map(\.start).min() ?? 0
            let end = group.map(\.end).max() ?? 0

            let faces = shot.filter { $0.time >= start && $0.time <= end }.compactMap(\.face)
            let size = Stats.median(faces.map(\.faceHeightFraction)) ?? 0
            let box = NormalizedBox(
                x: Stats.median(faces.map(\.box.x)) ?? 0, y: Stats.median(faces.map(\.box.y)) ?? 0,
                width: Stats.median(faces.map(\.box.width)) ?? 1, height: Stats.median(faces.map(\.box.height)) ?? 1)

            let peak = kept.filter { $0.cue != .blinkBurst }.map(\.strength).max() ?? 3.5
            let confidence: Confidence =
                (size < 0.12 || peak < 3.5) ? .low : (peak >= 5 && size >= 0.2) ? .high : .medium
            let score = kept.reduce(0) { $0 + min($1.strength, 8) } * (1 + 0.25 * Double(kept.count - 1))

            return Moment(id: 0, start: start, end: end, observations: kept, score: score,
                          occurrences: 1, reading: CueDictionary.reading(for: Set(kept.map(\.cue))),
                          confidence: confidence, box: box)
        }
    }
}
