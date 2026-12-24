import Foundation

enum GatewayBrief: Equatable, Sendable {
    case file
    case create
    case edit(slug: String)

    func text(for idea: String) -> String {
        let idea = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        switch self {
        case .file:
            return Self.fileBrief + "\n" + idea
        case .create:
            return Self.deployBrief("Create a new Executor app named Orbit · <Name> with an orbit- slug.") + "\n" + idea
        case .edit(let slug):
            return Self.deployBrief("Edit the existing Executor app `\(slug)`. Read its current Git source first, preserve its identity and files, and commit against the current base.") + "\n" + idea
        }
    }

    private static let fileBrief = """
    Make one Orbit mini-app for my iPhone. Return just one complete JSON object, ready to save as my-app.miniapp.json.
    Follow the attached Orbit format guide and miniapp.schema.json. If missing, use https://github.com/hrudek/orbit/tree/main/docs or ask me to attach both files.
    Use formatVersion 1 with layout for an app, or 2 without layout or web for widgets alone. Include a small or medium widget where useful.
    Use only documented components, actions and device data keys. Show missing data honestly. No web code, Executor queries, package wrapper, secrets or invented readings.
    Include id, name, symbol, tint, version, dataBindings and widgets. Check the result against the schema. If the idea requires a web app or server, explain what needs Executor instead.
    My request follows.
    """

    private static func deployBrief(_ target: String) -> String {
        """
        Build and deploy an Orbit mini-app or widget for my iPhone using my connected Executor organization.
        \(target)
        Read skills({app:"orbit",name:"orbit-app"}). Follow its package guide. Put the manifest without id in orbit.json, and any web page in ui/index.html.
        Use only documented capabilities. Never read my personal data during development. Test with sample data on phone and Duo sizes and validate with tools.orbit.validate before deploying.
        If you lack Executor access, stop and tell me. Otherwise deploy and report the slug, active version, tests and limitations.
        My request follows.
        """
    }
}
