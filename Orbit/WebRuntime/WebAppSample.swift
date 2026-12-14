import Foundation

/// The bundled Agenda web app (`docs/examples/agenda.miniapp.json`), installed once so the web runtime can be
/// tried on the phone. Deleting it keeps it deleted (until a newer sample ships with a new key).
enum WebAppSample {
    static let installedKey = "webAppSample.agenda.v2.installed"

    static func installIfNeeded(store: MiniAppStore, defaults: UserDefaults = .standard, bundle: Bundle = .main) {
        guard !defaults.bool(forKey: installedKey),
              let url = bundle.url(forResource: "agenda.miniapp", withExtension: "json"),
              let data = try? Data(contentsOf: url), install(data, store: store) else { return }
        defaults.set(true, forKey: installedKey)
    }

    /// Saves the sample unless an app with its id and at least its version exists (an older sample is replaced);
    /// true when the store has it afterwards.
    static func install(_ data: Data, store: MiniAppStore) -> Bool {
        guard let manifest = try? MiniAppManifest.decode(data) else { return false }
        if let existing = store.manifest(id: manifest.id), existing.version >= manifest.version { return true }
        return (try? store.save(manifest)) != nil
    }
}
