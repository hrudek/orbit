import Observation
import SwiftUI
import UIKit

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

    /// Saves a picked photo, scaled down to at most 3000 pixels on its long side.
    func set(_ data: Data) throws {
        guard let picked = UIImage(data: data) else { throw WallpaperPhotoError.unreadable }
        guard let jpeg = Self.downscaled(picked, longSide: 3000).jpegData(compressionQuality: 0.88) else {
            throw WallpaperPhotoError.unreadable
        }
        try store.save(jpeg)
        image = UIImage(data: jpeg)
    }

    func remove() throws {
        try store.remove()
        image = nil
    }

    private static func downscaled(_ image: UIImage, longSide: CGFloat) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let factor = min(1, longSide / max(pixels.width, pixels.height, 1))
        let target = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Drawing also applies the photo's orientation.
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

enum WallpaperPhotoError: LocalizedError {
    case unreadable

    var errorDescription: String? { "Orbit could not read this photo." }
}

/// The wallpaper behind home and every window. It follows the system appearance (light or night) and
/// crossfades when the design, the pick or the appearance changes.
struct WallpaperView: View {
    let design: OrbitDesign
    let choice: WallpaperChoice
    let display: WallpaperDisplay
    @Environment(\.colorScheme) private var colorScheme
    private let photo = WallpaperPhoto.shared

    var body: some View {
        let resolved = Appearance.resolve(design: design, choice: choice, hasPhoto: photo.image != nil,
                                          display: display, night: colorScheme == .dark)
        ZStack {
            Color.clear
                .overlay { image(resolved) }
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
                    // Keeps the clock and the field readable on any photo.
                    .overlay(Color.black.opacity(colorScheme == .dark ? 0.35 : 0.08))
            }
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
