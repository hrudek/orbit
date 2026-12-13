import Foundation
import Testing

struct ActionRegistryTests {
    @Test func everyActionIsWellFormed() {
        #expect(ActionCatalog.actions.count > 30)
        #expect(Set(ActionCatalog.actions.map(\.id)).count == ActionCatalog.actions.count)
        for action in ActionCatalog.actions {
            #expect(ActionCatalog.spec(action.id) == action)
            #expect(!action.grantText.isEmpty)
            for param in action.params {
                switch param.type {
                case .number: #expect(param.min != nil && param.max != nil, "\(action.id).\(param.name)")
                case .text: #expect(param.maxLength != nil, "\(action.id).\(param.name)")
                case .choice: #expect(!param.values.isEmpty, "\(action.id).\(param.name)")
                case .state: #expect(!param.stateKinds.isEmpty, "\(action.id).\(param.name)")
                case .bool: break
                }
            }
        }
        // Every category is described, and local actions never need a grant.
        #expect(ActionCatalog.categories.map(\.category) == ActionCategory.allCases)
        #expect(ActionCatalog.actions.filter { $0.category == .local }.allSatisfy { !$0.needsGrant })
        #expect(ActionCatalog.actions.filter { $0.category == .health }.allSatisfy { $0.needsGrant })
    }

    @Test func healthQuantityWritesUseKnownTypesAndRanges() throws {
        let water = try #require(ActionCatalog.spec("health.logWater"))
        #expect(water.health?.typeID == "dietaryWater")
        #expect(water.health?.identifier == "HKQuantityTypeIdentifierDietaryWater")
        #expect(water.param("milliliters")?.max == 5000)
        let weight = try #require(ActionCatalog.spec("health.logWeight"))
        #expect(weight.param("kilograms")?.min == 20)
        #expect(ActionCatalog.spec("health.logBodyFat")?.health?.scale == 0.01)
        for action in ActionCatalog.actions {
            if let write = action.health {
                #expect(DataCatalog.healthTypes.contains { $0.id == write.typeID }, "\(action.id)")
            }
        }
    }

    @Test func choicesComeFromTheBindingsRegistry() throws {
        let symptom = try #require(ActionCatalog.spec("health.logSymptom")?.param("symptom"))
        #expect(symptom.values.contains("headache"))
        #expect(!symptom.values.contains("appetiteChanges"))
        let label = try #require(ActionCatalog.spec("health.logMood")?.param("label"))
        #expect(label.values.contains("grateful"))
    }

    @Test func destructiveActionsAreMarked() {
        let destructive = Set(ActionCatalog.actions.filter(\.destructive).map(\.id))
        #expect(destructive == ["health.undoLast", "calendar.deleteLastEvent", "reminders.completeAll", "reminders.deleteLast", "state.reset"])
    }

    @Test func unsupportedActionsAreNotInTheCatalog() {
        #expect(ActionCatalog.unsupported.contains { $0.id == "health.logMedicationDose" })
        #expect(ActionCatalog.unsupported.contains { $0.id == "location.set" })
        for entry in ActionCatalog.unsupported {
            #expect(ActionCatalog.spec(entry.id) == nil)
            #expect(!entry.reason.isEmpty)
        }
    }
}

struct ActionManifestTests {
    static func manifest(_ layout: String, state: String = "{}", widgets: String = "{}", bindings: String = "[]") throws -> MiniAppManifest {
        let json = """
        {"formatVersion": 1, "id": "demo", "name": "Demo", "symbol": "star", "tint": "blue", "version": 1,
         "dataBindings": \(bindings), "state": \(state), "layout": \(layout), "widgets": \(widgets)}
        """
        return try MiniAppManifest.decode(Data(json.utf8))
    }

    @Test func waterExampleDecodesAndValidates() throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/water.miniapp.json")))
        #expect(MiniAppValidator.issues(in: manifest) == [])
        #expect(manifest.actionIDs == ["health.logWater", "system.haptic", "health.undoLast"])
        #expect(manifest.state?["goal"]?.kind == .number)
        #expect(manifest.isInteractive)
        let decoded = try MiniAppManifest.decode(manifest.encoded())
        #expect(decoded == manifest)
    }

    @Test func decodesInteractiveComponentsAndParameterValues() throws {
        let manifest = try Self.manifest("""
        {"type": "vstack", "children": [
          {"type": "button", "title": "Go", "style": "bordered", "actions": [
            {"action": "health.logWater", "params": {"milliliters": 250}},
            {"action": "health.logWater", "params": {"milliliters": {"input": "amount"}}},
            {"action": "system.copy", "params": {"text": {"data": "state.note"}}}]},
          {"type": "form", "submitTitle": "Save", "actions": [{"action": "state.toggle", "params": {"state": "done"}}],
           "children": [{"type": "field", "name": "amount", "kind": "number"}]},
          {"type": "toggle", "title": "Done", "state": "done"},
          {"type": "stepper", "title": "Count", "name": "count", "step": 2}
        ]}
        """, state: #"{"note": {"kind": "text"}, "done": {"kind": "flag"}}"#)
        let children = manifest.layout.children
        guard case .button(let button) = children[0].content else { Issue.record("not a button"); return }
        #expect(button.style == .bordered)
        #expect(button.actions[0].params["milliliters"] == .literal(.number(250)))
        #expect(button.actions[1].params["milliliters"] == .input("amount"))
        #expect(button.actions[2].params["text"] == .data("state.note"))
        #expect(children[1].allNodes.map(\.content.type) == ["form", "field"])
        #expect(MiniAppValidator.issues(in: manifest) == [])
    }

    @Test func rejectsUnknownActionsParametersAndTypeMismatches() throws {
        let manifest = try Self.manifest("""
        {"type": "button", "title": "Go", "actions": [
          {"action": "health.logWaterz"},
          {"action": "health.logMedicationDose"},
          {"action": "health.logWater", "params": {"milliliters": 6000}},
          {"action": "health.logWater", "params": {"liters": 1, "milliliters": "250"}},
          {"action": "health.logWater"}
        ]}
        """)
        let issues = MiniAppValidator.issues(in: manifest).map(\.description)
        #expect(issues.contains("layout.actions[0].action: unknown action \"health.logWaterz\""))
        #expect(issues.contains { $0.hasPrefix("layout.actions[1].action: \"health.logMedicationDose\" is not possible on iOS") })
        #expect(issues.contains("layout.actions[2].params.milliliters: milliliters must be between 1 and 5000"))
        #expect(issues.contains { $0.hasPrefix("layout.actions[3].params.liters: health.logWater has no parameter \"liters\"") })
        #expect(issues.contains("layout.actions[3].params.milliliters: must be a number, not text"))
        #expect(issues.contains("layout.actions[4].params.milliliters: missing required parameter"))
    }

    @Test func checksInputsDataAndStateReferences() throws {
        let manifest = try Self.manifest("""
        {"type": "form", "submitTitle": "Save", "children": [
           {"type": "field", "name": "note"}, {"type": "field", "name": "note"}, {"type": "toggle", "title": "x", "name": "on"}],
         "actions": [
          {"action": "health.logWater", "params": {"milliliters": {"input": "note"}}},
          {"action": "health.logWater", "params": {"milliliters": {"input": "nope"}}},
          {"action": "health.logWater", "params": {"milliliters": {"data": "health.steps.goal"}}},
          {"action": "state.increment", "params": {"state": "items"}},
          {"action": "state.increment", "params": {"state": "ghost"}},
          {"action": "health.logMenstrualFlow", "params": {"flow": {"input": "note"}}}
        ]}
        """, state: #"{"items": {"kind": "list"}}"#)
        let issues = MiniAppValidator.issues(in: manifest).map(\.description)
        #expect(issues.contains("layout.children[1].name: duplicate input name \"note\""))
        #expect(issues.contains("layout.actions[0].params.milliliters: input \"note\" holds text, not number"))
        #expect(issues.contains("layout.actions[1].params.milliliters: no field, stepper or toggle named \"nope\""))
        #expect(issues.contains("layout.actions[2].params.milliliters: \"health.steps.goal\" is missing from dataBindings"))
        #expect(issues.contains("layout.actions[3].params.state: state items is a list, not number"))
        #expect(issues.contains("layout.actions[4].params.state: state must name a declared state"))
        #expect(issues.contains("layout.actions[5].params.flow: must be a literal"))
    }

    @Test func keepsWidgetsReadOnlyAndChecksState() throws {
        let manifest = try Self.manifest("""
        {"type": "vstack", "children": [
          {"type": "number", "value": "state.ghost"},
          {"type": "stepper", "title": "x", "state": "done"},
          {"type": "toggle", "title": "x"},
          {"type": "text", "text": "{state.items.count} {state.items}"}
        ]}
        """, state: #"{"done": {"kind": "flag", "initial": 3}, "items": {"kind": "list"}, "Bad": {"kind": "number"}}"#,
           widgets: #"{"systemSmall": {"type": "button", "title": "x", "actions": [{"action": "system.haptic"}]}}"#)
        let issues = MiniAppValidator.issues(in: manifest).map(\.description)
        #expect(issues.contains("state.Bad: name must match ^[a-z][A-Za-z0-9]{0,31}$"))
        #expect(issues.contains("state.done.initial: does not fit kind flag"))
        #expect(issues.contains("layout.children[0].value: \"state.ghost\" is not declared in state"))
        #expect(issues.contains("layout.children[1].state: \"done\" is a flag state, not number"))
        #expect(issues.contains("layout.children[2]: needs exactly one of state and name"))
        #expect(issues.contains("widgets.systemSmall.type: \"button\" only works in layout; widgets are read-only"))
        #expect(!issues.contains { $0.hasPrefix("layout.children[3]") })
    }

    @Test func manifestsWithoutActionsStayValidAndEncodeTheSame() throws {
        let steps = try Fixtures.stepsManifest()
        #expect(steps.state == nil)
        #expect(steps.actionIDs.isEmpty)
        let text = String(decoding: try steps.encoded(), as: UTF8.self)
        #expect(!text.contains("\"state\""))
    }
}

struct ActionResolverTests {
    let context = DataContext(snapshot: DataSnapshot(points: [
        "health.steps.today": DataPoint(.number(4_200), updatedAt: .now),
        "state.note": DataPoint(.text("Hi"), updatedAt: .now),
    ]))

    func resolve(_ action: String, _ params: [String: ActionParamValue], inputs: [String: ActionValue] = [:],
                 state: [String: MiniAppStateSpec] = [:]) -> Result<[String: ActionValue], ActionFailure> {
        ActionResolver.resolve(MiniAppInvocation(action: action, params: params), inputs: inputs, context: context, state: state).map(\.1)
    }

    @Test func resolvesLiteralsInputsDataAndDefaults() throws {
        #expect(try resolve("health.logWater", ["milliliters": .literal(.number(250))]).get() == ["milliliters": .number(250)])
        // A number field holds text; German decimal commas work.
        #expect(try resolve("health.logWeight", ["kilograms": .input("weight")], inputs: ["weight": .text("72,5")]).get()
            == ["kilograms": .number(72.5)])
        #expect(try resolve("system.copy", ["text": .data("state.note")]).get() == ["text": .text("Hi")])
        #expect(try resolve("system.haptic", [:]).get() == ["style": .text("success")])
        #expect(try resolve("calendar.createEvent", ["title": .literal(.text("Run"))]).get()
            == ["title": .text("Run"), "startsInMinutes": .number(0), "durationMinutes": .number(60), "allDay": .bool(false)])
    }

    @Test func enforcesRangesTypesAndRequiredParameters() throws {
        #expect(throws: ActionFailure("milliliters must be between 1 and 5000")) {
            try resolve("health.logWater", ["milliliters": .literal(.number(5001))]).get()
        }
        #expect(throws: ActionFailure("kilograms must be between 20 and 400")) {
            try resolve("health.logWeight", ["kilograms": .data("health.steps.today")]).get()
        }
        #expect(throws: ActionFailure("milliliters is missing")) {
            try resolve("health.logWater", ["milliliters": .input("empty")], inputs: ["empty": .text("  ")]).get()
        }
        #expect(throws: ActionFailure("milliliters must be a number")) {
            try resolve("health.logWater", ["milliliters": .input("note")], inputs: ["note": .text("lots")]).get()
        }
        #expect(throws: ActionFailure("health.logWater has no parameter liters")) {
            try resolve("health.logWater", ["liters": .literal(.number(1))]).get()
        }
        #expect(throws: ActionFailure("Unknown action shell.run")) {
            try resolve("shell.run", [:]).get()
        }
        #expect(throws: ActionFailure("title is longer than 200 characters")) {
            try resolve("reminders.create", ["title": .literal(.text(String(repeating: "x", count: 201)))]).get()
        }
    }

    @Test func linksNeedAnAllowedScheme() throws {
        #expect(throws: Never.self) { try resolve("system.openURL", ["url": .literal(.text("https://example.com"))]).get() }
        #expect(throws: Never.self) { try resolve("system.openURL", ["url": .literal(.text("mailto:me@example.com"))]).get() }
        #expect(throws: ActionFailure.self) { try resolve("system.openURL", ["url": .literal(.text("javascript:alert(1)"))]).get() }
        #expect(throws: ActionFailure.self) { try resolve("system.openURL", ["url": .literal(.text("ftp://example.com"))]).get() }
        #expect(throws: ActionFailure.self) { try resolve("system.openURL", ["url": .literal(.text("https:evil.com"))]).get() }
        #expect(throws: ActionFailure.self) { try resolve("system.openURL", ["url": .literal(.text("https:"))]).get() }
        #expect(throws: ActionFailure.self) { try resolve("system.openURL", ["url": .literal(.text("http:/path"))]).get() }
        // Like the schema's pattern: lowercase schemes only.
        #expect(throws: ActionFailure.self) { try resolve("system.openURL", ["url": .literal(.text("HTTPS://example.com"))]).get() }
        // Links from inputs are checked the same way at run time.
        #expect(throws: ActionFailure.self) {
            try resolve("system.openURL", ["url": .input("link")], inputs: ["link": .text("shortcuts://run-shortcut?name=x")]).get()
        }
        #expect(throws: ActionFailure.self) { try resolve("system.openURL", ["url": .literal(.text("shortcuts://run-shortcut?name=x"))]).get() }
        #expect(throws: ActionFailure.self) { try resolve("system.openURL", ["url": .literal(.text("file:///etc/passwd"))]).get() }
    }

    @Test func stateParametersMustNameADeclaredStateOfTheRightKind() throws {
        let state = ["count": MiniAppStateSpec(kind: .number), "items": MiniAppStateSpec(kind: .list)]
        #expect(try resolve("state.increment", ["state": .literal(.text("count"))], state: state).get()
            == ["state": .text("count"), "by": .number(1)])
        #expect(throws: ActionFailure.self) { try resolve("state.increment", ["state": .literal(.text("items"))], state: state).get() }
        #expect(throws: ActionFailure.self) { try resolve("state.increment", ["state": .literal(.text("ghost"))], state: state).get() }
    }
}

struct ActionSafetyTests {
    func grants() -> ActionGrantStore {
        ActionGrantStore(defaults: UserDefaults(suiteName: "orbit-tests-\(UUID().uuidString)")!)
    }

    func step(_ id: String, _ params: [String: ActionValue] = [:], invocation: [String: ActionParamValue] = [:]) throws -> ActionStep {
        ActionStep(spec: try #require(ActionCatalog.spec(id)), params: params, invocation: MiniAppInvocation(action: id, params: invocation))
    }

    @Test func grantsArePerMiniAppPerActionAndRevocablePerCategory() throws {
        let store = grants()
        let water = ActionGrant(spec: try #require(ActionCatalog.spec("health.logWater")))
        let undo = ActionGrant(spec: try #require(ActionCatalog.spec("health.undoLast")))
        let reminder = ActionGrant(spec: try #require(ActionCatalog.spec("reminders.create")))
        let haptic = ActionGrant(spec: try #require(ActionCatalog.spec("system.haptic")))
        #expect(!store.isGranted(water, for: "water"))
        #expect(store.isGranted(haptic, for: "water"))
        store.grant([water, reminder, haptic], for: "water")
        #expect(store.isGranted(water, for: "water"))
        #expect(!store.isGranted(water, for: "steps"))
        // A new action in a granted category asks again.
        #expect(!store.isGranted(undo, for: "water"))
        #expect(store.categories(for: "water") == [.health, .reminders])
        store.revoke(.health, for: "water")
        #expect(!store.isGranted(water, for: "water"))
        #expect(store.isGranted(reminder, for: "water"))
        store.revokeAll(for: "water")
        #expect(store.appIDs.isEmpty)
    }

    @Test func shortcutsAndLinksAreGrantedPerTarget() throws {
        let store = grants()
        let morning = try step("system.runShortcut", ["name": .text("Morning")]).grant
        let evening = try step("system.runShortcut", ["name": .text("Evening")]).grant
        let site = try step("system.openURL", ["url": .text("https://Example.com/a")]).grant
        let otherPage = try step("system.openURL", ["url": .text("https://example.com/b?q=1")]).grant
        let otherHost = try step("system.openURL", ["url": .text("https://evil.example/")]).grant
        let mail = try step("system.openURL", ["url": .text("mailto:me@example.com")]).grant
        #expect(morning.key == "system.runShortcut|Morning")
        #expect(site.key == "system.openURL|https://example.com")
        #expect(mail.key == "system.openURL|mailto:")
        #expect(morning.text == "run the Shortcut “Morning”")
        store.grant([morning, site], for: "app")
        #expect(store.isGranted(morning, for: "app"))
        // A synced update that changes the shortcut or the host asks again; another page of the same host does not.
        #expect(!store.isGranted(evening, for: "app"))
        #expect(store.isGranted(otherPage, for: "app"))
        #expect(!store.isGranted(otherHost, for: "app"))
        #expect(store.grants(for: "app").map(\.key) == ["system.openURL|https://example.com", "system.runShortcut|Morning"])
        #expect(store.categories(for: "app") == [.shortcuts])
    }

    @Test func aPlanAsksForEveryActionOfTheMiniAppInTheMissingCategories() throws {
        let manifest = try MiniAppManifest.decode(Data(contentsOf: Fixtures.docURL("examples/water.miniapp.json")))
        let store = grants()
        let plan = ActionPlan([try step("health.logWater", ["milliliters": .number(250)]), try step("system.haptic")])
        let missing = plan.missingGrants(for: manifest, in: store)
        #expect(missing.keys.sorted { $0.rawValue < $1.rawValue } == [.health])
        #expect(missing[.health]?.map(\.key) == ["health.logWater", "health.undoLast"])
        store.grant(missing.values.flatMap { $0 }, for: manifest.id)
        #expect(plan.missingGrants(for: manifest, in: store).isEmpty)
    }

    @Test func destructiveActionsAlwaysNeedConfirmation() throws {
        let water = try step("health.logWater", ["milliliters": .number(250)])
        let undo = try step("health.undoLast")
        #expect(!ActionPlan([water]).needsConfirmation)
        #expect(ActionPlan([water, undo]).needsConfirmation)
        #expect(ActionPlan([undo]).confirmationMessage(appName: "Water") == "Water wants to: Undo last Health entry. This can't be undone.")
        // A grant never skips the confirmation.
        let store = grants()
        store.grant([undo.grant], for: "water")
        #expect(ActionPlan([undo]).needsConfirmation)
    }

    @Test func aShortcutWithTextFromAnInputOrDataAsksEveryTime() throws {
        let literal = try step("system.runShortcut", ["name": .text("Log"), "input": .text("fixed")],
                               invocation: ["name": .literal(.text("Log")), "input": .literal(.text("fixed"))])
        let typed = try step("system.runShortcut", ["name": .text("Log"), "input": .text("milk")],
                             invocation: ["name": .literal(.text("Log")), "input": .input("note")])
        let bound = try step("system.runShortcut", ["name": .text("Log"), "input": .text("Hi")],
                             invocation: ["name": .literal(.text("Log")), "input": .data("state.note")])
        #expect(!ActionPlan([literal]).needsConfirmation)
        #expect(ActionPlan([typed]).needsConfirmation)
        #expect(ActionPlan([bound]).needsConfirmation)
        #expect(ActionPlan([typed]).confirmationMessage(appName: "Notes") == "Notes wants to run the Shortcut “Log” with “milk”.")
    }

    @Test func rateLimitsPerMiniAppAndPerAction() {
        var limiter = ActionRateLimiter(perApp: 5, perAction: 3, window: 60)
        let start = Date(timeIntervalSince1970: 1_000)
        let allowed1 = limiter.allow(["a", "a", "a"], app: "x", now: start)
        #expect(allowed1)
        let allowed2 = limiter.allow(["a"], app: "x", now: start)
        #expect(!allowed2)
        let allowed3 = limiter.allow(["b", "c"], app: "x", now: start)
        #expect(allowed3)
        let allowed4 = limiter.allow(["d"], app: "x", now: start)
        #expect(!allowed4)
        let allowed5 = limiter.allow(["a"], app: "y", now: start)
        #expect(allowed5)
        // A refused request records nothing; after the window everything is allowed again.
        let allowed6 = limiter.allow(["a", "a", "a"], app: "x", now: start.addingTimeInterval(61))
        #expect(allowed6)
    }

    @Test func journalFindsOnlyTheSameMiniAppsEntries() {
        let journal = ActionJournal(url: Fixtures.temporaryDirectory().appending(path: "journal.json"))
        journal.append(ActionJournalEntry(appID: "water", action: "health.logWater", kind: .health, identifiers: ["1"]))
        journal.append(ActionJournalEntry(appID: "coffee", action: "health.logCaffeine", kind: .health, identifiers: ["2"]))
        journal.append(ActionJournalEntry(appID: "water", action: "calendar.createEvent", kind: .event, identifiers: ["3"]))
        let last = journal.last(app: "water", kind: .health)
        #expect(last?.identifiers == ["1"])
        journal.remove(last!.id)
        #expect(journal.last(app: "water", kind: .health) == nil)
        #expect(journal.last(app: "coffee", kind: .health)?.identifiers == ["2"])
        journal.removeAll(app: "water")
        #expect(journal.entries().map(\.appID) == ["coffee"])
    }
}

struct MiniAppStateTests {
    let specs: [String: MiniAppStateSpec] = [
        "count": MiniAppStateSpec(kind: .number, initial: .number(2), min: 0, max: 5),
        "glasses": MiniAppStateSpec(kind: .number, daily: true),
        "note": MiniAppStateSpec(kind: .text),
        "done": MiniAppStateSpec(kind: .flag),
        "items": MiniAppStateSpec(kind: .list),
    ]

    @Test func appliesActionsWithinBounds() throws {
        var record = MiniAppStateRecord()
        try record.apply("state.increment", ["state": .text("count"), "by": .number(10)], specs: specs)
        #expect(record.values["count"] == .number(5))
        try record.apply("state.setNumber", ["state": .text("count"), "value": .number(-3)], specs: specs)
        #expect(record.values["count"] == .number(0))
        try record.apply("state.toggle", ["state": .text("done")], specs: specs)
        #expect(record.values["done"] == .flag(true))
        try record.apply("state.append", ["state": .text("items"), "text": .text("Milk")], specs: specs)
        try record.apply("state.append", ["state": .text("items"), "text": .text("Eggs")], specs: specs)
        try record.apply("state.removeLast", ["state": .text("items")], specs: specs)
        #expect(record.values["items"] == .list(["Milk"]))
        try record.apply("state.reset", ["state": .text("count")], specs: specs)
        #expect(record.values["count"] == .number(2))
        let copy = record
        #expect(throws: ActionFailure.self) {
            var record = copy
            try record.apply("state.toggle", ["state": .text("count")], specs: specs)
        }
        #expect(throws: ActionFailure.self) {
            var record = copy
            try record.apply("state.increment", ["state": .text("ghost")], specs: specs)
        }
    }

    @Test func pointsAndDailyReset() throws {
        let calendar = Calendar(identifier: .gregorian)
        let morning = Fixtures.date("2026-12-12T08:00:00Z")
        var record = MiniAppStateRecord()
        try record.apply("state.increment", ["state": .text("glasses"), "by": .number(3)], specs: specs, now: morning, calendar: calendar)
        try record.apply("state.append", ["state": .text("items"), "text": .text("Milk")], specs: specs, now: morning, calendar: calendar)
        let points = record.points(specs: specs, now: morning, calendar: calendar)
        #expect(points["state.glasses"]?.value == .number(3))
        #expect(points["state.glasses"]?.expiredValue == .number(0))
        #expect(points["state.count"]?.value == .number(2))
        #expect(points["state.done"]?.value == .number(0))
        #expect(points["state.items"]?.value == .text("Milk"))
        #expect(points["state.items.count"]?.value == .number(1))
        let tomorrow = morning.addingTimeInterval(86_400)
        #expect(record.value("glasses", spec: specs["glasses"]!, now: tomorrow, calendar: calendar) == .number(0))
        #expect(record.value("items", spec: specs["items"]!, now: tomorrow, calendar: calendar) == .list(["Milk"]))
    }

    @Test func storeRoundTripsPerMiniApp() throws {
        let store = MiniAppStateStore(directory: Fixtures.temporaryDirectory())
        var record = MiniAppStateRecord()
        try record.apply("state.setText", ["state": .text("note"), "text": .text("Hello")], specs: specs)
        try store.save(record, for: "notes")
        #expect(store.load("notes") == record)
        #expect(store.load("other") == MiniAppStateRecord())
        store.remove("notes")
        #expect(store.load("notes") == MiniAppStateRecord())
        let snapshot = DataSnapshot().with(state: record, specs: specs)
        #expect(DataContext(snapshot: snapshot).value(for: "state.note") == .text("Hello"))
    }
}
