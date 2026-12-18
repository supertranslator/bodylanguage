//  Adapted from the Dog Translator app (SuperTranslator6). Changes: original
//  audio is on by default, the time observer runs faster, and a section of
//  the clip can be looped in slow motion for replaying a moment.

import AVFoundation
import Combine

/// Manages video playback and provides current time updates
@MainActor
class VideoPlayerManager: ObservableObject {
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isPlaying: Bool = false
    @Published var videoSize: CGSize = .zero
    /// The section being replayed in slow motion, if any.
    @Published private(set) var loopRange: ClosedRange<Double>?

    var player: AVPlayer = AVPlayer()
    private var loopRate: Float = 0.25
    private var timeObserver: Any?
    private var cancellables = Set<AnyCancellable>()

    deinit {
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
        }
    }

    func setupPlayer(with url: URL) {
        let playerItem = AVPlayerItem(url: url)
        // Keeps voices at their normal pitch during slow motion.
        playerItem.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: playerItem)

        // Get duration
        Task {
            do {
                let asset = AVURLAsset(url: url)
                let durationTime = try await asset.load(.duration)
                await MainActor.run {
                    self.duration = CMTimeGetSeconds(durationTime)
                }
            } catch {
                print("Error loading duration: \(error)")
            }
        }

        // Add time observer
        let interval = CMTime(seconds: 0.03, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                self.currentTime = CMTimeGetSeconds(time)
                if let range = self.loopRange, self.currentTime >= range.upperBound {
                    self.restartLoop()
                }
            }
        }

        // Observe video size
        playerItem.publisher(for: \.presentationSize)
            .filter { $0.width > 0 && $0.height > 0 }
            .sink { [weak self] size in
                self?.videoSize = size
            }
            .store(in: &cancellables)

        // Observe playback status
        player.publisher(for: \.rate)
            .sink { [weak self] rate in
                self?.isPlaying = rate > 0
            }
            .store(in: &cancellables)

        // Loop the video
        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: playerItem)
            .sink { [weak self] _ in
                guard let self = self else { return }
                if self.loopRange != nil {
                    self.restartLoop()
                } else {
                    self.player.seek(to: .zero)
                    self.player.play()
                }
            }
            .store(in: &cancellables)
    }

    func play() {
        if loopRange != nil {
            player.rate = loopRate
        } else {
            player.play()
        }
    }

    func pause() {
        player.pause()
    }

    /// Replay one section over and over at `rate` (0.25 = quarter speed).
    func loop(from start: Double, to end: Double, rate: Float = 0.25) {
        let lower = max(0, start)
        let upper = max(lower + 0.1, duration > 0 ? min(end, duration) : end)
        loopRange = lower...upper
        loopRate = rate
        restartLoop()
    }

    /// Leave slow-motion replay and continue at normal speed.
    func stopLoop() {
        loopRange = nil
        if isPlaying { player.rate = 1 }
    }

    private func restartLoop() {
        guard let range = loopRange else { return }
        let rate = loopRate
        player.seek(to: CMTime(seconds: range.lowerBound, preferredTimescale: CMTimeScale(NSEC_PER_SEC)),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.loopRange != nil else { return }
                self.player.rate = rate
            }
        }
    }

    /// Seek to an absolute time (seconds), clamped to the clip.
    func seek(to seconds: Double) {
        let clamped = min(max(seconds, 0), duration > 0 ? duration : seconds)
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: CMTimeScale(NSEC_PER_SEC)),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }
}
