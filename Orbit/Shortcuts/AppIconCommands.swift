import Foundation

/// The chat's tools for a shortcut's App Store icon. Orbit never picks one: `find_app_icon` shows the results as a
/// card, and only the person's tap or reply chooses.
enum AppIconTools {
    static let find = ChatTool(
        name: "find_app_icon",
        description: "Searches the App Store when the person asks for the real icon of one of their shortcuts. Orbit shows the results as lettered choices (A, B, …) and asks the person; never pick one yourself, even when there is only one.",
        parameters: ["type": "object", "properties": [
            "shortcut": ["type": "string", "description": "The shortcut's current name"],
            "query": ["type": "string", "description": "What to search the App Store for, only when the person named it; otherwise the shortcut's name"],
        ], "required": ["shortcut"]])

    static let set = ChatTool(
        name: "set_app_icon",
        description: "Sets the icon the person chose from the choices Orbit showed, after they answered with a letter or named one of them. Never guess or choose for them. choice none removes the App Store icon.",
        parameters: ["type": "object", "properties": [
            "shortcut": ["type": "string", "description": "The shortcut's current name"],
            "choice": ["type": "string", "description": "The letter the person picked (A, B, …), or none"],
        ], "required": ["shortcut", "choice"]])

    static let tools = [find, set]
}

extension ShortcutReplies {
    static func chooseIcon(_ shortcut: AppShortcut, _ apps: [AppStoreIcon.App], german: Bool) -> String {
        let list = apps.enumerated().map { index, app in
            "\(AppStoreIcon.letter(index)): \(app.name)" + (app.developer.map { " (\($0))" } ?? "")
        }.joined(separator: "\n")
        return (german ? "Welches App-Icon für „\(shortcut.name)“? Tippe eins an oder antworte mit dem Buchstaben."
                    : "Which app icon for “\(shortcut.name)”? Tap one or reply with its letter.") + "\n" + list
    }

    static func noIconResults(_ query: String, german: Bool) -> String {
        german ? "Im App Store habe ich nichts zu „\(query)“ gefunden." : "I found nothing for “\(query)” in the App Store."
    }

    static func iconSet(_ shortcut: AppShortcut, app: AppStoreIcon.App?, german: Bool) -> String {
        guard let app else {
            return german ? "„\(shortcut.name)“ zeigt wieder sein Symbol." : "“\(shortcut.name)” shows its symbol again."
        }
        return german ? "„\(shortcut.name)“ zeigt jetzt das Icon von \(app.name)." : "“\(shortcut.name)” now shows the icon of \(app.name)."
    }

    static func iconSetPill(_ shortcut: AppShortcut, german: Bool) -> String {
        german ? "Icon von „\(shortcut.name)“ gesetzt" : "Icon of “\(shortcut.name)” set"
    }

    static func noIconChoice(_ shortcut: AppShortcut, german: Bool) -> String {
        german ? "Such zuerst nach dem Icon für „\(shortcut.name)“, dann wähle eins aus."
            : "Search for an icon for “\(shortcut.name)” first, then pick one."
    }
}
