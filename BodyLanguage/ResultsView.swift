import AVFoundation
import SwiftUI
import UIKit

/// The clip on top, the moments underneath. Tapping a moment replays it in
/// slow motion, zoomed in on the face.
struct ResultsView: View {
    let videoURL: URL
    let report: ClipReport
    var done: () -> Void

    @StateObject private var playerManager = VideoPlayerManager()
    @State private var selected: Moment.ID?

    private var selectedMoment: Moment? { report.moments.first { $0.id == selected } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Done", action: done)
                Spacer()
                if selected != nil {
                    Button("Whole Clip") { select(nil) }
                }
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.vertical, DS.Space.s)

            video
            timeline

            ScrollView {
                LazyVStack(alignment: .leading, spacing: DS.Space.m) {
                    ForEach(report.notes, id: \.self) { note in
                        Label(note, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(report.moments) { moment in
                        MomentCard(moment: moment, isSelected: moment.id == selected)
                            .onTapGesture { select(moment.id == selected ? nil : moment) }
                    }
                    if !report.moments.isEmpty {
                        Text("What was seen is measured against this person's own behaviour in this clip. What it might mean is a possibility only. This app cannot tell whether someone is lying.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(DS.Space.l)
            }
        }
        .onAppear {
            playerManager.setupPlayer(with: videoURL)
            playerManager.play()
        }
        .onDisappear { playerManager.pause() }
    }

    // MARK: - Video

    private var video: some View {
        let size = playerManager.videoSize
        let aspect = size.height > 0 ? size.width / size.height : 16.0 / 9.0
        let box = selectedMoment?.box
        return PlayerLayerView(player: playerManager.player)
            .aspectRatio(aspect, contentMode: .fit)
            // Zoom toward the face while a moment is replaying.
            .scaleEffect(box == nil ? 1 : zoom(for: box!),
                         anchor: UnitPoint(x: box?.centerX ?? 0.5, y: box?.centerY ?? 0.5))
            .frame(maxWidth: .infinity, maxHeight: 320)
            .clipped()
            .background(Color.black)
            .overlay(alignment: .topLeading) {
                if selected != nil {
                    Text("¼ speed")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, DS.Space.s)
                        .padding(.vertical, DS.Space.xs)
                        .background(.black.opacity(0.6), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(DS.Space.s)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { playerManager.isPlaying ? playerManager.pause() : playerManager.play() }
            .animation(.easeInOut(duration: 0.3), value: selected)
    }

    /// Enough zoom for the face to fill about half the picture height, capped
    /// so a small, soft face is not blown up into a blur.
    private func zoom(for box: NormalizedBox) -> CGFloat {
        CGFloat(min(2.5, max(1, 0.5 / max(box.height, 0.05))))
    }

    /// A thin bar showing where in the clip each moment is.
    private var timeline: some View {
        GeometryReader { geo in
            let duration = max(playerManager.duration, report.duration, 0.1)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.secondary.opacity(0.2))
                ForEach(report.moments) { moment in
                    Rectangle()
                        .fill(moment.id == selected ? Brand.amber : Brand.navy)
                        .frame(width: max(4, geo.size.width * (moment.end - moment.start) / duration))
                        .offset(x: geo.size.width * moment.start / duration)
                }
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 2)
                    .offset(x: geo.size.width * min(1, playerManager.currentTime / duration))
            }
        }
        .frame(height: 10)
    }

    private func select(_ moment: Moment?) {
        selected = moment?.id
        if let moment {
            // A little lead-in and lead-out so the movement has context.
            playerManager.loop(from: moment.start - 0.4, to: moment.end + 0.4)
        } else {
            playerManager.stopLoop()
        }
    }
}

// MARK: - Moment card

private struct MomentCard: View {
    let moment: Moment
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(moment.reading.title)
                    .font(.headline)
                    .foregroundStyle(Brand.navy)
                Spacer()
                Text(timestamp(moment.start))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Text("What was seen")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(moment.observations, id: \.cue) { observation in
                Label(observation.summary, systemImage: "eye")
                    .font(.subheadline)
            }
            Text(rarity + " Detection confidence: \(moment.confidence.rawValue).")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if isSelected {
                Divider()
                Text("What it might mean")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(moment.reading.possible)
                    .font(.subheadline)
                Text("Or simply: " + moment.reading.alternatives.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Tap to replay in slow motion")
                    .font(.footnote)
                    .foregroundStyle(Brand.amber)
            }
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isSelected ? Brand.amber : .clear, lineWidth: 2)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    private var rarity: String {
        moment.occurrences == 1
            ? "Happened only once in this clip."
            : "Happened \(moment.occurrences) times in this clip."
    }

    private func timestamp(_ seconds: Double) -> String {
        String(format: "%d:%04.1f", Int(seconds) / 60, seconds.truncatingRemainder(dividingBy: 60))
    }
}

// MARK: - Player layer

/// Bare video layer (no system controls) so the picture can be zoomed.
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.playerLayer.player = player
    }

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
