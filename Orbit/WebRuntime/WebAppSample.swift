import Foundation

/// The bundled Agenda web app (`docs/examples/agenda.miniapp.json`), installed so the web runtime can be tried on
/// the phone. Each bundled version installs once: deleting it keeps it deleted until a newer version ships.
enum WebAppSample {
    static let installedVersionKey = "webAppSample.agenda.installedVersion"
    /// Set by builds that shipped version 2 of the sample.
    static let legacyInstalledKey = "webAppSample.agenda.v2.installed"

    static func installIfNeeded(store: MiniAppStore, defaults: UserDefaults = .standard, bundle: Bundle = .main) {
        guard let url = bundle.url(forResource: "agenda.miniapp", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return }
        installIfNeeded(data, store: store, defaults: defaults)
    }

    static func installIfNeeded(_ data: Data, store: MiniAppStore, defaults: UserDefaults) {
        guard let manifest = try? MiniAppManifest.decode(data) else { return }
        let installed = max(defaults.integer(forKey: installedVersionKey), defaults.bool(forKey: legacyInstalledKey) ? 2 : 0)
        guard manifest.version > installed, install(data, store: store) else { return }
        defaults.set(manifest.version, forKey: installedVersionKey)
    }

    /// Saves the sample unless an app with its id and at least its version exists (an older sample is replaced);
    /// true when the store has it afterwards.
    static func install(_ data: Data, store: MiniAppStore) -> Bool {
        guard let manifest = try? MiniAppManifest.decode(data) else { return false }
        if let existing = store.manifest(id: manifest.id), existing.version >= manifest.version { return true }
        return (try? store.save(manifest)) != nil
    }
}
