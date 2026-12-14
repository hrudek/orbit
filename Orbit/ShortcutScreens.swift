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
    let save: (AppShortcut) -> Void
    @State private var name: String
    @State private var icon: String
    @State private var tint: MiniAppColor
    @State private var kind: Kind
    @State private var link: String
    @State private var shortcutName: String
    @State private var catalogID: String?
    @State private var showsAppIcon: Bool
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    static let colors: [MiniAppColor] = [MiniAppColor.Name.blue, .indigo, .purple, .pink, .red, .orange, .yellow, .green, .mint,
                                         .teal, .cyan, .brown, .gray].map(MiniAppColor.named)

    init(original: AppShortcut?, existingIDs: Set<String>, save: @escaping (AppShortcut) -> Void) {
        self.original = original
        self.existingIDs = existingIDs
        self.save = save
        _name = State(initialValue: original?.name ?? "")
        _icon = State(initialValue: original?.icon ?? AppShortcut.defaultIcon)
        _tint = State(initialValue: original?.tint ?? .named(.blue))
        _catalogID = State(initialValue: original?.catalogID)
        _showsAppIcon = State(initialValue: original?.showsAppIcon ?? true)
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
                    Button("Save") {
                        guard let draft else { return }
                        save(draft)
                        dismiss()
                    }
                    .disabled(draft == nil)
                }
            }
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
                                     appIconID: entry.appStoreID)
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
                             size: 44, appIconID: draft?.appIconID)
                TextField("Name", text: $name)
            }
            if appStoreIconKnown {
                Toggle("App Store icon", isOn: $showsAppIcon)
            }
            TextField("SF Symbol or emoji", text: $icon)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: icon) { _, new in
                    let picked = catalogID.flatMap(ShortcutCatalog.entry(id:))?.symbol
                    if AppShortcut.validIcon(new) != nil, new != original?.icon, new != picked { showsAppIcon = false }
                }
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(Self.colors, id: \.self) { color in
                        Button { tint = color } label: {
                            Circle()
                                .fill(color.color(tint: .accentColor).gradient)
                                .frame(width: 30, height: 30)
                                .overlay {
                                    if tint == color {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.string)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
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
        if original?.name == name, original?.target == target {
            shortcut.appStoreID = original?.appStoreID
        }
        shortcut.usesOwnIcon = showsAppIcon ? nil : true
        return shortcut
    }

    /// The shortcut has an App Store icon to switch back to.
    private var appStoreIconKnown: Bool {
        var shortcut = draft
        shortcut?.usesOwnIcon = nil
        return shortcut?.appIconID != nil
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
