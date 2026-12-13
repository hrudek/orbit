import PhotosUI
import SwiftUI

/// Settings: appearance (design and wallpaper), connections, other screens and diagnostics. Each row
/// opens its page on top, in the same window.
struct SettingsScreen: View {
    @Binding var design: OrbitDesign
    @Binding var wallpaper: WallpaperChoice
    let statuses: [SetupArea: SetupStatus]
    let version: String
    let close: () -> Void
    let openLogs: () -> Void
    @State private var photoItem: PhotosPickerItem?
    @State private var photoError: String?
    @Environment(\.orbitTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    private let photo = WallpaperPhoto.shared

    var body: some View {
        OrbitWindow(title: "Settings", subtitle: "Orbit \(version)", icon: .system("gearshape"), close: close) {
            List {
                appearance
                wallpaperSection
                Section("Connections") {
                    link(.executor, title: "Executor")
                    link(.ai, title: "AI providers and models")
                    link(.permissions, title: "Data access")
                }
                Section("On other screens") {
                    link(.widgets, title: "Widgets")
                    link(.watch, title: "Watch")
                    link(.health, title: "Health")
                }
                Section("Diagnostics") {
                    Button(action: openLogs) {
                        HStack {
                            Label("Logs", systemImage: "list.bullet.rectangle")
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(.rect)
                    }
                    .foregroundStyle(theme.primary)
                }
            }
            .scrollContentBackground(.hidden)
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

    private var appearance: some View {
        Section {
            ForEach(OrbitDesign.allCases) { option in
                Button {
                    withAnimation(.smooth) { design = option }
                } label: {
                    HStack(spacing: 12) {
                        Text(option.letter)
                            .font(.headline.monospaced())
                            .foregroundStyle(option == design ? theme.onAccent : theme.primary)
                            .frame(width: 34, height: 34)
                            .background(option == design ? theme.accent : theme.rowFill,
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title)
                                .foregroundStyle(theme.primary)
                            Text(option.summary)
                                .font(.caption)
                                .foregroundStyle(theme.secondary)
                        }
                        Spacer()
                        if option == design {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(theme.accent)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == design ? .isSelected : [])
            }
        } header: {
            Text("Design")
        } footer: {
            Text("Both designs show the same apps and settings. Switch any time; the change applies at once.")
        }
    }

    private var wallpaperSection: some View {
        Section {
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    WallpaperThumbnail(title: "Default", selected: wallpaper == .automatic,
                                       image: Image(design.defaultWallpaper.assetName(display: .outer, night: night))) {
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
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(photo.image == nil ? "Use a photo from Photos" : "Choose another photo", systemImage: "photo")
            }
            if photo.image != nil {
                Button("Remove photo", systemImage: "trash", role: .destructive, action: removePhoto)
            }
        } header: {
            Text("Wallpaper")
        } footer: {
            Text("Default is \(design.defaultWallpaper.title) for \(design.title). Light and night follow the system appearance. Apps can't read the iOS wallpaper, so Orbit can use a photo you pick instead; it stays on this iPhone.")
        }
    }

    private var night: Bool { colorScheme == .dark }

    private func link(_ area: SetupArea, title: String) -> some View {
        NavigationLink(value: OrbitDestination.setup(area)) {
            HStack {
                Label(title, systemImage: area.symbol)
                Spacer()
                if let status = statuses[area] {
                    Text(status.text)
                        .font(.footnote)
                        .foregroundStyle(status.color)
                }
            }
        }
    }

    private func usePhoto(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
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
