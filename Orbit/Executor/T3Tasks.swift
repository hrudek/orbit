import Foundation

/// A T3 Code thread Orbit started, shown under "Tasks".
struct T3Task: Codable, Equatable, Identifiable, Sendable {
    var threadID: String
    var title: String
    var link: URL?
    var status: String
    var createdAt: Date

    var id: String { threadID }

    var statusTitle: String {
        switch status {
        case "preparing", "queued", "starting": "Starting"
        case "running": "Running"
        case "waiting": "Waiting for reply"
        case "idle", "completed": "Completed"
        case "interrupted": "Interrupted"
        case "failed": "Failed"
        case "cancelled": "Cancelled"
        case "rolled_back": "Rolled back"
        default: status
        }
    }

    /// How the status badge reads: only a finished task is green, a stopped one is neither green nor red.
    enum Tone: Equatable, Sendable {
        case active, waiting, done, failed, stopped
    }

    var tone: Tone {
        switch status {
        case "waiting": .waiting
        case "idle", "completed": .done
        case "failed": .failed
        case "interrupted", "cancelled", "rolled_back": .stopped
        default: isActive ? .active : .stopped
        }
    }

    var isActive: Bool {
        ["preparing", "queued", "starting", "running", "waiting"].contains(status)
    }
}

/// Where Orbit's T3 Code threads go: the discovered account and the Orbit project, nil for "No project".
struct T3Target: Equatable, Sendable {
    var accountID: String
    var orbitProjectID: String?
}

/// Requests for T3 Code's `t3_thread_launch` and `t3_thread_read`, wrapped with the account id.
enum T3TaskRequest {
    static func title(instruction: String, miniApp: MiniAppManifest?) -> String {
        let firstLine = instruction.split(whereSeparator: \.isNewline).first.map(String.init) ?? instruction
        let short = firstLine.count > 60 ? String(firstLine.prefix(59)) + "…" : firstLine
        return miniApp.map { "Orbit: \($0.name) – \(short)" } ?? "Orbit: \(short)"
    }

    /// Tells the agent to publish a mini-app through Executor when the format suffices, and to open
    /// a pull request only when native code is needed.
    static func prompt(instruction: String, miniApp: MiniAppManifest?) -> String {
        var parts = ["Aufgabe aus der Orbit-App auf dem iPhone:\n\(instruction)"]
        if let miniApp, let json = try? miniApp.encoded() {
            parts.append("""
            Sie betrifft die App „\(miniApp.name)“ (id `\(miniApp.id)`, version \(miniApp.version)). Aktuelles Manifest:
            ```json
            \(String(decoding: json, as: UTF8.self))
            ```
            """)
        }
        parts.append("""
        So gehst du vor:
        1. Bevorzugt, ohne Release: Lies über Executor `skills({ app: "orbit", name: "orbit-app" })` (Abschnitt „Tasks that say `tools.orbit.miniapps.put`“), baue oder ändere \
        die App als Manifest (formatVersion 1, Texte auf Deutsch, Zahlen und Daten über Template-Formate), prüfe es mit \
        `tools.orbit.miniapps.validate` und veröffentliche es mit `tools.orbit.miniapps.put` (source: "t3-code thread <deine Thread-ID>"). \
        Erhöhe `version` bei jeder Änderung. Orbit synchronisiert es beim nächsten Öffnen von selbst.
        2. Nur wenn das Manifest-Format nicht reicht (neue Datenquelle, neue Komponente, nativer Code): Öffne einen PR in \
        \(ExecutorConfig.repository ?? "Orbit") mit der kleinsten nativen Änderung und beschreibe, welche App danach möglich ist. Neue Datenschlüssel \
        kommen in docs/data-bindings.json (dann `node scripts/generate-bindings.mjs`), ihr Provider in die App.
        Schreib am Ende die id der veröffentlichten App oder die PR-URL.
        """)
        return parts.joined(separator: "\n\n")
    }

    static func launchInput(instruction: String, miniApp: MiniAppManifest?, target: T3Target, clientRequestID: UUID) -> JSONValue {
        launchInput(title: title(instruction: instruction, miniApp: miniApp), message: prompt(instruction: instruction, miniApp: miniApp),
                    target: target, clientRequestID: clientRequestID)
    }

    static func launchInput(title: String, message: String, target: T3Target, clientRequestID: UUID) -> JSONValue {
        var input: [String: JSONValue] = [
            "title": .string(title),
            "message": .string(message),
            "clientRequestId": .string(clientRequestID.uuidString.lowercased()),
        ]
        if let project = target.orbitProjectID {
            input["projectId"] = .string(project)
            input["workspaceStrategy"] = ["type": "worktree", "baseRef": "origin/main", "startFromOrigin": true]
        } else {
            input["scratch"] = true
        }
        return wrap(.object(input), accountID: target.accountID)
    }

    static func readInput(threadID: String, accountID: String) -> JSONValue {
        wrap(["threadId": .string(threadID), "limit": 1], accountID: accountID)
    }

    static func wrap(_ input: JSONValue, accountID: String) -> JSONValue {
        ["accountId": .string(accountID), "input": input]
    }

    static func task(fromLaunch value: JSONValue, title: String, now: Date) throws -> T3Task {
        let result = try ExecutorClient.mcpToolValue(value)
        guard let threadID = result["threadId"]?.string else { throw ExecutorError.unreadableResponse("t3_thread_launch") }
        return T3Task(threadID: threadID, title: title, link: result["link"]?.string.flatMap(URL.init(string:)),
                      status: result["status"]?.string ?? "starting", createdAt: now)
    }

    /// Updates status, title and link from `t3_thread_read`.
    static func update(_ task: T3Task, fromRead value: JSONValue) throws -> T3Task {
        guard let thread = try ExecutorClient.mcpToolValue(value)["thread"] else { throw ExecutorError.unreadableResponse("t3_thread_read") }
        var task = task
        task.status = thread["status"]?.string ?? task.status
        task.title = thread["title"]?.string ?? task.title
        task.link = thread["link"]?.string.flatMap(URL.init(string:)) ?? task.link
        return task
    }
}

/// The launched threads, newest first, in app defaults (no secrets).
struct T3TaskStore {
    var defaults: UserDefaults = .standard
    static let limit = 20

    func load() -> [T3Task] {
        guard let data = defaults.data(forKey: "ExecutorTasks") else { return [] }
        return (try? JSONDecoder().decode([T3Task].self, from: data)) ?? []
    }

    func save(_ tasks: [T3Task]) {
        defaults.set(try? JSONEncoder().encode(Array(tasks.prefix(Self.limit))), forKey: "ExecutorTasks")
    }
}
