import SwiftUI
import UIKit

/// Full-screen preview sheet for a transaction's local receipt attachment.
struct AttachmentPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let filename: String
    let onRemove: () -> Void

    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ScrollView {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: Metrics.cardRadius))
                            .padding()
                    }
                } else {
                    ContentUnavailableView {
                        Label { Text("Attachment unavailable") } icon: { Image.app("photo") }
                    } description: {
                        Text("The receipt image could not be loaded on this device.")
                    }
                }
            }
            .background(Palette.ground)
            .navigationTitle("Receipt attachment")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", role: .close) { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Remove", role: .destructive) {
                        onRemove()
                    }
                }
            }
            .task {
                if let data = AttachmentStore.loadData(filename: filename) {
                    image = UIImage(data: data)
                }
            }
        }
    }
}
