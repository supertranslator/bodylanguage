import XCTest
@testable import BodyLanguageCore

/// Deterministic noise so the tests give the same result on every run.
struct Noise {
    var state: UInt64 = 42
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 31) - 0.5   // -0.5 ... 0.5
    }
}

func neutralFace(_ noise: inout Noise, x: Double = 500, eyeDistance: Double = 100) -> FaceMeasures {
    FaceMeasures(
        centerX: x + noise.next() * 2, centerY: 400 + noise.next() * 2,
        eyeDistance: eyeDistance, faceHeightFraction: 0.3,
        box: NormalizedBox(x: 0.4, y: 0.2, width: 0.2, height: 0.3),
        yaw: noise.next() * 2, pitch: noise.next() * 2, roll: noise.next() * 2,
        lipThickness: 0.30 + noise.next() * 0.01,
        cornerLift: 0.02 + noise.next() * 0.01,
        smileAsymmetry: noise.next() * 0.008,
        browHeight: 0.35 + noise.next() * 0.01,
        browAsymmetry: noise.next() * 0.008,
        eyeOpen: 0.32 + noise.next() * 0.02)
}

/// A talking-head clip at 30 fps. `edit` can change the face for any frame.
func clip(seconds: Double, edit: (Double, inout FaceMeasures) -> Void = { _, _ in }) -> [FrameSample] {
    var noise = Noise()
    return (0..<Int(seconds * 30)).map { i in
        let t = Double(i) / 30
        var face = neutralFace(&noise)
        edit(t, &face)
        return FrameSample(time: t, cutScore: 0.01, face: face)
    }
}

final class EngineTests: XCTestCase {

    func testQuietClipHasNoMoments() {
        let report = ClipAnalysisEngine.analyze(clip(seconds: 20))
        XCTAssertEqual(report.moments, [])
        XCTAssertEqual(report.shotCount, 1)
        XCTAssertEqual(report.analysedSeconds, 20, accuracy: 0.1)
    }

    func testLipPressWithLoweredBrowsIsFoundAndRead() {
        let samples = clip(seconds: 20) { t, f in
            if t >= 8, t < 8.5 {
                f.lipThickness -= 0.12
                f.browHeight -= 0.08
            }
        }
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.moments.count, 1)
        let m = report.moments[0]
        XCTAssertEqual(m.start, 8, accuracy: 0.1)
        XCTAssertEqual(m.end, 8.5, accuracy: 0.1)
        XCTAssertEqual(Set(m.observations.map(\.cue)), [.lipsPressed, .browsLowered])
        XCTAssertEqual(m.reading.title, "Possible tension or disapproval")
        XCTAssertEqual(m.occurrences, 1)
        XCTAssertEqual(m.confidence, .high)
    }

    func testThreeFrameSmirkIsCaught() {
        // 100 ms: the short one-sided smile the product is meant to catch.
        let samples = clip(seconds: 12) { t, f in
            if t >= 5, t < 5.1 { f.smileAsymmetry += 0.09 }
        }
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.moments.map { $0.observations.map(\.cue) }, [[.oneSidedSmile]])
    }

    func testSingleFrameGlitchIsIgnored() {
        let samples = clip(seconds: 12) { t, f in
            if abs(t - 5) < 0.001 { f.browHeight += 0.3 }
        }
        XCTAssertEqual(ClipAnalysisEngine.analyze(samples).moments, [])
    }

    func testBlinksAreNotReportedAsNarrowedEyes() {
        // A normal blink every 3 s, 100 ms each.
        let samples = clip(seconds: 20) { t, f in
            if t.truncatingRemainder(dividingBy: 3) < 0.1, t > 1 { f.eyeOpen = 0.05 }
        }
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.moments, [])
        let blinks = ClipAnalysisEngine.blinkTimes(samples, frameGap: 1.0 / 30, settings: .init())
        XCTAssertEqual(blinks.count, 6)
    }

    func testBlinkBurstIsReported() {
        let burst: [Double] = [10.0, 10.5, 11.0, 11.5, 12.0]
        let samples = clip(seconds: 30) { t, f in
            let regular = t.truncatingRemainder(dividingBy: 5) < 0.1 && t > 1
            let inBurst = burst.contains { t >= $0 + 0.2 && t < $0 + 0.3 }
            if regular || inBurst { f.eyeOpen = 0.05 }
        }
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.moments.count, 1)
        XCTAssertEqual(report.moments.first?.observations.map(\.cue), [.blinkBurst])
    }

    func testCameraCutSplitsShotsAndIsNotAReaction() {
        // Second shot: a different, larger face with different resting features.
        var samples = clip(seconds: 16) { t, f in
            if t >= 8 {
                f.eyeDistance = 160
                f.centerX += 300
                f.lipThickness += 0.15
                f.browHeight += 0.1
            }
        }
        let cutIndex = samples.firstIndex { $0.time >= 8 }!
        samples[cutIndex].cutScore = 0.4
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.shotCount, 2)
        XCTAssertEqual(report.moments, [])
        XCTAssertTrue(report.notes.contains { $0.contains("1 camera cut found") })
    }

    func testFaceJumpAloneCountsAsCut() {
        let samples = clip(seconds: 16) { t, f in
            if t >= 8 { f.centerX += 400; f.browHeight += 0.1 }
        }
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.shotCount, 2)
        XCTAssertEqual(report.moments, [])
    }

    func testShortShotIsSkipped() {
        var samples = clip(seconds: 12) { t, f in
            if t >= 10 { f.centerX += 400 }
            if t >= 11, t < 11.3 { f.lipThickness -= 0.12 }
        }
        samples[samples.firstIndex { $0.time >= 10 }!].cutScore = 0.5
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.moments, [])
        XCTAssertEqual(report.skippedSeconds, 2, accuracy: 0.1)
    }

    func testRepeatedHabitRanksBelowOneOffReaction() {
        let habit: [Double] = [3, 9, 15, 21, 27]
        let samples = clip(seconds: 32) { t, f in
            if habit.contains(where: { t >= $0 && t < $0 + 0.3 }) { f.browHeight += 0.08 }
            if t >= 18, t < 18.3 { f.lipThickness -= 0.08 }
        }
        let report = ClipAnalysisEngine.analyze(samples, settings: AnalysisSettings(maxMoments: 1))
        XCTAssertEqual(report.moments.first?.observations.map(\.cue), [.lipsPressed])
    }

    func testExpressionsIgnoredWhenHeadTurnedFarAway() {
        let samples = clip(seconds: 20) { t, f in
            if t >= 8, t < 9 { f.yaw = 50; f.lipThickness -= 0.15 }
        }
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.moments.map { $0.observations.map(\.cue) }, [[.headTurn]])
    }

    func testNoFace() {
        let samples = (0..<300).map { FrameSample(time: Double($0) / 30, cutScore: 0.01, face: nil) }
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.moments, [])
        XCTAssertEqual(report.notes.first, "No face was found in this clip.")
    }

    func testAtMostFiveMomentsInTimeOrder() {
        let samples = clip(seconds: 60) { t, f in
            let slot = Int(t / 5)
            let into = t - Double(slot) * 5
            guard into >= 2, into < 2.3 else { return }
            switch slot % 4 {
            case 0: f.lipThickness -= 0.1
            case 1: f.browHeight += 0.1
            case 2: f.smileAsymmetry += 0.08
            default: f.cornerLift += 0.1
            }
        }
        let report = ClipAnalysisEngine.analyze(samples)
        XCTAssertEqual(report.moments.count, 5)
        XCTAssertEqual(report.moments.map(\.start), report.moments.map(\.start).sorted())
        XCTAssertEqual(report.moments.map(\.id), [0, 1, 2, 3, 4])
    }
}

final class DictionaryTests: XCTestCase {
    func testEveryCueHasItsOwnReading() {
        for cue in Cue.allCases {
            XCTAssertNotEqual(CueDictionary.reading(for: [cue]), CueDictionary.fallback, "\(cue)")
        }
    }

    func testCombinationBeatsSingles() {
        XCTAssertEqual(CueDictionary.reading(for: [.browsRaised, .eyesWidened, .headTilt]).title.hasPrefix("Possible"), true)
        XCTAssertEqual(CueDictionary.reading(for: [.browsRaised, .eyesWidened]).title, "Possible surprise")
    }

    func testNoReadingClaimsCertaintyOrDeception() {
        for rule in CueDictionary.rules {
            let text = (rule.reading.title + " " + rule.reading.possible).lowercased()
            for banned in ["lying", "lie ", "liar", "decept", "definitely", "proves", "is hiding"] {
                XCTAssertFalse(text.contains(banned), "\(rule.reading.title) contains \(banned)")
            }
            XCTAssertFalse(rule.reading.alternatives.isEmpty, rule.reading.title)
        }
    }
}

final class GeometryTests: XCTestCase {
    /// A simple front-facing face, eyes 100 px apart, y pointing up.
    func face(scale s: Double = 1, rotate degrees: Double = 0, cornerLiftLeft: Double = 0,
              browLift: Double = 0, lipGap: Double = 0) -> FaceLandmarks {
        func eye(_ cx: Double) -> [Point2] {
            [Point2(x: cx - 15, y: 0), Point2(x: cx, y: 5), Point2(x: cx + 15, y: 0), Point2(x: cx, y: -5)]
        }
        func brow(_ cx: Double) -> [Point2] {
            [Point2(x: cx - 20, y: 30 + browLift), Point2(x: cx, y: 35 + browLift), Point2(x: cx + 20, y: 30 + browLift)]
        }
        let outer = [Point2(x: -30, y: -100 + cornerLiftLeft), Point2(x: 0, y: -88), Point2(x: 30, y: -100), Point2(x: 0, y: -112)]
        let inner = [Point2(x: -20, y: -100), Point2(x: 0, y: -100 + lipGap / 2), Point2(x: 20, y: -100), Point2(x: 0, y: -100 - lipGap / 2)]
        let a = degrees * .pi / 180
        func place(_ pts: [Point2]) -> [Point2] {
            pts.map { Point2(x: ($0.x * cos(a) - $0.y * sin(a)) * s + 640, y: ($0.x * sin(a) + $0.y * cos(a)) * s + 360) }
        }
        return FaceLandmarks(eyeA: place(eye(-50)), eyeB: place(eye(50)), browA: place(brow(-50)), browB: place(brow(50)),
                             outerLips: place(outer), innerLips: place(inner), faceHeightFraction: 0.3)
    }

    func testNeutralFace() throws {
        let m = try XCTUnwrap(FaceGeometry.measure(face()))
        XCTAssertEqual(m.eyeDistance, 100, accuracy: 0.001)
        XCTAssertEqual(m.roll, 0, accuracy: 0.001)
        XCTAssertEqual(m.lipThickness, 0.24, accuracy: 0.001)
        XCTAssertEqual(m.cornerLift, 0, accuracy: 0.001)
        XCTAssertEqual(m.smileAsymmetry, 0, accuracy: 0.001)
        XCTAssertEqual(m.eyeOpen, 1.0 / 3, accuracy: 0.001)
    }

    func testMeasuresIgnoreDistanceAndTilt() throws {
        let base = try XCTUnwrap(FaceGeometry.measure(face(cornerLiftLeft: 6, browLift: 4)))
        let moved = try XCTUnwrap(FaceGeometry.measure(face(scale: 2.5, rotate: 20, cornerLiftLeft: 6, browLift: 4)))
        XCTAssertEqual(moved.roll, 20, accuracy: 0.001)
        XCTAssertEqual(moved.lipThickness, base.lipThickness, accuracy: 0.001)
        XCTAssertEqual(moved.cornerLift, base.cornerLift, accuracy: 0.001)
        XCTAssertEqual(moved.smileAsymmetry, base.smileAsymmetry, accuracy: 0.001)
        XCTAssertEqual(moved.browHeight, base.browHeight, accuracy: 0.001)
        XCTAssertEqual(moved.eyeOpen, base.eyeOpen, accuracy: 0.001)
    }

    func testOneSidedLiftAndOpenMouth() throws {
        let m = try XCTUnwrap(FaceGeometry.measure(face(cornerLiftLeft: 8, lipGap: 10)))
        XCTAssertEqual(m.smileAsymmetry, 0.08, accuracy: 0.001)
        XCTAssertEqual(m.lipThickness, 0.14, accuracy: 0.001)   // 24 px lips minus 10 px opening
    }

    func testIncompleteLandmarksGiveNothing() {
        XCTAssertNil(FaceGeometry.measure(FaceLandmarks()))
    }
}
