import Foundation
import Testing

struct NavigationTests {
    @Test func parsesSectionRoutes() {
        #expect(OrbitRoute(route: "overview") == OrbitRoute(destination: .overview))
        #expect(OrbitRoute(route: "health") == OrbitRoute(destination: .setup(.health)))
        #expect(OrbitRoute(route: "widgets") == OrbitRoute(destination: .setup(.widgets)))
        #expect(OrbitRoute(route: "watch") == OrbitRoute(destination: .setup(.watch)))
        #expect(OrbitRoute(route: "permissions") == OrbitRoute(destination: .setup(.permissions)))
        #expect(OrbitRoute(route: "ai") == OrbitRoute(destination: .setup(.ai)))
        #expect(OrbitRoute(route: "executor") == OrbitRoute(destination: .setup(.executor)))
        #expect(OrbitRoute(route: "logs") == OrbitRoute(destination: .logs))
        #expect(OrbitRoute(route: "acknowledgements")?.path == [.settings, .acknowledgements])
    }

    @Test func parsesMiniAppLinks() {
        #expect(OrbitRoute(url: URL(string: "orbit://miniapp/steps")!) == OrbitRoute(destination: .miniApp("steps")))
        #expect(OrbitRoute(url: URL(string: "orbit://widgets/steps")!)
            == OrbitRoute(destination: .miniApp("steps"), widgetPreview: "steps"))
    }

    @Test func watchReadsTheMiniAppOfAComplicationLink() {
        #expect(OrbitShared.miniAppID(in: OrbitShared.miniAppURL(id: "sleep")) == "sleep")
        #expect(OrbitShared.miniAppID(in: URL(string: "orbit://widgets/sleep")!) == nil)
        #expect(OrbitShared.miniAppID(in: URL(string: "https://miniapp/sleep")!) == nil)
    }

    @Test func launchesAtTheRootFromConnectionOrWhileRunning() throws {
        let steps = try Fixtures.stepsManifest()
        let url = URL(string: "orbit://app/steps")!
        var launch = OrbitLaunch(connectionURL: url)
        #expect(!launch.awaitingRoute)
        #expect(launch.shell == .unmounted)
        #expect(launch.app(in: [steps]) == steps)
        #expect(launch.pendingURL == nil)
        let widget = OrbitShared.miniAppURL(id: steps.id)
        launch.open(widget)
        #expect(launch.appID == nil)
        #expect(launch.pendingURL == widget)
        launch.open(url)
        #expect(launch.overlayAppID == steps.id)
        #expect(launch.app(in: [steps]) == steps)
        #expect(launch.pendingURL == nil)
        launch.openApp("water")
        #expect(launch.appID == "water")
        launch.open(url)
        #expect(launch.appID == steps.id)
    }

    @Test(arguments: ["app", "app/", "app/steps/", "app//steps", "app/a/b", "app/a%2Fb", "app/-bad", "app/Steps"])
    func rejectsMalformedAppLinks(_ route: String) {
        let url = URL(string: "orbit://\(route)")!
        #expect(OrbitRoute(url: url) == nil)
        var launch = OrbitLaunch(connectionURL: url)
        #expect(launch.appID == nil)
        launch.openApp("water")
        launch.open(url)
        #expect(launch.appID == "water")
    }

    @Test func missingAndWidgetOnlyStayOnTheUnavailableScreen() throws {
        var app = try Fixtures.stepsManifest()
        app.formatVersion = 2
        let launch = OrbitLaunch(connectionURL: URL(string: "orbit://app/steps"))
        #expect(launch.appID == "steps")
        #expect(launch.app(in: [app]) == nil)
        app.web = MiniAppWeb(html: "<p>Today</p>")
        #expect(launch.app(in: [app]) == app)
        #expect(launch.app(in: []) == nil)
        #expect(launch.appID == "steps")
    }

    @Test func coldIntentWinsOverTheLaunchTimeout() {
        var launch = OrbitLaunch()
        #expect(launch.awaitingRoute)
        launch.openApp("steps")
        launch.finishLaunching()
        #expect(!launch.awaitingRoute)
        #expect(launch.shell == .unmounted)
        #expect(launch.appID == "steps")
        #expect(launch.overlayAppID == nil)
        launch.closeApp()
        #expect(launch.shell == .afterStandalone)
        #expect(launch.appID == nil)
        launch.finishLaunching()
        #expect(launch.shell == .afterStandalone)
    }

    @Test func warmIconsKeepTheShellMountedUntilAndAfterClose() {
        var launch = OrbitLaunch()
        launch.finishLaunching()
        #expect(launch.shell == .initial)
        launch.open(URL(string: "orbit://app/steps")!)
        #expect(launch.overlayAppID == "steps")
        #expect(launch.shell == .initial)
        launch.openApp("water")
        #expect(launch.overlayAppID == "water")
        launch.closeApp()
        #expect(launch.overlayAppID == nil)
        #expect(launch.shell == .initial)
        #expect(launch.pendingURL == nil)
    }

    @Test func ordinaryLinksReturnToOrbitAndBypassTheLaunchDelay() {
        var launch = OrbitLaunch()
        launch.open(URL(string: "orbit://settings")!)
        #expect(!launch.awaitingRoute)
        #expect(launch.shell == .initial)
        launch.openApp("steps")
        let widget = OrbitShared.miniAppURL(id: "water")
        launch.open(widget)
        #expect(launch.overlayAppID == nil)
        #expect(launch.pendingURL == widget)
    }

    @Test func parsesShellRoutes() {
        #expect(OrbitRoute(route: "home") == OrbitRoute(destination: .overview))
        #expect(OrbitRoute(route: "drawer") == OrbitRoute(destination: .overview))
        #expect(OrbitRoute(route: "prompt") == OrbitRoute(destination: .overview, prompt: true))
        #expect(OrbitRoute(route: "ask") == OrbitRoute(destination: .overview, ask: ""))
        #expect(OrbitRoute(route: "ask?q=How%20many%20steps%20did%20I%20take%20today%3F")
                == OrbitRoute(destination: .overview, ask: "How many steps did I take today?"))
        #expect(OrbitRoute(route: "apps") == OrbitRoute(destination: .apps))
        #expect(OrbitRoute(route: "settings") == OrbitRoute(destination: .settings))
        #expect(OrbitRoute(route: "logs") == OrbitRoute(destination: .logs))
    }

    @Test func settingsPagesSitOnTopOfSettings() {
        #expect(OrbitRoute(destination: .overview).path == [])
        #expect(OrbitRoute(destination: .miniApp("steps")).path == [.miniApp("steps")])
        #expect(OrbitRoute(destination: .setup(.ai)).path == [.settings, .setup(.ai)])
        #expect(OrbitRoute(destination: .aiProvider(.anthropic)).path == [.settings, .aiProvider(.anthropic)])
        #expect(OrbitRoute(destination: .settings).path == [.settings])
        #expect(OrbitRoute(destination: .apps).path == [])
    }

    @Test func screensOpenOnTheSelectedTabAndHomeIsTheLibrary() {
        var shell = OrbitShell()
        shell.open(.miniApp("steps"))
        #expect(shell.tab == .library && shell.path == [.miniApp("steps")])
        #expect(!shell.canGoBack, "Back would do the same as Home")
        shell.open(.apps)
        #expect(shell.tab == .apps && shell.path.isEmpty && !shell.canGoBack)
        shell.open(.miniApp("sleep"))
        #expect(shell.tab == .apps && shell.path == [.miniApp("sleep")] && shell.canGoBack)
        shell.open(.setup(.executor))
        #expect(shell.path == [.settings, .setup(.executor)] && shell.canGoBack)
        shell.open(.overview)
        #expect(shell == OrbitShell())
    }

    @Test func aDeletedAppClosesOnEveryTab() {
        var shell = OrbitShell()
        shell.open(.miniApp("steps"))
        shell.tab = .search
        shell.open(.miniApp("steps"))
        shell.close(.miniApp("steps"))
        #expect(shell.path.isEmpty)
        shell.tab = .library
        #expect(shell.path.isEmpty)
    }

    @Test func rejectsUnknownLinks() {
        #expect(OrbitRoute(url: URL(string: "https://miniapp/steps")!) == nil)
        #expect(OrbitRoute(route: "miniapp") == nil)
        #expect(OrbitRoute(route: "settings/steps") == nil)
        #expect(OrbitRoute(route: "watch/steps") == nil)
    }

    @Test func askLinkKeepsTheTypedDraft() {
        #expect(OrbitRoute.draft("", adding: "How many steps?") == "How many steps?")
        #expect(OrbitRoute.draft("Build a water app ", adding: "How many steps?")
            == "Build a water app How many steps?")
        #expect(OrbitRoute.draft("Build a water app", adding: "") == "Build a water app")
        #expect(OrbitRoute.draft("How many steps?", adding: "How many steps?") == "How many steps?")
    }
}
