import ImageIO
import SwiftUI
import UIKit

/// A machine's photo, or the picture of its kind while there is none. Both have the same canvas, so nothing moves when one replaces the other.
struct DevicePicture: View {
    let kind: FleetMachine.Kind
    var picture: String?
    var offline = false
    let stale: Bool
    @Environment(FleetPictures.self) private var pictures: FleetPictures?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let file = pictures?.file(picture)
        let photo = file.map(DevicePhotos.shared.photo) ?? .unreadable
        Color.clear
            .aspectRatio(DevicePhotos.canvas, contentMode: .fit)
            .overlay {
                switch photo {
                case .decoded(let image): draw(Image(uiImage: image))
                case .waiting: EmptyView() // for a moment: the drawn picture would only flash up
                case .unreadable: draw(Image("device-\(kind.rawValue)"))
                }
            }
            .saturation(offline ? 0.45 : stale ? 0.6 : 1)
            .opacity(offline ? 0.7 : stale ? 0.75 : 1)
            .task(id: file) {
                if let file { await DevicePhotos.shared.load(file, scale: displayScale) }
            }
            .accessibilityHidden(true)
    }

    private func draw(_ image: Image) -> some View {
        image.resizable().interpolation(.high).scaledToFit()
    }
}

extension DevicePicture {
    init(machine: FleetMachine, stale: Bool) {
        self.init(kind: machine.kind, picture: machine.picture, offline: machine.online == false && !stale, stale: stale)
    }
}

/// The photos decoded for the screen, off the main thread and once for all places that show them.
@MainActor
@Observable
final class DevicePhotos {
    enum Photo {
        case waiting, unreadable
        case decoded(UIImage)
    }

    static let shared = DevicePhotos()
    static let canvas = CGSize(width: 900, height: 660)
    /// The height of the largest tile, in points.
    private static let largestHeight: CGFloat = 168

    private var photos: [URL: Photo] = [:]
    @ObservationIgnored private var decoding: Set<URL> = []

    func photo(_ file: URL) -> Photo { photos[file] ?? .waiting }

    func load(_ file: URL, scale: CGFloat) async {
        guard photos[file] == nil, decoding.insert(file).inserted else { return }
        defer { decoding.remove(file) }
        let pixels = Int(Self.largestHeight * Self.canvas.width / Self.canvas.height * scale)
        let image = await Task.detached(priority: .userInitiated) { Self.decode(file, pixels: pixels) }.value
        photos[file] = image.map(Photo.decoded) ?? .unreadable
    }

    private nonisolated static func decode(_ file: URL, pixels: Int) -> UIImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                       kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary
        return CGImageSourceCreateWithURL(file as CFURL, nil)
            .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
            .map { UIImage(cgImage: $0) }
    }
}
