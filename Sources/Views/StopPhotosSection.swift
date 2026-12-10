// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import UIKit

/// Photos of the stop from Wikimedia Commons (#240), so you know what the platform or the entrance
/// looks like. Each photo carries its author and licence underneath and opens its Commons page.
/// Nothing shows when there are no free photos, when Settings → Stations → "Station photos" is off,
/// or in Low Data Mode. At the end of the stop board, so the departures stay first.
struct StopPhotosSection: View {
    let photos: [StopPhoto]

    var body: some View {
        if !photos.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(photos) { StopPhotoCard(photo: $0) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
                .listRowInsets(EdgeInsets())
                .accessibilityIdentifier("stopPhotos")
            } header: {
                Text("Photos")
            } footer: {
                Text("Photos from Wikimedia Commons under free licences. They may be older than the station today.")
            }
        }
    }

    /// The photos for a stop board, or none when "Station photos" is off.
    static func load(name: String, coordinate: LatLon, exact: Bool, enabled: Bool) async -> [StopPhoto] {
        guard enabled else { return [] }
        return await StopPhotoLoader.shared.photos(at: coordinate, name: name,
                                                   radius: exact ? StopPhotos.streetStopRadius : StopPhotos.stationRadius)
    }
}

private struct StopPhotoCard: View {
    let photo: StopPhoto
    @Environment(\.openURL) private var openURL
    @State private var image: UIImage?
    @State private var failed = false

    static let size = CGSize(width: 200, height: 150)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { openURL(photo.pageURL) } label: {
                ZStack {
                    Rectangle().fill(Color.secondary.opacity(0.12))
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else if failed {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: Self.size.width, height: Self.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text(verbatim: StopPhotos.displayTitle(photo.id)))
            .accessibilityHint(Text("Opens the photo on Wikimedia Commons"))
            // The licences ask for author, licence and a link: always under the photo, never hidden.
            Group {
                if let licenceURL = photo.licenceURL {
                    Link(destination: licenceURL) { attribution }
                } else {
                    attribution
                }
            }
            .frame(width: Self.size.width, alignment: .leading)
        }
        .task(id: photo.thumbnailURL) {
            guard image == nil else { return }
            do {
                let data = try await StopPhotoLoader.shared.thumbnail(photo.thumbnailURL)
                image = UIImage(data: data)
                failed = image == nil
            } catch {
                failed = true
            }
        }
    }

    private var attribution: some View {
        Text(verbatim: photo.attribution)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
    }
}
