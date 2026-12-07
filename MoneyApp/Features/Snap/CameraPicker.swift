import SwiftUI
import UIKit

/// The system camera, for snapping a receipt. SwiftUI has no camera view of its
/// own, so this is the one UIKit bridge in the app.
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: @MainActor (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
        } else {
            // The presenting view normally prevents this; never assign an unavailable source.
            Task { @MainActor in dismiss() }
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) { }

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage, dismiss: { dismiss() })
    }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: @MainActor (Data) -> Void
        let dismiss: @MainActor () -> Void

        init(onImage: @escaping @MainActor (Data) -> Void, dismiss: @escaping @MainActor () -> Void) {
            self.onImage = onImage
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            dismiss()
            guard let image else { return }
            let deliver = onImage
            Task.detached(priority: .userInitiated) {
                guard let data = image.jpegData(compressionQuality: 0.9) else { return }
                await deliver(data)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}
