import SwiftUI
import Photos
import UniformTypeIdentifiers

/// The system recorder owns the camera only while this cover is presented.
struct VideoRecorder: UIViewControllerRepresentable {
    let front: Bool
    let finish: (String?) -> Void

    static var available: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
            && UIImagePickerController.availableMediaTypes(for: .camera)?.contains(UTType.movie.identifier) == true
    }

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.movie.identifier]
        picker.cameraCaptureMode = .video
        if front && UIImagePickerController.isCameraDeviceAvailable(.front) {
            picker.cameraDevice = .front
        }
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let finish: (String?) -> Void
        private var saving = false

        init(finish: @escaping (String?) -> Void) { self.finish = finish }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            if !saving { finish(nil) }
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let url = info[.mediaURL] as? URL else {
                finish("Couldn’t read the recording")
                return
            }
            save(url, from: picker)
        }

        // Keep the recorder and its temporary URL alive until Photos confirms.
        private func save(_ url: URL, from picker: UIImagePickerController) {
            guard !saving else { return }
            saving = true
            let spinner = UIActivityIndicatorView(style: .large)
            spinner.accessibilityLabel = "Saving video"
            spinner.center = CGPoint(x: picker.view.bounds.midX, y: picker.view.bounds.midY)
            spinner.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
            picker.view.addSubview(spinner)
            picker.view.isUserInteractionEnabled = false
            spinner.startAnimating()
            let background = CaptureBackgroundTime()
            Task {
                defer { background.finish() }
                let result = await PhotoLibrarySaver.saveVideo(url)
                spinner.removeFromSuperview()
                picker.view.isUserInteractionEnabled = true
                saving = false
                let message: String
                switch result {
                case .saved:
                    finish("Video saved to Photos")
                    return
                case .deniedOrRestricted:
                    message = "Allow FrameShift to add to Photos in Settings, then try again."
                case .failed:
                    message = "Check available storage and try again."
                }
                let alert = UIAlertController(title: "Video couldn’t be saved", message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Try Again", style: .default) { _ in
                    self.save(url, from: picker)
                })
                alert.addAction(UIAlertAction(title: "Discard Video", style: .destructive) { _ in
                    self.finish(nil)
                })
                picker.present(alert, animated: true)
            }
        }
    }
}
