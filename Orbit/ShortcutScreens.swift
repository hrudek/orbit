import SwiftUI
import UIKit

/// Which shortcut the sheet edits: a new one (nil) or this one.
struct ShortcutEditorRequest: Identifiable {
    let id = UUID()
    let shortcut: AppShortcut?
}

/// Adds or edits a shortcut to another app: pick a known app (with whether it is installed), or type a link, or
/// name a shortcut in the Shortcuts app; then name, icon and color.
struct ShortcutEditor: View {
    enum Kind: Hashable {
        case link, shortcutsApp
    }

    let original: AppShortcut?
    let existingIDs: Set<String>
    let save: (AppShortcut) throws -> Void
    let searchAppIcons: @MainActor (String) async throws -> [AppStoreIcon.App]
    @State private var name: String
    @State private var icon: String
    @State private var tint: MiniAppColor
    @State private var kind: Kind
    @State private var link: String
    @State private var shortcutName: String
    @State private var catalogID: String?
    @State private var showsAppIcon: Bool
    @State private var appStoreID: Int?
    @State private var findingIcon = false
    @State private var search = ""
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss

    static let colors: [MiniAppColor] = [MiniAppColor.Name.blue, .indigo, .purple, .pink, .red, .orange, .yellow, .green, .mint,
                                         .teal, .cyan, .brown, .gray].map(MiniAppColor.named)

    init(original: AppShortcut?, existingIDs: Set<String>,
         searchAppIcons: @escaping @MainActor (String) async throws -> [AppStoreIcon.App] = { _ in [] },
         save: @escaping (AppShortcut) throws -> Void) {
        self.searchAppIcons = searchAppIcons
        self.original = original
        self.existingIDs = existingIDs
        self.save = save
        _name = State(initialValue: original?.name ?? "")
        _icon = State(initialValue: original?.icon ?? AppShortcut.defaultIcon)
        _tint = State(initialValue: original?.tint ?? .named(.blue))
        _catalogID = State(initialValue: original?.catalogID)
        _showsAppIcon = State(initialValue: original?.showsAppIcon ?? true)
        _appStoreID = State(initialValue: original?.appStoreID)
        switch original?.target {
        case .shortcut(let name):
            _kind = State(initialValue: .shortcutsApp)
            _link = State(initialValue: "")
            _shortcutName = State(initialValue: name)
        case .url(let url):
            _kind = State(initialValue: .link)
            _link = State(initialValue: url)
            _shortcutName = State(initialValue: "")
        case nil:
            _kind = State(initialValue: .link)
            _link = State(initialValue: "")
            _shortcutName = State(initialValue: "")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if original == nil {
                    catalog
                }
                opens
                look
            }
            .navigationTitle(original == nil ? "Add Shortcut" : "Edit Shortcut")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: commit)
                        .disabled(draft == nil)
                }
            }
            .alert("Couldn't save shortcut", isPresented: Binding { saveError != nil } set: { if !$0 { saveError = nil } }) {
                Button("Retry", action: commit)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    /// Saves the draft and closes the sheet only when that worked; on failure the fields stay as they are.
    private func commit() {
        guard let draft else { return }
        do {
            try save(draft)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private var catalog: some View {
        Section {
            TextField("Search known apps", text: $search)
                .autocorrectionDisabled()
            ForEach(ShortcutCatalog.search(search).prefix(search.isEmpty ? 14 : 40)) { entry in
                Button { pick(entry) } label: {
                    HStack(spacing: 12) {
                        OrbitAppIcon(symbol: entry.symbol, tint: entry.tint.color(tint: .accentColor), size: 30,
                                     artwork: entry.appStoreID.map(Artwork.appStore))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name)
                                .foregroundStyle(.primary)
                            Text(status(of: entry))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if catalogID == entry.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
        } header: {
            Text("Known apps")
        } footer: {
            Text("Not listed? Enter its link below, or use a shortcut from the Shortcuts app.")
        }
    }

    private var opens: some View {
        Section {
            Picker("Opens with", selection: $kind) {
                Text("Link").tag(Kind.link)
                Text("Shortcuts app").tag(Kind.shortcutsApp)
            }
            .pickerStyle(.segmented)
            switch kind {
            case .link:
                TextField("t3code:// or https://…", text: $link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            case .shortcutsApp:
                TextField("Shortcut name", text: $shortcutName)
                    .autocorrectionDisabled()
            }
        } header: {
            Text("Opens")
        } footer: {
            if let missing { Text(missing).foregroundStyle(.orange) }
            switch kind {
            case .link:
                Text("An app’s URL scheme such as spotify:// or a web link. If the app isn’t installed or the link is wrong, Orbit says so when you open it.")
            case .shortcutsApp:
                Text("Works for any app: once, create a shortcut in the Shortcuts app with the “Open App” action and give it this name.")
            }
        }
    }

    private var look: some View {
        Section("Look") {
            HStack(spacing: 12) {
                OrbitAppIcon(symbol: AppShortcut.validIcon(icon) ?? AppShortcut.defaultIcon, tint: tint.color(tint: .accentColor),
                             size: 44, artwork: draft?.artwork)
                TextField("Name", text: $name)
            }
            if let knownArtwork {
                Toggle(Self.toggleTitle(knownArtwork), isOn: $showsAppIcon)
            }
            Button("Find App Store Icon…", systemImage: "magnifyingglass") { findingIcon = true }
                .sheet(isPresented: $findingIcon) {
                    AppIconSearch(query: name, search: searchAppIcons) { app in
                        appStoreID = app?.trackId
                        showsAppIcon = app != nil
                    }
                }
            TextField("SF Symbol or emoji", text: $icon)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: icon) { _, new in
                    let picked = catalogID.flatMap(ShortcutCatalog.entry(id:))?.symbol
                    if AppShortcut.validIcon(new) != nil, new != original?.icon, new != picked { showsAppIcon = false }
                }
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Self.colors, id: \.self) { color in
                        Button { tint = color } label: {
                            Circle()
                                .fill(color.color(tint: .accentColor).gradient)
                                .frame(width: 30, height: 30)
                                .overlay {
                                    if tint == color {
                                        // A dark ring around the white check keeps it readable on yellow and mint.
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                            .shadow(color: .black.opacity(0.45), radius: 1)
                                    }
                                }
                                .orbitHitTarget()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.string)
                        .accessibilityAddTraits(tint == color ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    /// Why Save is off, once the person has typed something: one line under the fields.
    private var missing: String? {
        guard draft == nil, edited else { return nil }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter a shortcut name." }
        return kind == .link ? "Enter a link with a scheme, such as spotify:// or https://." : "Enter the name of the shortcut to run."
    }

    /// Something was typed or picked, so a hint about a missing field helps instead of nagging an empty form.
    private var edited: Bool {
        !(name.isEmpty && link.isEmpty && shortcutName.isEmpty) || original != nil
    }

    /// The shortcut as entered, or nil while the name or the target is missing or the link is not a link.
    private var draft: AppShortcut? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let target: AppShortcut.Target
        switch kind {
        case .link:
            let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard AppShortcut.link(link) != nil else { return nil }
            target = .url(link)
        case .shortcutsApp:
            let runs = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !runs.isEmpty else { return nil }
            target = .shortcut(runs)
        }
        var shortcut = AppShortcut(id: original?.id ?? AppShortcut.makeID(name: name, existing: existingIDs), name: name,
                                   icon: AppShortcut.validIcon(icon) ?? AppShortcut.defaultIcon, tint: tint, target: target,
                                   catalogID: kind == .link ? catalogID : nil)
        shortcut.usesOwnIcon = showsAppIcon ? nil : true
        shortcut.appStoreID = appStoreID
        return shortcut
    }

    private static func toggleTitle(_ artwork: Artwork) -> String {
        if case .website = artwork { "Website icon" } else { "App Store icon" }
    }

    /// The App Store or website icon the shortcut can switch back to.
    private var knownArtwork: Artwork? {
        var shortcut = draft
        shortcut?.usesOwnIcon = nil
        return shortcut?.artwork
    }

    private func pick(_ entry: ShortcutCatalogEntry) {
        catalogID = entry.id
        name = entry.name
        icon = entry.symbol
        tint = entry.tint
        showsAppIcon = true
        kind = .link
        link = entry.url
    }

    /// Whether the app is installed: `canOpenURL` answers for the catalog's schemes (`LSApplicationQueriesSchemes`).
    private func status(of entry: ShortcutCatalogEntry) -> String {
        let installed = URL(string: entry.url).map { UIApplication.shared.canOpenURL($0) } ?? false
        var text = installed ? "Installed" : "Not installed"
        if !entry.verified {
            text += " · link not confirmed"
        }
        return text
    }
}

/// Searches the App Store for what the person types and lets them pick the app whose icon the shortcut shows.
struct AppIconSearch: View {
    @State var query: String
    let search: @MainActor (String) async throws -> [AppStoreIcon.App]
    /// The chosen app, or nil for no App Store icon.
    let choose: (AppStoreIcon.App?) -> Void
    @State private var results: [AppStoreIcon.App]?
    @State private var failure: String?
    @State private var searching = false
    /// The query the shown results belong to.
    @State private var searched: String?
    @State private var running: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("App name", text: $query)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit(run)
                }
                Section {
                    if searching {
                        Label { Text("Searching App Store …") } icon: { ProgressView() }
                            .foregroundStyle(.secondary)
                    } else if let failure {
                        Text(failure)
                            .foregroundStyle(.secondary)
                        Button("Retry", systemImage: "arrow.clockwise", action: run)
                    } else if results?.isEmpty == true, let searched {
                        Text("No apps found for “\(searched)”.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(results ?? [], id: \.trackId) { app in
                        Button {
                            choose(app)
                            dismiss()
                        } label: {
                            AppStoreResultRow(app: app)
                        }
                        .foregroundStyle(.primary)
                    }
                } footer: {
                    Text("Searches the App Store for the name above. Pick the app whose icon this shortcut shows.")
                }
                Section {
                    Button("No App Icon", role: .destructive) {
                        choose(nil)
                        dismiss()
                    }
                }
            }
            .navigationTitle("App Store Icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear(perform: run)
            .onDisappear { running?.cancel() }
        }
    }

    /// Searches for the query as it is now; a newer search cancels this one, and its results never arrive late.
    private func run() {
        running?.cancel()
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        // Old results go away so they can't be picked for the new query.
        results = nil
        failure = nil
        searching = true
        running = Task {
            let outcome: Result<[AppStoreIcon.App], any Error>
            do {
                outcome = .success(try await search(query))
            } catch {
                outcome = .failure(error)
            }
            guard !Task.isCancelled else { return }
            searching = false
            switch outcome {
            case .success(let apps):
                results = apps
                searched = query
            case .failure(let error):
                failure = error.localizedDescription
            }
        }
    }
}

/// One App Store result: the letter the chat asks for, the app's icon, its name and who makes it.
struct AppStoreResultRow: View {
    var letter: String?
    let app: AppStoreIcon.App

    var body: some View {
        HStack(spacing: 10) {
            if let letter {
                Text(letter)
                    .font(.headline.monospaced())
                    .frame(width: 18)
            }
            AsyncImage(url: app.thumbnailURL) { image in
                image.resizable()
            } placeholder: {
                Color.secondary.opacity(0.2)
            }
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let developer = app.developer {
                    Text(developer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
