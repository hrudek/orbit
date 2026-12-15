import PhotosUI
import SwiftUI

struct SettingsScreen: View {
    @Binding var wallpaper: WallpaperChoice
    let model: OrbitModel
    let statuses: [SetupArea: SetupStatus]
    let version: String
    let close: () -> Void
    let openLogs: () -> Void
    @State private var photoItem: PhotosPickerItem?
    @State private var photoError: String?
    @State private var loadingPhoto = false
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
        GeometryReader { proxy in
            let inset = proxy.safeAreaInsets.trailing
            let column = columnWidth > 0 ? max(inset, columnWidth) : 0
            content
                .environment(\.orbitListHeading, AnyView(header))
                .scrollEdgeEffectHidden(hasSystemColumn, for: .top)
                .frame(maxHeight: .infinity)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
                .padding(.trailing, max(inset, column))
                .background {
                    Color.clear
                        .orbitSurface(.panel, in: Rectangle())
                        .ignoresSafeArea()
                }
        }
        .ignoresSafeArea(.container, edges: .trailing)
    }

    private var header: some View {
        HStack(spacing: OrbitSpacing.xxs) {
            if let back, !hasSystemColumn {
                circleButton("chevron.backward", label: "Back", action: back)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.title2.bold())
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(theme.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.leading, back != nil && !hasSystemColumn ? 0 : Self.targetOverhang)
            Spacer(minLength: OrbitSpacing.xxs)
            if let close, !hasSystemColumn {
                circleButton("xmark", label: "Close", action: close)
            }
        }
        .padding(.horizontal, OrbitSpacing.l - Self.targetOverhang - OrbitList<EmptyView>.margin)
        .padding(.top, OrbitSpacing.s - Self.targetOverhang - OrbitList<EmptyView>.topMargin)
        .padding(.bottom, OrbitSpacing.xxs)
    }

    private static var targetOverhang: CGFloat { (OrbitSpacing.minTarget - OrbitSpacing.smallControl) / 2 }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.primary)
                .frame(width: OrbitSpacing.smallControl, height: OrbitSpacing.smallControl)
                .background(theme.rowFill, in: Circle())
                .orbitHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
