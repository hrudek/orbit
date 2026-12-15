import PhotosUI
import SwiftUI

/// Settings: one column of groups next to the sidebar. The status of each connection (each opens its page on top),
/// the wallpaper, the AI providers (each opens its page), and diagnostics.
struct SettingsScreen: View {
    @Binding var wallpaper: WallpaperChoice
    let model: OrbitModel
    let statuses: [SetupArea: SetupStatus]
    let version: String
    let close: () -> Void
    let openLogs: () -> Void
    @State private var photoItem: PhotosPickerItem?
    @State private var photoError: String?
    @State private var restoreError: String?
    @State private var restoring: String?
    @State private var forgetting: DeletedMiniApps.Entry?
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
                if !model.deletedApps.isEmpty {
                    recentlyDeleted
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

    /// Apps deleted on this phone, with Restore; a swipe forgets one for good. T3 Code apps also keep their code in
    /// the T3 project.
    private var recentlyDeleted: some View {
        Section {
            ForEach(model.deletedApps) { entry in
                let t3 = T3AppBuildRequest.isT3Source(entry.source)
                OrbitSettingsRow(title: entry.manifest.name, symbol: t3 ? "chevron.left.forwardslash.chevron.right" : "trash",
                                 detail: "Deleted \(entry.deletedAt.formatted(.relative(presentation: .named)))"
                                     + (t3 ? " · built by T3 Code" : "")) {
                    if restoring == entry.id {
                        ProgressView()
                    } else {
                        Button("Restore") { restore(entry) }
                            .buttonStyle(.bordered)
                            .disabled(restoring != nil)
                    }
                }
                .swipeActions(allowsFullSwipe: false) {
                    Button("Forget", systemImage: "trash", role: .destructive) { forgetting = entry }
                        .disabled(restoring != nil)
                }
            }
        } header: {
            Text("Recently deleted")
        } footer: {
            Text("Restore brings an app back as it was when you deleted it. Swipe to forget one for good.")
        }
        .confirmationDialog("Permanently forget “\(forgetting?.manifest.name ?? "")”?",
                            isPresented: Binding { forgetting != nil } set: { if !$0 { forgetting = nil } },
                            titleVisibility: .visible, presenting: forgetting) { entry in
            Button("Forget permanently", role: .destructive) { model.forgetDeleted(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Orbit can no longer restore it.")
        }
        .alert("Couldn’t restore", isPresented: Binding { restoreError != nil } set: { if !$0 { restoreError = nil } }) {
            Button("OK") {}
        } message: {
            Text(restoreError ?? "")
        }
    }

    private func restore(_ entry: DeletedMiniApps.Entry) {
        restoring = entry.id
        Task {
            do {
                try await model.restoreDeleted(entry)
            } catch {
                restoreError = error.localizedDescription
            }
            restoring = nil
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

/// Settings and the pages on top of it: a column of comfortable width in the content area next to the sidebar, on
/// the panel surface. The heading is the first row of the page's `OrbitList`, so it scrolls with the content like the
/// Apps heading rather than staying on top. Back and Close show only where no system column offers them.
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
        // The trailing edge of the cards is decided here once. The safe area may or may not report the iPhone Duo's
        // system column, so the page reserves whichever is wider, the inset or the column, never both.
        GeometryReader { proxy in
            let inset = proxy.safeAreaInsets.trailing
            let column = columnWidth > 0 ? max(inset, columnWidth) : 0
            content
                .environment(\.orbitListHeading, AnyView(header))
                // On the Duo the navigation bar only hosts the column's items: no header band as rows pass under it.
                .scrollEdgeEffectHidden(hasSystemColumn, for: .top)
                .frame(maxHeight: .infinity)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
                .padding(.trailing, max(inset, column))
                .background {
                    // The panel runs to the screen edge, under the Duo's column too, so the column sits on the panel
                    // rather than on the wallpaper; only the cards keep clear of it.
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
        // Where the heading sat above the list: the row starts at the list's margins, so they come off.
        .padding(.horizontal, OrbitSpacing.l - Self.targetOverhang - OrbitList<EmptyView>.margin)
        .padding(.top, OrbitSpacing.s - Self.targetOverhang - OrbitList<EmptyView>.topMargin)
        .padding(.bottom, OrbitSpacing.xxs)
    }

    /// How far a 44 pt target reaches past its visible circle on each side.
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
