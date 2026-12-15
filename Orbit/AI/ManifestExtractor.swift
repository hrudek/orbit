import Foundation

/// Reads a manifest out of a model reply: plain JSON, JSON in a Markdown fence, JSON between prose,
/// or wrapped as `{"manifest": {…}}`.
enum ManifestExtractor {
    enum Failure: Error, Equatable {
        case noJSON
        case notAManifest(String)

        var issue: String {
            switch self {
            case .noJSON: "The reply contained no JSON object. Reply with the manifest as one JSON object."
            case .notAManifest(let reason): "The JSON is not a readable manifest: \(reason)"
            }
        }
    }

    static func manifest(from text: String) -> Result<MiniAppManifest, Failure> {
        guard let object = jsonObject(in: text) else { return .failure(.noJSON) }
        var value = object
        if value["formatVersion"] == nil, let inner = value["manifest"], case .object = inner {
            value = inner
        }
        do {
            return .success(try MiniAppManifest.decode(value.encoded()))
        } catch {
            return .failure(.notAManifest(describe(error)))
        }
    }

    /// A `{"missingData": {"data", "reason", "suggestedKey"}}` reply: the request needs data no key provides.
    static func missingData(from text: String) -> MissingData? {
        guard let object = jsonObject(in: text)?["missingData"], let data = object["data"]?.string,
              !data.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return MissingData(data: data, reason: object["reason"]?.string ?? "",
                           suggestedKey: object["suggestedKey"]?.string.flatMap { $0.isEmpty ? nil : $0 })
    }

    /// A `{"handOff": {"reason"}}` reply: the model finds the request too big and hands it to the coding agent.
    static func handOff(from text: String) -> HandOffToAgent? {
        guard let object = jsonObject(in: text)?["handOff"], object["web"] == nil else { return nil }
        return HandOffToAgent(reason: object["reason"]?.string ?? "")
    }

    /// The first JSON object in `text` that parses; fenced code is preferred over the surrounding prose.
    static func jsonObject(in text: String) -> JSONValue? {
        for candidate in fencedBlocks(in: text) + [text[...]] {
            var start = candidate.startIndex
            while let open = candidate[start...].firstIndex(of: "{") {
                if let close = matchingBrace(in: candidate, from: open),
                   let value = try? JSONValue.decode(Data(candidate[open...close].utf8)), case .object = value {
                    return value
                }
                start = candidate.index(after: open)
            }
        }
        return nil
    }

    private static func fencedBlocks(in text: String) -> [Substring] {
        let parts = text.components(separatedBy: "```")
        guard parts.count >= 3 else { return [] }
        return stride(from: 1, to: parts.count - 1, by: 2).map { index in
            let block = parts[index]
            if let newline = block.firstIndex(of: "\n") { return block[block.index(after: newline)...] }
            return block[...]
        }
    }

    /// The `}` closing the `{` at `open`, skipping braces inside strings.
    private static func matchingBrace<S: StringProtocol>(in text: S, from open: S.Index) -> S.Index? {
        var depth = 0
        var inString = false
        var escaped = false
        var index = open
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { inString = false }
            } else if character == "\"" {
                inString = true
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }

    static func describe(_ error: any Error) -> String {
        func path(_ context: DecodingError.Context) -> String {
            let path = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
            return path.isEmpty ? "manifest" : String(path.drop { $0 == "." })
        }
        switch error {
        case DecodingError.keyNotFound(let key, let context):
            let parent = path(context)
            return "\(parent == "manifest" ? "" : parent + ": ")missing required field \"\(key.stringValue)\""
        case DecodingError.typeMismatch(let type, let context), DecodingError.valueNotFound(let type, let context):
            return "\(path(context)): expected \(type)"
        case DecodingError.dataCorrupted(let context):
            return "\(path(context)): \(context.debugDescription)"
        case let error as MiniAppFormatError:
            return error.description
        default:
            return "\(error)"
        }
    }
}
