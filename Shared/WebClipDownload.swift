import Foundation

struct WebClipDownload {
    let path = "/\(UUID().uuidString).mobileconfig"
    private var profile: Data?

    init(profile: Data) {
        self.profile = profile
    }

    @MainActor
    func open(port: UInt16, using openURL: (URL) async -> Bool) async -> Bool {
        for scheme in ["x-safari-http", "http"] {
            if let url = URL(string: "\(scheme)://127.0.0.1:\(port)\(path)"), await openURL(url) { return true }
        }
        return false
    }

    mutating func response(to request: Data) -> Data? {
        guard let profile,
              let end = request.range(of: Data("\r\n".utf8))?.lowerBound else { return nil }
        let line = String(decoding: request[..<end], as: UTF8.self)
        guard line == "GET \(path) HTTP/1.1" || line == "GET \(path) HTTP/1.0" else { return nil }
        self.profile = nil
        let headers = [
            "HTTP/1.1 200 OK",
            "Content-Type: application/x-apple-aspen-config",
            "Content-Length: \(profile.count)",
            "Cache-Control: no-store",
            "Connection: close",
        ]
        return Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8) + profile
    }
}
