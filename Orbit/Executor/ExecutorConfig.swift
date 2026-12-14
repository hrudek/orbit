import Foundation

/// Where Orbit reaches Executor (integrations/executor-orbit/IOS-CLIENT.md). None of these are secrets.
enum ExecutorConfig {
    /// MCP endpoint for OAuth grants; the grant decides which apps are reachable.
    static let mcpURL = URL(string: "https://mcp.executor.sh/mcp")!
    /// MCP endpoint for a personal access token, which is refused at `/mcp`.
    static let personalTokenMCPURL = URL(string: "https://mcp.executor.sh/org/hrudek/mcp")!
    static let whoamiURL = URL(string: "https://mcp.executor.sh/mcp/whoami")!
    static let authorizationServerMetadataURL = URL(string: "https://mcp.executor.sh/.well-known/oauth-authorization-server")!
    /// The `resource` of authorization and token requests.
    static let resource = "https://mcp.executor.sh/mcp"
    static let callbackScheme = "dev.rudek.orbit"
    static let redirectURI = "dev.rudek.orbit:/oauth/executor"
    static let scope = "mcp offline_access"
    static let clientName = "Orbit iOS"
    static let protocolVersion = "2025-06-18"

    /// Mini-apps this phone publishes carry this source.
    static let publishSource = "Orbit iOS"
    /// The T3 Code account linked in Executor; every T3 tool input is wrapped with it.
    static let t3AccountID = "acc_29545390-78df-45dc-bfc2-1e0b27b014a1"
    /// T3 Code project "Orbit" (github.com/hrudek/orbit).
    static let t3OrbitProjectID = "mcp:91a8cba3-f1cb-4f49-9b8b-951fa6d175e8"

    enum Tool {
        static let miniAppChanges = "tools.orbit.miniapps.changes"
        static let miniAppPut = "tools.orbit.miniapps.put"
        static let miniAppDelete = "tools.orbit.miniapps.delete"
        static let miniAppGet = "tools.orbit.miniapps.get"
        static let t3ThreadLaunch = #"tools["t3-code"].t3_thread_launch"#
        static let t3ThreadRead = #"tools["t3-code"].t3_thread_read"#
        static let t3ThreadInterrupt = #"tools["t3-code"].t3_thread_interrupt"#
        static let t3ProjectList = #"tools["t3-code"].t3_project_list"#
        static let t3ProjectCreate = #"tools["t3-code"].t3_project_create"#
        static let t3ProjectUpdate = #"tools["t3-code"].t3_project_update"#
    }
}
