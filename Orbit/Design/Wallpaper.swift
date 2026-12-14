import ImageIO
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The photo the user picked as wallpaper, loaded once and kept in memory while Orbit runs.
@MainActor
@Observable
final class WallpaperPhoto {
    static let shared = WallpaperPhoto()

    private(set) var image: UIImage?
    @ObservationIgnored private let store: WallpaperPhotoStore

    init(store: WallpaperPhotoStore = .standard) {
        self.store = store
        image = store.load().flatMap(UIImage.init(data:))
    }

    /// Saves a picked photo, scaled down to at most 3000 pixels on its long side. ImageIO decodes straight to that
    /// size off the main actor, so a 48 MP HEIC neither spikes memory nor stalls the UI.
    func set(_ data: Data) async throws {
        let store = store
        let jpeg = try await Task.detached(priority: .userInitiated) {
            let jpeg = try WallpaperPhoto.downscaledJPEG(data, longSide: 3000)
            try store.save(jpeg)
            return jpeg
        }.value
        image = UIImage(data: jpeg)
    }

    func remove() throws {
        try store.remove()
        image = nil
    }

    nonisolated private static func downscaledJPEG(_ data: Data, longSide: Int) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  // Applies the photo's orientation.
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: longSide,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary)
        else { throw WallpaperPhotoError.unreadable }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw WallpaperPhotoError.unreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw WallpaperPhotoError.unreadable }
        return output as Data
    }
}

enum WallpaperPhotoError: LocalizedError {
    case unreadable

    var errorDescription: String? { "Orbit could not read this photo." }
}

/// The wallpaper behind home and every window. It follows the system appearance (light or night) and
/// crossfades when the pick or the appearance changes.
struct WallpaperView: View {
    let choice: WallpaperChoice
    let display: WallpaperDisplay
    @Environment(\.colorScheme) private var colorScheme
    private let photo = WallpaperPhoto.shared

    var body: some View {
        let resolved = Appearance.resolve(choice: choice, hasPhoto: photo.image != nil, display: display,
                                          night: colorScheme == .dark)
        ZStack {
            Color.clear
                .overlay { image(resolved) }
                .overlay {
                    if resolved == .photo, photo.image != nil { photoScrim }
                }
                .clipped()
                .id(resolved)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.6), value: resolved)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    @ViewBuilder private func image(_ resolved: ResolvedWallpaper) -> some View {
        switch resolved {
        case .asset(let name):
            Image(name)
                .resizable()
                .scaledToFill()
        case .photo:
            if let image = photo.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
    }

    /// Keeps the clock and the field readable on any photo: a light veil behind the dark clock in light mode, a dark
    /// one behind the white clock at night, strongest at the top where the clock sits.
    private var photoScrim: some View {
        let night = colorScheme == .dark
        let tone = night ? Color.black : Color.white
        return ZStack {
            if night { Color.black.opacity(0.2) }
            LinearGradient(stops: [
                .init(color: tone.opacity(0.4), location: 0),
                .init(color: tone.opacity(0.3), location: 0.3),
                .init(color: tone.opacity(0), location: 0.6),
            ], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// A wallpaper thumbnail for the picker in Settings.
struct WallpaperThumbnail: View {
    let title: String
    let selected: Bool
    let image: Image?
    let action: () -> Void
    @Environment(\.orbitTheme) private var theme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.rowFill)
                    .frame(width: 62, height: 118)
                    .overlay {
                        image?
                            .resizable()
                            .scaledToFill()
                    }
                    .clipShape(.rect(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(selected ? theme.accent : theme.edge, lineWidth: selected ? 2.5 : 0.75)
                    }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(selected ? theme.accent : theme.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
