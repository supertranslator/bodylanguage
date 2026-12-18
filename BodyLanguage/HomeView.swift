import SwiftUI

struct HomeView: View {
    var chooseClip: () -> Void

    var body: some View {
        VStack(spacing: DS.Space.xl) {
            Spacer()
            Image(systemName: "figure.wave")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(Brand.amber)
            VStack(spacing: DS.Space.s) {
                Text("Body Language")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(Brand.navy)
                Text("Pick a clip of one person. The app learns how they normally look in that clip, then shows the moments where their face or head did something unusual.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            Button(action: chooseClip) {
                Label("Choose a Clip", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(PrimaryActionButtonStyle())

            VStack(spacing: DS.Space.xs) {
                Text("Works best when the face is large, well lit and facing the camera for at least a few seconds.")
                Text("Analysed on this iPhone. Nothing is uploaded.")
                Text("Readings are possibilities, not facts. This app cannot tell whether someone is lying.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(DS.Space.xl)
    }
}

struct AnalysisProgressView: View {
    var progress: Double
    var cancel: () -> Void

    var body: some View {
        VStack(spacing: DS.Space.xl) {
            Spacer()
            ProgressView(value: progress)
                .tint(Brand.amber)
            Text(progress > 0 ? "Reading the face, frame by frame… \(Int(progress * 100))%" : "Opening the clip…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Button("Cancel", action: cancel)
                .buttonStyle(SecondaryActionButtonStyle())
        }
        .padding(DS.Space.xl)
    }
}
