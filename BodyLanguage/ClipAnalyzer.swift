//  Reads a video file frame by frame, finds the main face with Apple Vision,
//  and hands the measurements to the analysis core. Everything runs on the
//  phone; no frame or measurement leaves the device.

import AVFoundation
import Combine
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Vision

enum ClipAnalysisError: LocalizedError {
    case noVideoTrack
    case tooLong(limitMinutes: Int)
    case cannotRead(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            return "This file has no video in it."
        case .tooLong(let limit):
            return "This clip is longer than \(limit) minutes. Trim it and try again."
        case .cannotRead(let reason):
            return "The video could not be read. \(reason)"
        }
    }
}

/// Longest clip the app will analyse.
private let maximumMinutes = 10

@MainActor
final class ClipAnalyzer: ObservableObject {
    /// 0...1 while a clip is being analysed.
    @Published private(set) var progress: Double = 0

    func analyze(_ url: URL) async throws -> ClipReport {
        progress = 0
        let work = Task.detached(priority: .userInitiated) {
            try await Self.run(url) { [weak self] fraction in
                Task { @MainActor in self?.progress = fraction }
            }
        }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
    }

    // MARK: - Frame reading (off the main thread)

    nonisolated private static func run(_ url: URL, report: @escaping @Sendable (Double) -> Void) async throws -> ClipReport {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ClipAnalysisError.noVideoTrack
        }
        guard duration <= Double(maximumMinutes * 60) else {
            throw ClipAnalysisError.tooLong(limitMinutes: maximumMinutes)
        }
        let transform = try await track.load(.preferredTransform)
        let orientation = imageOrientation(for: transform)

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ClipAnalysisError.cannotRead("Unsupported format.") }
        reader.add(output)
        guard reader.startReading() else {
            throw ClipAnalysisError.cannotRead(reader.error?.localizedDescription ?? "")
        }

        // Short clips are read at up to 30 frames a second so brief
        // movements are not missed; long clips at 15 to keep the wait short.
        let minimumGap = 1.0 / (duration <= 120 ? 31.0 : 15.5)
        var samples: [FrameSample] = []
        var previousGrid: [UInt8]?
        var lastTime = -Double.infinity

        while let buffer = output.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                throw CancellationError()
            }
            let time = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            guard time.isFinite, time - lastTime >= minimumGap,
                  let pixels = CMSampleBufferGetImageBuffer(buffer) else { continue }
            lastTime = time

            autoreleasepool {
                let grid = brightnessGrid(pixels)
                let cutScore = previousGrid.map { difference($0, grid) } ?? 0
                previousGrid = grid
                samples.append(FrameSample(time: time, cutScore: cutScore,
                                           face: measureFace(in: pixels, orientation: orientation)))
            }
            if duration > 0, samples.count % 10 == 0 { report(min(1, time / duration)) }
        }
        if reader.status == .failed {
            throw ClipAnalysisError.cannotRead(reader.error?.localizedDescription ?? "")
        }
        report(1)
        return ClipAnalysisEngine.analyze(samples)
    }

    // MARK: - Face

    nonisolated private static func measureFace(in pixels: CVPixelBuffer,
                                                orientation: CGImagePropertyOrientation) -> FaceMeasures? {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation, options: [:])
        guard (try? handler.perform([request])) != nil,
              let face = (request.results ?? []).max(by: {
                  $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
              }),
              let marks = face.landmarks else { return nil }

        // Upright picture size in pixels.
        var width = Double(CVPixelBufferGetWidth(pixels))
        var height = Double(CVPixelBufferGetHeight(pixels))
        if orientation == .left || orientation == .right { swap(&width, &height) }

        // Vision gives each landmark relative to the face box, with the
        // origin at the bottom-left. Convert to upright-picture pixels.
        let box = face.boundingBox
        func points(_ region: VNFaceLandmarkRegion2D?) -> [Point2] {
            guard let region else { return [] }
            return region.normalizedPoints.map {
                Point2(x: (Double(box.minX) + Double($0.x) * Double(box.width)) * width,
                       y: (Double(box.minY) + Double($0.y) * Double(box.height)) * height)
            }
        }
        let degrees = 180 / Double.pi
        return FaceGeometry.measure(FaceLandmarks(
            eyeA: points(marks.leftEye), eyeB: points(marks.rightEye),
            browA: points(marks.leftEyebrow), browB: points(marks.rightEyebrow),
            outerLips: points(marks.outerLips), innerLips: points(marks.innerLips),
            yawDegrees: (face.yaw?.doubleValue ?? 0) * degrees,
            pitchDegrees: (face.pitch?.doubleValue ?? 0) * degrees,
            faceHeightFraction: Double(box.height),
            box: NormalizedBox(x: Double(box.minX), y: 1 - Double(box.maxY),
                               width: Double(box.width), height: Double(box.height))))
    }

    // MARK: - Camera-cut detection

    /// A coarse 24×24 brightness thumbnail of the frame.
    nonisolated private static func brightnessGrid(_ pixels: CVPixelBuffer) -> [UInt8] {
        let side = 24
        var grid = [UInt8](repeating: 0, count: side * side)
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) else { return grid }
        let width = CVPixelBufferGetWidthOfPlane(pixels, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixels, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
        guard width >= side, height >= side else { return grid }
        let luma = base.assumingMemoryBound(to: UInt8.self)
        for row in 0..<side {
            let y = (row * 2 + 1) * height / (side * 2)
            for column in 0..<side {
                let x = (column * 2 + 1) * width / (side * 2)
                grid[row * side + column] = luma[y * rowBytes + x]
            }
        }
        return grid
    }

    /// Average brightness change between two thumbnails, 0...1.
    nonisolated private static func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var total = 0
        for i in a.indices { total += abs(Int(a[i]) - Int(b[i])) }
        return Double(total) / Double(a.count) / 255
    }

    /// How the stored frames must be turned to appear upright.
    nonisolated private static func imageOrientation(for transform: CGAffineTransform) -> CGImagePropertyOrientation {
        let degrees = Int((atan2(transform.b, transform.a) * 180 / .pi).rounded())
        switch degrees {
        case 90: return .right
        case -90, 270: return .left
        case 180, -180: return .down
        default: return .up
        }
    }
}
