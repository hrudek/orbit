import Foundation

/// An Orbit app as an Executor app's source (docs/plans/executor-native-apps.md, "Package"):
/// `orbit.json` carries the manifest without `id` and `web.html`, `ui/index.html` the page,
/// `ui/public/**` the files the page loads, `index.ts` and `package.json` the Executor app around it.
enum OrbitPackage {
    static let slugPrefix = "orbit-"
    static let formatVersion = 1
    static let orbitJSONPath = "orbit.json"
    static let htmlPath = "ui/index.html"
    static let publicPrefix = "ui/public/"
    static let indexPath = "index.ts"
    static let packageJSONPath = "package.json"
    static let maxFiles = 200
    static let maxPublicBytes = 4 * 1024 * 1024
    static let defaultIndex = "import { defineApp } from \"apps\";\n\nexport default defineApp({}, {});\n"

    enum Rejection: Error, Equatable, CustomStringConvertible {
        case missingOrbitJSON
        case unreadableOrbitJSON(String)
        case unsupportedFormatVersion(Int)
        case unknownField(String)
        /// `package.build` or `package.publishID` is not a full UUID.
        case notAUUID(String)
        case manifestHasID
        case manifestHasHTML
        case htmlWithoutWeb
        case webWithoutHTML
        case htmlTooLarge(Int)
        /// A Git object without bytes, a base64 entry, or text containing NUL.
        case binaryEntry(String)
        case tooManyFiles(Int)
        case publicFilesTooLarge(Int)
        case invalidPath(String)
        case duplicatePath(String)
        case invalidManifest(String)
        case invalidAppID(String)

        var description: String {
            switch self {
            case .missingOrbitJSON: "The package has no orbit.json."
            case .unreadableOrbitJSON(let detail): "orbit.json is unreadable: \(detail)"
            case .unsupportedFormatVersion(let version): "Unsupported package formatVersion \(version)."
            case .unknownField(let field): "orbit.json has the unknown field \"\(field)\"."
            case .notAUUID(let field): "orbit.json's \(field) must be a full UUID."
            case .manifestHasID: "orbit.json's manifest must not contain id."
            case .manifestHasHTML: "orbit.json's manifest must not contain web.html; the page is ui/index.html."
            case .htmlWithoutWeb: "ui/index.html exists but the manifest has no web."
            case .webWithoutHTML: "The manifest has web but the package has no ui/index.html."
            case .htmlTooLarge(let bytes): "ui/index.html has \(bytes) bytes, more than \(MiniAppWeb.maxHTMLBytes)."
            case .binaryEntry(let path): "\(path) is not a text file."
            case .tooManyFiles(let count): "The package has \(count) files, more than \(OrbitPackage.maxFiles)."
            case .publicFilesTooLarge(let bytes): "ui/public has \(bytes) bytes, more than \(OrbitPackage.maxPublicBytes)."
            case .invalidPath(let path): "Invalid path \"\(path)\"."
            case .duplicatePath(let path): "\"\(path)\" appears twice (ignoring case)."
            case .invalidManifest(let issue): "Invalid manifest: \(issue)"
            case .invalidAppID(let id): "\"\(id)\" is not an Executor app id."
            }
        }
    }

    /// `orbit.json`'s `package` object.
    struct Metadata: Equatable, Sendable {
        var formatVersion = OrbitPackage.formatVersion
        /// The full T3 build UUID of the build that made it.
        var build: String?
        /// Lets a publish find the app it created when the create response was lost.
        var publishID: String?
    }

    struct PublicFile: Equatable, Sendable {
        var data: Data
        var mimeType: String
    }

    struct Assembled: Equatable, Sendable {
        var manifest: MiniAppManifest
        var metadata: Metadata
        /// Served path (`/app.js` for `ui/public/app.js`) → bytes and type.
        var publicFiles: [String: PublicFile]
    }

    // MARK: Identity

    static func isOrbitSlug(_ slug: String) -> Bool {
        slug.hasPrefix(slugPrefix)
    }

    /// `app_fec556c2-…` → `fec556c2-…`, lowercased; nil for anything else.
    static func orbitID(executorAppID: String) -> String? {
        guard executorAppID.hasPrefix("app_") else { return nil }
        let uuid = String(executorAppID.dropFirst(4)).lowercased()
        guard UUID(uuidString: uuid) != nil, MiniAppValidator.isValidID(uuid) else { return nil }
        return uuid
    }

    // MARK: Paths

    /// Relative, `/`-separated, NFC, without `.`, `..` or empty segments, backslashes or `%`;
    /// unique ignoring case. Throws for the first offending path.
    static func validatePaths(_ paths: [String]) throws {
        var seen = Set<String>()
        for path in paths {
            guard isValidPath(path) else { throw Rejection.invalidPath(path) }
            guard seen.insert(folded(path)).inserted else {
                throw Rejection.duplicatePath(path)
            }
        }
    }

    /// The duplicate key, the same as integrations/executor-orbit/package.ts: NFC, lowercase, ß → ss, ς → σ.
    static func folded(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ς", with: "σ")
    }

    static func isValidPath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.contains("\\"), !path.contains("%"),
              // String equality ignores normalization; compare the scalars.
              path.unicodeScalars.elementsEqual(path.precomposedStringWithCanonicalMapping.unicodeScalars),
              !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return false }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { $0 != "" && $0 != "." && $0 != ".." }
    }

    /// The path a `ui/public/` file is served at, or nil for files that are not served.
    static func servedPath(_ path: String) -> String? {
        path.hasPrefix(publicPrefix) ? "/" + path.dropFirst(publicPrefix.count) : nil
    }

    // MARK: Assembly

    /// Files → manifest (with `id` and `web.html`) and public map. Checks everything before returning.
    static func assemble(_ files: [ExecutorSourceFile], id: String) throws -> Assembled {
        guard files.count <= maxFiles else { throw Rejection.tooManyFiles(files.count) }
        try validatePaths(files.map(\.path))
        var texts: [String: String] = [:]
        var publicFiles: [String: PublicFile] = [:]
        var publicBytes = 0
        for file in files {
            let text = try Self.text(of: file)
            texts[file.path] = text
            if let served = servedPath(file.path) {
                let data = Data(text.utf8)
                publicBytes += data.count
                publicFiles[served] = PublicFile(data: data, mimeType: mimeType(for: file.path))
            }
        }
        guard publicBytes <= maxPublicBytes else { throw Rejection.publicFilesTooLarge(publicBytes) }

        guard let orbitText = texts[orbitJSONPath] else { throw Rejection.missingOrbitJSON }
        let orbit: JSONValue
        do { orbit = try JSONValue.decode(Data(orbitText.utf8)) } catch {
            throw Rejection.unreadableOrbitJSON("not JSON")
        }
        let metadata = try Self.metadata(orbit["package"])
        if let unknown = orbit.object?.keys.sorted().first(where: { $0 != "package" && $0 != "manifest" }) {
            throw Rejection.unknownField(unknown)
        }
        guard var manifest = orbit["manifest"]?.object else { throw Rejection.unreadableOrbitJSON("no manifest object") }
        guard manifest["id"] == nil else { throw Rejection.manifestHasID }
        let html = texts[htmlPath]
        if var web = manifest["web"]?.object {
            guard web["html"] == nil else { throw Rejection.manifestHasHTML }
            guard let html else { throw Rejection.webWithoutHTML }
            let bytes = html.utf8.count
            guard bytes <= MiniAppWeb.maxHTMLBytes else { throw Rejection.htmlTooLarge(bytes) }
            web["html"] = .string(html)
            manifest["web"] = .object(web)
        } else if html != nil {
            throw Rejection.htmlWithoutWeb
        }
        manifest["id"] = .string(id)

        let decoded: MiniAppManifest
        do {
            decoded = try MiniAppManifest.decode(try JSONValue.object(manifest).encoded())
        } catch {
            throw Rejection.invalidManifest(String(describing: error))
        }
        if let issue = MiniAppValidator.issues(in: decoded).first { throw Rejection.invalidManifest(issue.description) }
        return Assembled(manifest: decoded, metadata: metadata, publicFiles: publicFiles)
    }

    private static func text(of file: ExecutorSourceFile) throws -> String {
        guard case .text(_, let content) = file, !content.contains("\u{0}") else { throw Rejection.binaryEntry(file.path) }
        return content
    }

    private static func metadata(_ json: JSONValue?) throws -> Metadata {
        guard let json, json.object != nil else { throw Rejection.unreadableOrbitJSON("no package object") }
        guard let version = json["formatVersion"]?.int else { throw Rejection.unreadableOrbitJSON("no package.formatVersion") }
        guard version == formatVersion else { throw Rejection.unsupportedFormatVersion(version) }
        if let unknown = json.object?.keys.sorted().first(where: { !["formatVersion", "build", "publishID"].contains($0) }) {
            throw Rejection.unknownField("package.\(unknown)")
        }
        func uuid(_ key: String) throws -> String? {
            guard let value = json[key] else { return nil }
            guard let text = value.string, UUID(uuidString: text) != nil else { throw Rejection.notAUUID("package.\(key)") }
            return text
        }
        return Metadata(formatVersion: version, build: try uuid("build"), publishID: try uuid("publishID"))
    }


    // MARK: Split

    /// Manifest + other files → the package's files. `extraFiles` keep their content; an `index.ts` or `package.json`
    /// among them replaces the generated one, an `orbit.json` or `ui/index.html` among them is replaced.
    static func split(_ manifest: MiniAppManifest, metadata: Metadata = Metadata(), packageName: String,
                      frameworkVersion: String, extraFiles: [ExecutorSourceFile] = []) throws -> [ExecutorSourceFile] {
        guard var object = try JSONValue.decode(manifest.encoded()).object else {
            throw Rejection.invalidManifest("not an object")
        }
        object["id"] = nil
        if var web = object["web"]?.object {
            web["html"] = nil
            object["web"] = .object(web)
        }
        var package: [String: JSONValue] = ["formatVersion": .int(metadata.formatVersion)]
        if let build = metadata.build { package["build"] = .string(build) }
        if let publishID = metadata.publishID { package["publishID"] = .string(publishID) }
        let orbit: JSONValue = ["package": .object(package), "manifest": .object(object)]
        let packageJSON: JSONValue = [
            "name": .string(packageName), "private": true, "type": "module",
            "dependencies": ["apps": .string(frameworkVersion)],
        ]

        var files: [ExecutorSourceFile] = [
            .text(path: indexPath, content: defaultIndex),
            .text(path: packageJSONPath, content: String(decoding: try packageJSON.encoded(pretty: true), as: UTF8.self) + "\n"),
            .text(path: orbitJSONPath, content: String(decoding: try orbit.encoded(pretty: true), as: UTF8.self) + "\n"),
        ]
        if let web = manifest.web { files.append(.text(path: htmlPath, content: web.html)) }
        for extra in extraFiles where extra.path != orbitJSONPath && extra.path != htmlPath {
            files.removeAll { $0.path == extra.path }
            files.append(extra)
        }
        guard files.count <= maxFiles else { throw Rejection.tooManyFiles(files.count) }
        try validatePaths(files.map(\.path))
        return files
    }

    // MARK: MIME types

    static func mimeType(for path: String) -> String {
        let ext = path.split(separator: "/").last.flatMap { name in name.contains(".") ? name.split(separator: ".").last : nil }
        switch ext.map({ $0.lowercased() }) {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "map": return "application/json; charset=utf-8"
        case "webmanifest": return "application/manifest+json; charset=utf-8"
        case "svg": return "image/svg+xml; charset=utf-8"
        case "xml": return "application/xml; charset=utf-8"
        case "csv": return "text/csv; charset=utf-8"
        case "md": return "text/markdown; charset=utf-8"
        default: return "text/plain; charset=utf-8"
        }
    }

    // MARK: Vendoring

    /// External libraries of a page to download into `ui/public/vendor/` so it boots offline.
    struct VendoringPlan: Equatable, Sendable {
        struct Download: Equatable, Sendable {
            var url: URL
            /// The package path, `ui/public/vendor/<hash>.<ext>`.
            var path: String
        }

        /// The page with each planned URL replaced by `/vendor/<hash>.<ext>`.
        var html: String
        var downloads: [Download]
    }

    /// Finds `https` `<script src>` and `<link rel=stylesheet href>` and rewrites them; downloads nothing.
    static func planVendoring(html: String) -> VendoringPlan {
        let tags = try! NSRegularExpression(pattern: #"<(script|link)\b[^>]*>"#, options: [.caseInsensitive])
        let attributes = try! NSRegularExpression(
            pattern: #"([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#)
        let source = html as NSString
        var replacements: [(range: NSRange, value: String)] = []
        var downloads: [VendoringPlan.Download] = []

        for tag in tags.matches(in: html, range: NSRange(location: 0, length: source.length)) {
            let isScript = source.substring(with: tag.range(at: 1)).lowercased() == "script"
            var values: [String: (value: String, range: NSRange)] = [:]
            for attribute in attributes.matches(in: html, range: tag.range) {
                let name = source.substring(with: attribute.range(at: 1)).lowercased()
                guard values[name] == nil, let range = (2...4).map({ attribute.range(at: $0) }).first(where: { $0.location != NSNotFound })
                else { continue }
                values[name] = (source.substring(with: range), range)
            }
            let urlAttribute = isScript ? "src" : "href"
            if !isScript {
                let rel = values["rel"]?.value.lowercased().split(whereSeparator: \.isWhitespace) ?? []
                guard rel.contains("stylesheet") else { continue }
            }
            guard let found = values[urlAttribute] else { continue }
            let text = found.value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "&amp;", with: "&")
            guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.host != nil else { continue }
            let name = "vendor/\(fnv1a(url.absoluteString)).\(isScript ? "js" : "css")"
            if !downloads.contains(where: { $0.url == url }) {
                downloads.append(.init(url: url, path: publicPrefix + name))
            }
            replacements.append((found.range, "/" + name))
        }

        let rewritten = NSMutableString(string: html)
        for replacement in replacements.reversed() {
            rewritten.replaceCharacters(in: replacement.range, with: replacement.value)
        }
        return VendoringPlan(html: rewritten as String, downloads: downloads)
    }

    private static func fnv1a(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
