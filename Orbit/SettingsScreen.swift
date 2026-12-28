import PhotosUI
import SwiftUI

struct SettingsScreen: View {
    @Binding var wallpaper: WallpaperChoice
    let model: OrbitModel
    let statuses: [SetupArea: SetupStatus]
    let version: String
    let openLogs: () -> Void
    @State private var photoItem: PhotosPickerItem?
    @State private var photoError: String?
    @State private var loadingPhoto = false
    @State private var device = DeviceInfo.current
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    private let photo = WallpaperPhoto.shared

    var body: some View {
        QuietPage(title: "Settings", subtitle: "Orbit \(version)") {
            OrbitList {
                Section("Connections") {
                    link(.executor)
                    link(.ai)
                }
                Section("Your data") {
                    link(.permissions)
                    link(.health)
                }
                wallpaperSection
                Section("Widgets & Watch") {
                    link(.widgets)
                    link(.watch)
                }
                Section("Diagnostics") {
                    Button(action: openLogs) {
                        OrbitSettingsRow(title: "Logs", symbol: "list.bullet.rectangle") {
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(theme.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                }
                thisIPhone
                Section("About") {
                    NavigationLink(value: OrbitDestination.acknowledgements) {
                        OrbitSettingsRow(title: "Acknowledgements", symbol: "heart") { EmptyView() }
                    }
                }
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await usePhoto(item) }
        }
        .alert("Photo", isPresented: Binding { photoError != nil } set: { if !$0 { photoError = nil } }) {
            Button("OK") {}
        } message: {
            Text(photoError ?? "")
        }
    }

    private var thisIPhone: some View {
        Section {
            LabeledContent("Model", value: device.title)
            LabeledContent("Identifier", value: device.identifier)
                .textSelection(.enabled)
            LabeledContent("Layout", value: DeviceInfo.layout(systemColumn: hasSystemColumn))
            if device.isDuo && !SystemBar.isDuoHardware {
                Button("Reset detection", systemImage: "arrow.counterclockwise") {
                    SystemBar.resetDetection()
                    device = DeviceInfo.current
                }
            }
        } header: {
            Text("This iPhone")
        } footer: {
            Text(SystemBar.isDuoHardware
                 ? "Orbit recognises the iPhone Duo by its hardware and uses its system bar on every display."
                 : "Orbit shows the iPhone Duo layout once it has seen the inner display's system column. Reset if that is wrong; the layout follows on the next launch.")
        }
    }

    private func link(_ area: SetupArea) -> some View {
        NavigationLink(value: OrbitDestination.setup(area)) {
            OrbitSettingsRow(title: area.title, symbol: area.symbol) {
                if let status = statuses[area] { StatusDot(status) }
            }
        }
    }

    private var wallpaperSection: some View {
        Section {
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    WallpaperThumbnail(title: "Default", selected: wallpaper == .automatic,
                                       image: Image(OrbitWallpaper.default.assetName(display: .outer, night: night))) {
                        wallpaper = .automatic
                    }
                    ForEach(OrbitWallpaper.allCases) { motif in
                        WallpaperThumbnail(title: motif.title, selected: wallpaper == .motif(motif),
                                           image: Image(motif.assetName(display: .outer, night: night))) {
                            wallpaper = .motif(motif)
                        }
                    }
                    if let image = photo.image {
                        WallpaperThumbnail(title: "Photo", selected: wallpaper == .photo, image: Image(uiImage: image)) {
                            wallpaper = .photo
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            if loadingPhoto {
                HStack(spacing: OrbitSpacing.xs) {
                    ProgressView()
                    Text("Preparing photo…")
                        .foregroundStyle(.secondary)
                }
            } else {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(photo.image == nil ? "Use a photo from Photos" : "Choose another photo", systemImage: "photo")
                }
            }
            if photo.image != nil {
                Button("Remove photo", systemImage: "trash", role: .destructive, action: removePhoto)
                    .disabled(loadingPhoto)
            }
        } header: {
            Text("Wallpaper")
        } footer: {
            Text("Default is \(OrbitWallpaper.default.title). Light and night follow the system appearance. Apps can't read the iOS wallpaper, so Orbit can use a photo you pick instead; it stays on this iPhone.")
        }
    }

    private var night: Bool { colorScheme == .dark }

    private func usePhoto(_ item: PhotosPickerItem) async {
        loadingPhoto = true
        defer {
            loadingPhoto = false
            photoItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw WallpaperPhotoError.unreadable }
            try await photo.set(data)
            wallpaper = .photo
        } catch {
            photoError = error.localizedDescription
        }
    }

    private func removePhoto() {
        do {
            try photo.remove()
            if wallpaper == .photo {
                wallpaper = .automatic
            }
        } catch {
            photoError = error.localizedDescription
        }
    }
}

/// A page of settings or details inside a tab.
struct QuietPage<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn

    var body: some View {
        content
            .environment(\.orbitListHeading, AnyView(heading))
            .scrollEdgeEffectHidden(hasSystemColumn, for: .top)
            .frame(maxWidth: 680, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
            .background { QuietBackdrop() }
            .navigationTitle(title)
            .toolbar(removing: .title)
            .navigationBarTitleDisplayMode(.inline)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(theme.primary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
            }
        }
        // Clear of the row's round corners, which clip it.
        .padding(EdgeInsets(top: OrbitSpacing.xxs, leading: OrbitSpacing.xxs, bottom: OrbitSpacing.s, trailing: OrbitSpacing.xxs))
    }
}
