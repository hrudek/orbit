import Foundation
import Testing

struct NavigationTests {
    @Test func parsesSectionRoutes() {
        #expect(OrbitRoute(route: "overview") == OrbitRoute(destination: .overview))
        #expect(OrbitRoute(route: "health") == OrbitRoute(destination: .setup(.health)))
        #expect(OrbitRoute(route: "widgets") == OrbitRoute(destination: .setup(.widgets)))
        #expect(OrbitRoute(route: "watch") == OrbitRoute(destination: .setup(.watch)))
        #expect(OrbitRoute(route: "keyboard") == OrbitRoute(destination: .setup(.keyboard)))
        #expect(OrbitRoute(route: "permissions") == OrbitRoute(destination: .setup(.permissions)))
        #expect(OrbitRoute(route: "ai") == OrbitRoute(destination: .setup(.ai)))
        #expect(OrbitRoute(route: "executor") == OrbitRoute(destination: .setup(.executor)))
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

    @Test func rejectsUnknownLinks() {
        #expect(OrbitRoute(url: URL(string: "https://miniapp/steps")!) == nil)
        #expect(OrbitRoute(route: "miniapp") == nil)
        #expect(OrbitRoute(route: "settings") == nil)
        #expect(OrbitRoute(route: "watch/steps") == nil)
    }

    @Test func keyboardStatusComesFromTheActiveKeyboards() {
        #expect(KeyboardStatus(activeKeyboards: ["de_DE@sw=QWERTZ", "dev.rudek.orbit.keyboard"]) == .enabled)
        #expect(KeyboardStatus(activeKeyboards: ["de_DE@sw=QWERTZ", "emoji@sw=Emoji"]) == .disabled)
        #expect(KeyboardStatus(activeKeyboards: nil) == .unknown)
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
