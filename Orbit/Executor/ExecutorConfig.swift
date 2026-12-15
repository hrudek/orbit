import Foundation

enum ExecutorConfig {
    static let mcpURL = URL(string: "https://mcp.executor.sh/mcp")!
    static func personalTokenMCPURL(organization: String) -> URL {
        URL(string: "https://mcp.executor.sh/org/\(organization)/mcp")!
    }
    static let whoamiURL = URL(string: "https://mcp.executor.sh/mcp/whoami")!
    static let authorizationServerMetadataURL = URL(string: "https://mcp.executor.sh/.well-known/oauth-authorization-server")!
    static let resource = "https://mcp.executor.sh/mcp"
    static let callbackScheme = "dev.rudek.orbit"
    static let redirectURI = "dev.rudek.orbit:/oauth/executor"
    static let scope = "mcp offline_access"
    static let clientName = "Orbit iOS"
    static let protocolVersion = "2025-06-18"

    enum Tool {
        static let t3ThreadLaunch = #"tools["t3-code"].t3_thread_launch"#
        static let t3ThreadRead = #"tools["t3-code"].t3_thread_read"#
        static let t3ThreadInterrupt = #"tools["t3-code"].t3_thread_interrupt"#
        static let t3ThreadOrganize = #"tools["t3-code"].t3_thread_organize"#
        static let t3ThreadList = #"tools["t3-code"].t3_thread_list"#
    }
}
