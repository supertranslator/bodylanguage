//  Top-level routing: Home → Analysing → Results. Same state-driven flow as
//  the Dog Translator app's ContentView.

import SwiftUI

struct ContentView: View {
    @State private var selectedVideo: URL?
    @State private var isAnalyzing = false
    @State private var showingVideoPicker = false
    @State private var report: ClipReport?
    @State private var errorMessage: String?
    @StateObject private var analyzer = ClipAnalyzer()

    var body: some View {
        Group {
            if let errorMessage {
                ErrorStateView(title: "Couldn't analyse this clip", message: errorMessage) { reset() }
            } else if let report, let selectedVideo {
                ResultsView(videoURL: selectedVideo, report: report) { reset() }
            } else if isAnalyzing {
                AnalysisProgressView(progress: analyzer.progress) { reset() }
            } else {
                HomeView { showingVideoPicker = true }
            }
        }
        .sheet(isPresented: $showingVideoPicker) {
            VideoPickerView(selectedVideo: $selectedVideo, isAnalyzing: $isAnalyzing)
        }
        // The picker sets the URL once the file has been copied; analysis
        // starts then and is cancelled if the user leaves.
        .task(id: selectedVideo) {
            guard let url = selectedVideo, report == nil else { return }
            do {
                let result = try await analyzer.analyze(url)
                report = result
            } catch is CancellationError {
                // The user went back; nothing to show.
            } catch {
                errorMessage = error.localizedDescription
            }
            // Skip if the user already went back or picked another clip.
            if selectedVideo == url { isAnalyzing = false }
        }
    }

    private func reset() {
        if let selectedVideo { try? FileManager.default.removeItem(at: selectedVideo) }
        selectedVideo = nil
        report = nil
        errorMessage = nil
        isAnalyzing = false
    }
}
