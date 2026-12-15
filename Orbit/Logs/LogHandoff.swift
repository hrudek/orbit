import Foundation

enum LogHandoff {
    static let promptPrefix = "Here are logs from my iPhone app Orbit. Find errors and likely causes:"
    static let maxURLLength = 6000
    static let clipboardLimit = 1024 * 1024
    static let analysisLimit = 100_000

    static func prompt(logs: String) -> String {
        "\(promptPrefix)\n\n\(logs)"
    }

    enum ChatApp: String, CaseIterable, Identifiable, Sendable {
        case claude, chatGPT

        var id: Self { self }

        var title: String {
            switch self {
            case .claude: "Claude"
            case .chatGPT: "ChatGPT"
            }
        }

        func prefilledURL(prompt: String) -> URL? {
            var components = switch self {
            case .claude: URLComponents(string: "https://claude.ai/new")!
            case .chatGPT: URLComponents(string: "https://chatgpt.com/")!
            }
            components.percentEncodedQueryItems = [URLQueryItem(name: "q", value: Self.encode(prompt))]
            return components.url
        }

        var newChatURL: URL {
            switch self {
            case .claude: URL(string: "https://claude.ai/new")!
            case .chatGPT: URL(string: "https://chatgpt.com/#native")!
            }
        }

        private static func encode(_ text: String) -> String {
            var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)..<Unicode.Scalar(128)))
            allowed.insert(charactersIn: "-._~")
            return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        }
    }

    enum ChatAction: Equatable, Sendable {
        case open(URL)
        case copyAndOpen(String, URL)
    }

    static func action(for app: ChatApp, logs: String) -> ChatAction {
        let text = prompt(logs: logs)
        if let url = app.prefilledURL(prompt: text), url.absoluteString.count <= maxURLLength {
            return .open(url)
        }
        return .copyAndOpen(text, app.newChatURL)
    }
}

enum LogAnalysis {
    static let system = """
    You review logs exported from Orbit, an iPhone app with widgets. \
    Reply in English with JSON only, shaped {"summary": "<text>"}. The summary lists the errors that matter, \
    each with its likely cause and a next step, as at most 8 short bullet points starting with "• ". \
    Ignore routine info and debug noise. If there are no errors, say so in one sentence. \
    Do not call any tool.
    """

    static func conversation(logs: String) -> AIConversation {
        AIConversation(system: system, turns: [.user(LogHandoff.prompt(logs: logs))])
    }

    static func summary(from reply: AIReply) -> String {
        let text = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return ManifestExtractor.jsonObject(in: text)?["summary"]?.string ?? text
    }
}
