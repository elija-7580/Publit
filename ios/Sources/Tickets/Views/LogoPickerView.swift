import PhotosUI
import SwiftUI
import UIKit

/// Logos as Publit keeps them: decoded, at most 480 × 160 pixels, PNG.
enum LogoImages {
    static func prepare(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let px = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard px.width >= 16, px.height >= 16 else { return nil }
        let f = min(1, min(480 / px.width, 160 / px.height))
        let size = CGSize(width: max(1, (px.width * f).rounded()), height: max(1, (px.height * f).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// Choose the operator's logo from Photos, or none. Publit no longer searches Wikimedia for logos (no request
/// leaves the phone for this); the operator's symbol stays the fallback on the ticket.
struct LogoPickerView: View {
    /// Shown for context only; nothing is looked up or sent for it.
    let operatorName: String
    let onPick: (_ png: Data?, _ credit: String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?

    var body: some View {
        List {
            Section {
                PhotosPicker(selection: $photo, matching: .images) {
                    Label(L10n.t("Choose image"), systemImage: "photo")
                }
                Button(role: .destructive) {
                    onPick(nil, nil)
                    dismiss()
                } label: {
                    Label(L10n.t("No logo"), systemImage: "nosign")
                }
            } footer: {
                Text("Choose an image from Photos. Only the image stays on your iPhone; without one, the ticket shows the operator's symbol.")
            }
        }
        .inkList()
        .navigationTitle(L10n.t("Logo"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let png = await Task.detached(priority: .userInitiated, operation: { LogoImages.prepare(data) }).value {
                    onPick(png, nil)
                    dismiss()
                }
                photo = nil
            }
        }
    }
}
