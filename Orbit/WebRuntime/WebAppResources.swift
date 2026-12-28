import Foundation

struct WebAppResources: Equatable, Sendable {
    var host: String
    var web: MiniAppWeb?
    var files: [String: OrbitPackage.PublicFile]

    static func resolve(_ app: MiniAppManifest, store: OrbitAppStore) -> WebAppResources {
        if let installed = store.current(app.id) {
            return WebAppResources(host: app.id, web: installed.manifest.web, files: installed.publicFiles)
        }
        return WebAppResources(host: app.id, web: app.web, files: [:])
    }

    struct Response: Equatable, Sendable {
        var status: Int
        var headers: [String: String]
        var body: Data
    }

    /// `document` is a navigation of the page: an address without a file shows the app's page, so it can read its own links.
    func respond(method: String?, url: URL?, document: Bool = false) -> Response {
        guard method == "GET", let file = document ? self.document(for: url) : file(for: url) else {
            return Response(status: 404, headers: ["Content-Type": "text/plain; charset=utf-8", "Content-Length": "0",
                                                   "Cache-Control": "no-store"], body: Data())
        }
        return Response(status: 200, headers: ["Content-Type": file.mimeType, "Content-Length": String(file.data.count),
                                               "Cache-Control": "no-cache", "X-Content-Type-Options": "nosniff"], body: file.data)
    }

    private func document(for url: URL?) -> OrbitPackage.PublicFile? {
        guard let url, url.scheme == WebAppDocument.scheme, url.host() == host, var page = web else { return nil }
        if let file = file(for: url) {
            guard file.mimeType.hasPrefix("text/html") else { return file }
            page.html = String(decoding: file.data, as: UTF8.self)
        }
        return OrbitPackage.PublicFile(data: Data(WebAppDocument.prepare(page).utf8), mimeType: "text/html; charset=utf-8")
    }

    private func file(for url: URL?) -> OrbitPackage.PublicFile? {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == WebAppDocument.scheme, components.percentEncodedHost == host, components.port == nil,
              components.user == nil, components.password == nil else { return nil }
        let encoded = components.percentEncodedPath
        guard !encoded.lowercased().contains("%2f"), !encoded.lowercased().contains("%5c"),
              let path = encoded.removingPercentEncoding, path.hasPrefix("/") else { return nil }
        return files[path]
    }
}
