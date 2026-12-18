//  Reused unchanged from the Dog Translator app (SuperTranslator6).

import SwiftUI
import PhotosUI

struct VideoPickerView: UIViewControllerRepresentable {
    @Binding var selectedVideo: URL?
    @Binding var isAnalyzing: Bool
    @Environment(\.dismiss) private var dismiss
    
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .videos
        configuration.selectionLimit = 1
        
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: VideoPickerView
        
        init(_ parent: VideoPickerView) {
            self.parent = parent
        }
        
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider,
                  provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) else {
                parent.dismiss()
                return
            }

            // Flip isAnalyzing IMMEDIATELY so the loading view appears as the
            // picker dismisses - no blank-background gap. The selectedVideo
            // URL is set below once the file copy completes; the routing in
            // ContentView treats "isAnalyzing && (model not ready OR no URL
            // yet)" as the loading state, so the user stays on the loading
            // screen through both phases.
            parent.isAnalyzing = true
            parent.dismiss()

            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, error in
                guard let url = url else {
                    DispatchQueue.main.async { self.parent.isAnalyzing = false }
                    return
                }

                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension("mov")

                do {
                    if FileManager.default.fileExists(atPath: tempURL.path) {
                        try FileManager.default.removeItem(at: tempURL)
                    }
                    try FileManager.default.copyItem(at: url, to: tempURL)

                    DispatchQueue.main.async {
                        self.parent.selectedVideo = tempURL
                    }
                } catch {
                    print("Error copying video: \(error)")
                    DispatchQueue.main.async {
                        self.parent.isAnalyzing = false
                    }
                }
            }
        }
    }
}
