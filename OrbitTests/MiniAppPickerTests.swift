import Foundation
import Testing

struct MiniAppPickerTests {
    let placeholder = "Open Orbit on iPhone to sync"

    func manifests() throws -> (steps: MiniAppManifest, sleep: MiniAppManifest, noWidget: MiniAppManifest) {
        let steps = try Fixtures.stepsManifest()
        let sleep = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/sleep.miniapp.json")))
        var noWidget = steps
        noWidget.id = "alpha"
        noWidget.name = "Alpha"
        noWidget.widgets = MiniAppWidgets()
        return (steps, sleep, noWidget)
    }

    @Test func placeholderIDIsNeverAMiniAppID() {
        #expect(!MiniAppValidator.isValidID(MiniAppPicker.placeholderID))
    }

    @Test func nothingSyncedOffersOnePlaceholder() throws {
        let apps = try manifests()
        for stored in [[], [apps.noWidget]] {
            let options = MiniAppPicker.options(stored, placeholderName: placeholder)
            #expect(options.map(\.id) == [MiniAppPicker.placeholderID])
            #expect(options.first?.name == placeholder)
            #expect(options.first?.isPlaceholder == true)
            #expect(MiniAppPicker.defaultOption(stored, placeholderName: placeholder).isPlaceholder)
        }
    }

    @Test func offersMiniAppsWithWidgets() throws {
        let apps = try manifests()
        let options = MiniAppPicker.options([apps.noWidget, apps.sleep, apps.steps], placeholderName: placeholder)
        #expect(options.map(\.id) == ["sleep", "steps"])
        #expect(options.contains { $0.isPlaceholder } == false)
    }

    @Test func defaultIsTheFirstCandidateWithoutAStepsPreference() throws {
        let apps = try manifests()
        #expect(MiniAppPicker.defaultOption([apps.sleep, apps.steps], placeholderName: placeholder).id == "sleep")
        #expect(MiniAppPicker.defaultOption([apps.noWidget, apps.sleep], placeholderName: placeholder).id == "sleep")
    }

    @Test func resolvesIdentifiersInOrderAndKeepsThePlaceholder() throws {
        let apps = try manifests()
        let stored = [apps.sleep, apps.steps, apps.noWidget]
        let ids = ["steps", "gone", MiniAppPicker.placeholderID, "alpha", "sleep"]
        let options = MiniAppPicker.options(for: ids, in: stored, placeholderName: placeholder)
        #expect(options.map(\.id) == ["steps", MiniAppPicker.placeholderID, "sleep"])
    }

    @Test func manifestForConfiguration() throws {
        let apps = try manifests()
        let stored = [apps.steps, apps.sleep]
        #expect(MiniAppPicker.manifest(id: nil, in: stored)?.id == "steps")
        #expect(MiniAppPicker.manifest(id: MiniAppPicker.placeholderID, in: [apps.sleep, apps.steps])?.id == "sleep")
        #expect(MiniAppPicker.manifest(id: "sleep", in: stored)?.id == "sleep")
        #expect(MiniAppPicker.manifest(id: "gone", in: stored) == nil)
        #expect(MiniAppPicker.manifest(id: MiniAppPicker.placeholderID, in: []) == nil)
    }
}
