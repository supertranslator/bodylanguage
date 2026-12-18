import Foundation

struct Point2: Equatable {
    var x: Double
    var y: Double
}

/// Raw face landmarks for one video frame, in pixel units of the upright
/// image with the y axis pointing UP (Vision's convention). The app fills
/// this from Vision; nothing in here depends on Vision itself.
struct FaceLandmarks {
    var eyeA: [Point2] = []
    var eyeB: [Point2] = []
    var browA: [Point2] = []
    var browB: [Point2] = []
    var outerLips: [Point2] = []
    var innerLips: [Point2] = []
    var yawDegrees: Double = 0
    var pitchDegrees: Double = 0
    /// Face height as a fraction of the frame height (0...1).
    var faceHeightFraction: Double = 0
    /// Face box, normalised 0...1 with a TOP-LEFT origin, for zoomed replay.
    var box: NormalizedBox = .init(x: 0, y: 0, width: 1, height: 1)
}

struct NormalizedBox: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var centerX: Double { x + width / 2 }
    var centerY: Double { y + height / 2 }
}

/// Size- and tilt-independent measurements of one face in one frame. Every
/// length is divided by the distance between the eyes, so the numbers do not
/// change when the person moves nearer to or further from the camera.
struct FaceMeasures: Equatable {
    var centerX: Double
    var centerY: Double
    var eyeDistance: Double
    var faceHeightFraction: Double
    var box: NormalizedBox

    var yaw: Double
    var pitch: Double
    var roll: Double

    /// Visible lip height (outer minus inner opening). Drops when lips press.
    var lipThickness: Double
    /// How far the mouth corners sit above the middle of the lips.
    var cornerLift: Double
    /// Left-corner lift minus right-corner lift.
    var smileAsymmetry: Double
    var browHeight: Double
    var browAsymmetry: Double
    /// Eye opening as height / width, averaged over both eyes.
    var eyeOpen: Double
}

enum FaceGeometry {
    static func measure(_ f: FaceLandmarks) -> FaceMeasures? {
        guard f.eyeA.count >= 3, f.eyeB.count >= 3,
              f.browA.count >= 2, f.browB.count >= 2,
              f.outerLips.count >= 4, f.innerLips.count >= 3 else { return nil }

        // Order the two sides by x so "left" always means image-left.
        var eyeL = f.eyeA, eyeR = f.eyeB, browL = f.browA, browR = f.browB
        if centroid(eyeL).x > centroid(eyeR).x { swap(&eyeL, &eyeR) }
        if centroid(browL).x > centroid(browR).x { swap(&browL, &browR) }

        let cL = centroid(eyeL), cR = centroid(eyeR)
        let eyeDistance = hypot(cR.x - cL.x, cR.y - cL.y)
        guard eyeDistance > 1 else { return nil }
        let mid = Point2(x: (cL.x + cR.x) / 2, y: (cL.y + cR.y) / 2)
        let roll = atan2(cR.y - cL.y, cR.x - cL.x)

        // Undo head tilt so "up" means up relative to the face.
        func level(_ pts: [Point2]) -> [Point2] {
            let c = cos(-roll), s = sin(-roll)
            return pts.map { p in
                let dx = p.x - mid.x, dy = p.y - mid.y
                return Point2(x: dx * c - dy * s, y: dx * s + dy * c)
            }
        }
        let eL = level(eyeL), eR = level(eyeR)
        let bL = level(browL), bR = level(browR)
        let outer = level(f.outerLips), inner = level(f.innerLips)

        func height(_ p: [Point2]) -> Double { (p.map(\.y).max() ?? 0) - (p.map(\.y).min() ?? 0) }
        func width(_ p: [Point2]) -> Double { (p.map(\.x).max() ?? 0) - (p.map(\.x).min() ?? 0) }

        let lipThickness = max(0, height(outer) - height(inner)) / eyeDistance

        guard let cornerLeft = outer.min(by: { $0.x < $1.x }),
              let cornerRight = outer.max(by: { $0.x < $1.x }) else { return nil }
        let lipMidY = ((outer.map(\.y).max() ?? 0) + (outer.map(\.y).min() ?? 0)) / 2
        let liftLeft = (cornerLeft.y - lipMidY) / eyeDistance
        let liftRight = (cornerRight.y - lipMidY) / eyeDistance

        let browLeft = (centroid(bL).y - centroid(eL).y) / eyeDistance
        let browRight = (centroid(bR).y - centroid(eR).y) / eyeDistance

        func openness(_ p: [Point2]) -> Double {
            let w = width(p)
            return w > 0 ? height(p) / w : 0
        }

        return FaceMeasures(
            centerX: mid.x, centerY: mid.y,
            eyeDistance: eyeDistance,
            faceHeightFraction: f.faceHeightFraction,
            box: f.box,
            yaw: f.yawDegrees, pitch: f.pitchDegrees, roll: roll * 180 / .pi,
            lipThickness: lipThickness,
            cornerLift: (liftLeft + liftRight) / 2,
            smileAsymmetry: liftLeft - liftRight,
            browHeight: (browLeft + browRight) / 2,
            browAsymmetry: browLeft - browRight,
            eyeOpen: (openness(eL) + openness(eR)) / 2
        )
    }

    static func centroid(_ pts: [Point2]) -> Point2 {
        guard !pts.isEmpty else { return Point2(x: 0, y: 0) }
        let n = Double(pts.count)
        return Point2(x: pts.reduce(0) { $0 + $1.x } / n, y: pts.reduce(0) { $0 + $1.y } / n)
    }
}
