import PhotosUI
import SwiftUI

/// Settings: one column of groups next to the sidebar. The status of each connection (each opens its page on top),
/// design and wallpaper, the AI providers (each opens its page), and diagnostics.
struct SettingsScreen: View {
    @Binding var design: OrbitDesign
    @Binding var wallpaper: WallpaperChoice
    let model: OrbitModel
    let statuses: [SetupArea: SetupStatus]
    let version: String
    let close: () -> Void
    let openLogs: () -> Void
    @State private var photoItem: PhotosPickerItem?
    @State private var photoError: String?
    @State private var device = DeviceInfo.current
    @Environment(\.orbitTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    private let photo = WallpaperPhoto.shared

    var body: some View {
        SettingsPageView(title: "Settings", subtitle: "Orbit \(version)", close: close) {
            OrbitList {
                Section("Status") {
                    link(.executor)
                    link(.permissions)
                    link(.watch)
                    link(.health)
                    link(.widgets)
                }
                appearance
                wallpaperSection
                Section {
                    ForEach(AIProvidersScreen.ordered) { AIProviderRow(kind: $0, model: model) }
                } header: {
                    Text("AI providers")
                } footer: {
                    Text(AIProvidersScreen.footer)
                }
                thisIPhone
                Section("Diagnostics") {
                    Button(action: openLogs) {
                        OrbitSettingsRow(title: "Logs", symbol: "list.bullet.rectangle") {
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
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

    /// The iPhone Orbit detected and the layout it chose; "Reset detection" forgets a Duo column seen before, for
    /// example one restored from another iPhone's backup.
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
                if let status = statuses[area] {
                    StatusDot(text: status.text, color: status.color)
                }
            }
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
                            .background(option == design ? theme.accent : theme.primary.opacity(0.08),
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

/// Settings and the pages on top of it: a column of comfortable width in the content area next to the sidebar, on
/// the panel surface. Back and Close show only where no system column offers them.
struct SettingsPageView<Content: View>: View {
    let title: String
    var subtitle: String?
    var back: (() -> Void)?
    var close: (() -> Void)?
    @ViewBuilder var content: Content
    @Environment(\.orbitTheme) private var theme
    @Environment(\.orbitSystemColumn) private var hasSystemColumn
    @Environment(\.orbitSystemColumnWidth) private var columnWidth

    var body: some View {
        VStack(spacing: 0) {
            header
            content
                .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        // The iPhone Duo's system column stays free: neither the cards nor the panel reach under it.
        .padding(.trailing, columnWidth)
        .ignoresSafeArea(.container, edges: columnWidth > 0 ? .trailing : [])
        .background {
            Color.clear
                .orbitSurface(.panel, in: Rectangle())
                .padding(.trailing, columnWidth)
                .ignoresSafeArea(edges: columnWidth > 0 ? [.top, .bottom, .leading] : .all)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let back, !hasSystemColumn {
                circleButton("chevron.backward", label: "Back", action: back)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(theme.isGlass ? .title2.bold() : .title3.weight(.semibold))
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let close, !hasSystemColumn {
                circleButton("xmark", label: "Close", action: close)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.primary)
                .frame(width: 34, height: 34)
                .background(theme.rowFill, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
