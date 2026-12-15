import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct ServerSentEvent: Equatable, Sendable {
    var event: String?
    var data: String
}

enum ServerSentEvents {
    static func parse(_ text: String) -> [ServerSentEvent] {
        var events: [ServerSentEvent] = []
        var event: String?
        var data: [String] = []
        func dispatch() {
            if !data.isEmpty {
                events.append(ServerSentEvent(event: event, data: data.joined(separator: "\n")))
            }
            event = nil
            data = []
        }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        for line in lines {
            if line.isEmpty {
                dispatch()
                continue
            }
            if line.hasPrefix(":") { continue }
            let field: Substring
            var value: Substring
            if let colon = line.firstIndex(of: ":") {
                field = line[..<colon]
                value = line[line.index(after: colon)...]
                if value.hasPrefix(" ") { value = value.dropFirst() }
            } else {
                field = line
                value = ""
            }
            switch field {
            case "event": event = String(value)
            case "data": data.append(String(value))
            default: break
            }
        }
        dispatch()
        return events
    }

    static func isEventStream(_ response: HTTPURLResponse) -> Bool {
        response.value(forHTTPHeaderField: "Content-Type")?.lowercased().hasPrefix("text/event-stream") == true
    }
}
