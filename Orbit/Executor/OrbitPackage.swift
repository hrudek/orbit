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
        /// Text containing NUL.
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

    /// Relative and ASCII: `/`-separated segments of `[A-Za-z0-9._-]`, none `.` or `..`; unique ignoring ASCII case.
    /// Throws for the first offending path.
    static func validatePaths(_ paths: [String]) throws {
        var seen = Set<String>()
        for path in paths {
            guard isValidPath(path) else { throw Rejection.invalidPath(path) }
            guard seen.insert(path.lowercased()).inserted else { throw Rejection.duplicatePath(path) }
        }
    }

    static func isValidPath(_ path: String) -> Bool {
        path.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).allSatisfy { segment in
            !segment.isEmpty && !segment.elementsEqual(".".utf8) && !segment.elementsEqual("..".utf8)
                && segment.allSatisfy { byte in
                    switch byte {
                    case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                         UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "-"): true
                    default: false
                    }
                }
        }
    }

    /// The path a `ui/public/` file is served at, or nil for files that are not served.
    static func servedPath(_ path: String) -> String? {
        path.hasPrefix(publicPrefix) ? "/" + path.dropFirst(publicPrefix.count) : nil
    }

    // MARK: Assembly

    /// Files → manifest (with `id` and `web.html`) and public map. Checks everything before returning.
    static func assemble(_ files: [ExecutorSourceFile], id: String) throws -> Assembled {
        let publicFiles = try checkFiles(files)
        let texts = Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0.content) })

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

        // Decoding stays as lenient as MiniAppManifest's (unknown fields, colors); the server's validate is strict.
        let decoded: MiniAppManifest
        do {
            decoded = try MiniAppManifest.decode(try JSONValue.object(manifest).encoded())
        } catch {
            throw Rejection.invalidManifest(String(describing: error))
        }
        if let issue = MiniAppValidator.issues(in: decoded).first { throw Rejection.invalidManifest(issue.description) }
        return Assembled(manifest: decoded, metadata: metadata, publicFiles: publicFiles)
    }

    /// File count, paths, text only and public size: the checks assembly and split share. Returns the public map.
    private static func checkFiles(_ files: [ExecutorSourceFile]) throws -> [String: PublicFile] {
        guard files.count <= maxFiles else { throw Rejection.tooManyFiles(files.count) }
        try validatePaths(files.map(\.path))
        var publicFiles: [String: PublicFile] = [:]
        var publicBytes = 0
        for file in files {
            guard !file.content.contains("\u{0}") else { throw Rejection.binaryEntry(file.path) }
            if let served = servedPath(file.path) {
                let data = Data(file.content.utf8)
                publicBytes += data.count
                publicFiles[served] = PublicFile(data: data, mimeType: mimeType(for: file.path))
            }
        }
        guard publicBytes <= maxPublicBytes else { throw Rejection.publicFilesTooLarge(publicBytes) }
        return publicFiles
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

    /// Manifest + other files → the package's files, checked like an assembled package. An `index.ts` or `package.json`
    /// in `extraFiles` replaces the generated one (an app with its own server tools); `orbit.json`, `ui/index.html`
    /// or a path twice in `extraFiles` throws.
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
        try validatePaths(extraFiles.map(\.path))
        for extra in extraFiles {
            guard extra.path.lowercased() != orbitJSONPath, extra.path.lowercased() != htmlPath else {
                throw Rejection.duplicatePath(extra.path)
            }
            files.removeAll { $0.path == extra.path }
            files.append(extra)
        }
        _ = try checkFiles(files)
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

    /// Rewrites quoted `https` URLs of `<script src>` and `<link rel=stylesheet href>` tags; downloads nothing.
    /// Comments, `<script>` bodies and unquoted URLs stay as they are. One download per URL and kind.
    static func planVendoring(html: String) -> VendoringPlan {
        let bytes = Array(html.utf8)
        var replacements: [(range: Range<Int>, value: String)] = []
        var downloads: [VendoringPlan.Download] = []
        var index = 0
        while index < bytes.count {
            if bytes.starts(at: index, with: "<!--") {
                index = bytes.firstIndex(of: "-->", from: index + 4).map { $0 + 3 } ?? bytes.count
                continue
            }
            guard bytes[index] == UInt8(ascii: "<"), let tag = Tag(bytes, at: index) else {
                index += 1
                continue
            }
            index = tag.end
            let isScript = tag.name == "script"
            if rawTextElements.contains(tag.name) {
                index = bytes.closingTag(tag.name, from: index) ?? bytes.count
            }
            let urlAttribute: String
            if isScript {
                urlAttribute = "src"
            } else if tag.name == "link",
                      tag.attributes["rel"]?.value.lowercased().split(whereSeparator: \.isWhitespace).contains("stylesheet") == true {
                urlAttribute = "href"
            } else {
                continue
            }
            guard let attribute = tag.attributes[urlAttribute], attribute.quoted else { continue }
            let text = attribute.value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "&amp;", with: "&")
            guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.host != nil else { continue }
            let name = "vendor/\(fnv1a(url.absoluteString)).\(isScript ? "js" : "css")"
            if !downloads.contains(where: { $0.path == publicPrefix + name }) {
                downloads.append(.init(url: url, path: publicPrefix + name))
            }
            replacements.append((attribute.range, "/" + name))
        }

        var rewritten = bytes
        for replacement in replacements.reversed() {
            rewritten.replaceSubrange(replacement.range, with: Array(replacement.value.utf8))
        }
        return VendoringPlan(html: String(decoding: rewritten, as: UTF8.self), downloads: downloads)
    }

    /// Elements whose body is text, not markup: nothing inside them is rewritten.
    private static let rawTextElements: Set<String> = ["script", "style", "textarea", "title", "noscript"]

    /// An HTML start tag: lowercased name, attributes (value ranges exclude the quotes), and the index after `>`.
    private struct Tag {
        struct Attribute {
            var value: String
            var range: Range<Int>
            var quoted: Bool
        }

        var name: String
        var attributes: [String: Attribute] = [:]
        var end: Int

        init?(_ bytes: [UInt8], at start: Int) {
            func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }
            func isNameByte(_ byte: UInt8) -> Bool {
                !isSpace(byte) && byte != UInt8(ascii: ">") && byte != UInt8(ascii: "/") && byte != UInt8(ascii: "=")
            }
            var index = start + 1
            guard index < bytes.count, (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(bytes[index] | 0x20) else { return nil }
            let nameStart = index
            while index < bytes.count, isNameByte(bytes[index]) { index += 1 }
            name = String(decoding: bytes[nameStart..<index], as: UTF8.self).lowercased()
            while index < bytes.count {
                let byte = bytes[index]
                if isSpace(byte) || byte == UInt8(ascii: "/") {
                    index += 1
                } else if byte == UInt8(ascii: ">") {
                    end = index + 1
                    return
                } else {
                    let keyStart = index
                    while index < bytes.count, isNameByte(bytes[index]) { index += 1 }
                    let key = String(decoding: bytes[keyStart..<index], as: UTF8.self).lowercased()
                    while index < bytes.count, isSpace(bytes[index]) { index += 1 }
                    guard index < bytes.count, bytes[index] == UInt8(ascii: "=") else { continue }
                    index += 1
                    while index < bytes.count, isSpace(bytes[index]) { index += 1 }
                    guard index < bytes.count else { break }
                    let quote = bytes[index]
                    let range: Range<Int>
                    if quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") {
                        let valueStart = index + 1
                        guard let close = bytes[valueStart...].firstIndex(of: quote) else { return nil }
                        range = valueStart..<close
                        index = close + 1
                    } else {
                        let valueStart = index
                        while index < bytes.count, !isSpace(bytes[index]), bytes[index] != UInt8(ascii: ">") { index += 1 }
                        range = valueStart..<index
                    }
                    if attributes[key] == nil {
                        attributes[key] = Attribute(value: String(decoding: bytes[range], as: UTF8.self), range: range,
                                                    quoted: quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'"))
                    }
                }
            }
            return nil
        }
    }

    private static func fnv1a(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}

private extension Array where Element == UInt8 {
    func starts(at index: Int, with text: String, ignoringCase: Bool = false) -> Bool {
        let needle = Array(text.utf8)
        guard index + needle.count <= count else { return false }
        return zip(self[index..<index + needle.count], needle).allSatisfy { ignoringCase ? $0 | 0x20 == $1 | 0x20 : $0 == $1 }
    }

    /// The index of `</name` followed by `>`, whitespace, `/` or the end, ignoring case.
    func closingTag(_ name: String, from start: Int) -> Int? {
        var index = start
        while let found = firstIndex(of: "</" + name, from: index, ignoringCase: true) {
            let after = found + 2 + name.utf8.count
            if after == count || [UInt8(ascii: ">"), UInt8(ascii: "/"), 0x20, 0x09, 0x0A, 0x0C, 0x0D].contains(self[after]) {
                return found
            }
            index = found + 1
        }
        return nil
    }

    func firstIndex(of text: String, from start: Int, ignoringCase: Bool = false) -> Int? {
        (start..<Swift.max(start, count)).first { starts(at: $0, with: text, ignoringCase: ignoringCase) }
    }
}
