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

    @Test func parsesShellRoutes() {
        #expect(OrbitRoute(route: "home") == OrbitRoute(destination: .overview))
        #expect(OrbitRoute(route: "drawer") == OrbitRoute(destination: .overview, drawer: true))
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
    }

    @Test func onlyMiniAppsCoverTheSidebar() {
        #expect(OrbitDestination.miniApp("steps").coversSidebar)
        #expect(!OrbitDestination.settings.coversSidebar)
        #expect(!OrbitDestination.setup(.ai).coversSidebar)
        #expect(!OrbitDestination.apps.coversSidebar)
        #expect(OrbitDestination.aiProvider(.chatgpt).isInSettings)
        #expect(!OrbitDestination.apps.isInSettings)
    }

    @Test func rejectsUnknownLinks() {
        #expect(OrbitRoute(url: URL(string: "https://miniapp/steps")!) == nil)
        #expect(OrbitRoute(route: "miniapp") == nil)
        #expect(OrbitRoute(route: "settings/steps") == nil)
        #expect(OrbitRoute(route: "watch/steps") == nil)
    }

    @Test func askLinkKeepsTheTypedDraft() {
        #expect(OrbitRoute.draft("", adding: "Wie viele Schritte?") == "Wie viele Schritte?")
        #expect(OrbitRoute.draft("Baue eine Wasser-App ", adding: "Wie viele Schritte?")
            == "Baue eine Wasser-App\nWie viele Schritte?")
        #expect(OrbitRoute.draft("Baue eine Wasser-App", adding: "") == "Baue eine Wasser-App")
        #expect(OrbitRoute.draft("Wie viele Schritte?", adding: "Wie viele Schritte?") == "Wie viele Schritte?")
    }

    @Test func greetingFollowsTheHour() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        #expect(Greeting.text(at: Fixtures.date("2026-12-12T07:30:00+01:00"), calendar: calendar) == "Guten Morgen")
        #expect(Greeting.text(at: Fixtures.date("2026-12-12T14:00:00+01:00"), calendar: calendar) == "Guten Tag")
        #expect(Greeting.text(at: Fixtures.date("2026-12-12T20:00:00+01:00"), calendar: calendar) == "Guten Abend")
        #expect(Greeting.text(at: Fixtures.date("2026-12-12T02:00:00+01:00"), calendar: calendar) == "Hallo")
    }
}
