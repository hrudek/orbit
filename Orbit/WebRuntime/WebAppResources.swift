import Foundation

/// What one web view serves on `orbit-app://<orbitID>/`: the page and public files of the deployment it loaded. A
/// view keeps its value until it loads again, so an update installed while it is open does not change its files.
struct WebAppResources: Equatable, Sendable {
    var host: String
    /// The installed deployment, nil for an app without a package.
    var deploymentID: String?
    var web: MiniAppWeb?
    /// Served path (`/app.js`) → bytes and type.
    var files: [String: OrbitPackage.PublicFile]

    /// The live deployment of the app when one is installed, otherwise the app's own page and no files.
    static func resolve(_ app: MiniAppManifest, store: OrbitAppStore) -> WebAppResources {
        if let installed = store.current(app.id) {
            return WebAppResources(host: app.id, deploymentID: installed.install.deploymentID, web: installed.manifest.web,
                                   files: installed.publicFiles)
        }
        return WebAppResources(host: app.id, deploymentID: nil, web: app.web, files: [:])
    }

    struct Response: Equatable, Sendable {
        var status: Int
        var headers: [String: String]
        var body: Data
    }

    /// GET of exactly a served path on exactly this app's origin; 404 for anything else.
    func respond(method: String?, url: URL?) -> Response {
        guard method == "GET", let file = file(for: url) else {
            return Response(status: 404, headers: ["Content-Type": "text/plain; charset=utf-8", "Content-Length": "0",
                                                   "Cache-Control": "no-store"], body: Data())
        }
        return Response(status: 200, headers: ["Content-Type": file.mimeType, "Content-Length": String(file.data.count),
                                               "Cache-Control": "no-cache", "X-Content-Type-Options": "nosniff"], body: file.data)
    }

    private func file(for url: URL?) -> OrbitPackage.PublicFile? {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == WebAppDocument.scheme, components.percentEncodedHost == host, components.port == nil,
              components.user == nil, components.password == nil else { return nil }
        let encoded = components.percentEncodedPath
        // A `%2F` or `%5C` would decode into a separator the package path never had.
        guard !encoded.lowercased().contains("%2f"), !encoded.lowercased().contains("%5c"),
              let path = encoded.removingPercentEncoding, path.hasPrefix("/") else { return nil }
        return files[path]
    }
}
