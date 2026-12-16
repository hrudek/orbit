import Foundation
import Testing

final class FakeOnDeviceModel: OnDeviceLanguageModel, @unchecked Sendable {
    private let lock = NSLock()
    let availability: OnDeviceAvailability
    private var drafts: [String]
    private let picks: [String]?
    private(set) var calls: [(instructions: String, prompt: String, schema: OnDeviceDraftSchema)] = []
    private(set) var pickCalls: [(prompt: String, choices: [String])] = []

    init(_ drafts: [String] = [], picks: [String]? = [], availability: OnDeviceAvailability = .available) {
        self.drafts = drafts
        self.picks = picks
        self.availability = availability
    }

    func pick(instructions: String, prompt: String, choices: [String], limit: Int) async throws -> [String] {
        try lock.withLock {
            pickCalls.append((prompt, choices))
            guard let picks else { throw AIError.guardrail }
            return Array(picks.prefix(limit))
        }
    }

    func draft(instructions: String, prompt: String, schema: OnDeviceDraftSchema) async throws -> String {
        lock.withLock {
            calls.append((instructions, prompt, schema))
            return drafts.isEmpty ? "{}" : drafts.removeFirst()
        }
    }
}

enum OnDeviceFixtures {
    static let stepsDraft = """
    {"name": "Schritte heute", "symbol": "figure.walk", "tint": "green", "summary": "Dein Tagesziel",
     "blocks": [{"kind": "title", "text": "Heute", "key": "none"},
                {"kind": "ring", "text": "Schritte", "key": "health.steps.today"},
                {"kind": "value", "text": "Wochentag", "key": "date.now"}]}
    """

    static let fiveWidgets = """
    {"formatVersion": 1, "id": "schritte", "name": "Schritte", "symbol": "figure.walk", "tint": "green", "version": 3,
     "dataBindings": ["health.steps.today", "health.steps.goal"],
     "layout": {"type": "vstack", "children": [{"type": "ring", "value": "health.steps.today", "goal": "health.steps.goal"},
                                               {"type": "text", "text": "{health.steps.today:number} Schritte"}]},
     "widgets": {"systemSmall": {"type": "ring", "value": "health.steps.today", "goal": "health.steps.goal"},
                 "systemMedium": {"type": "text", "text": "{health.steps.today:number} Schritte"},
                 "systemLarge": {"type": "text", "text": "Heute {health.steps.today:number}"},
                 "accessoryCircular": {"type": "gauge", "value": "health.steps.today", "goal": "health.steps.goal"},
                 "accessoryRectangular": {"type": "text", "text": "{health.steps.today:number} Schritte"}}}
    """
}

struct AIProviderSelectionTests {
    @Test func picksTheProviderOrSaysWhyNot() {
        #expect(AIProviderSelection.resolve(preferred: .deepseek, hasKey: { $0 == .deepseek }, onDevice: .available) == .success(.deepseek))
        #expect(AIProviderSelection.resolve(preferred: .anthropic, hasKey: { _ in false }, onDevice: .available) == .success(.appleIntelligence))
        #expect(AIProviderSelection.resolve(preferred: .anthropic, hasKey: { _ in false }, onDevice: .deviceNotEligible)
            == .failure(.missingKey(.anthropic)))
        #expect(AIProviderSelection.resolve(preferred: .appleIntelligence, hasKey: { _ in true }, onDevice: .appleIntelligenceNotEnabled)
            == .failure(.onDeviceUnavailable(.appleIntelligenceNotEnabled)))
        #expect(AIProviderSelection.resolve(preferred: .appleIntelligence, hasKey: { _ in true }, onDevice: .available)
            == .success(.appleIntelligence))
    }

    @Test func factoryBuildsTheOnDeviceProviderWithoutAKey() throws {
        let factory = AIProviderFactory(keys: FakeKeyStore(), schema: ["type": "object"], onDevice: FakeOnDeviceModel())
        #expect(try factory.resolve(.anthropic).get() == .appleIntelligence)
        #expect(try factory.provider(.appleIntelligence, model: "") is OnDeviceProvider)
        #expect(throws: AIError.missingKey(.deepseek)) { try factory.modelListing(.deepseek) }
    }

    @Test func unavailableErrorsGiveTheReason() {
        #expect(AIError.onDeviceUnavailable(.modelNotReady).errorDescription == OnDeviceAvailability.modelNotReady.reason)
        #expect(AIError.onDeviceUnavailable(.available).errorDescription == "Apple Intelligence is not available right now.")
    }
}

struct CompactPromptTests {
    let prompt = CompactPrompt(bindings: CompactBinding.catalog, fallbackKeys: CompactBinding.fallbackKeys)

    @Test(arguments: [
        ("Zeig mir bitte wie lange ich letzte Nacht geschlafen habe", ["sleep"]),
        ("Zeig meinen Schlaf der letzten Nacht", ["sleep"]),
        ("Show how long I slept last night", ["sleep"]),
        ("Gewicht und BMI im Verlauf", ["bodyMass", "bodyMassIndex"]),
        ("Show my weight and my BMI", ["bodyMass", "bodyMassIndex"]),
        ("Wie viele Kalorien habe ich heute verbrannt?", ["activeEnergyBurned"]),
        ("Herzfrequenz, Ruhepuls und HRV", ["heartRate", "restingHeartRate", "heartRateVariabilitySDNN"]),
        ("Meine Schritte als Ring", ["steps"]),
        ("A ring with my steps today", ["steps"]),
        ("Wie viel Wasser habe ich getrunken?", ["dietaryWater"]),
        ("Mein Blutdruck", ["bloodPressureSystolic", "bloodPressureDiastolic"]),
        ("Minutes of mindfulness this week", ["mindfulSession"]),
        ("Herzfrequenzvariabilität heute", ["heartRateVariabilitySDNN"]),
        ("Wie viel Kaffee habe ich getrunken?", ["dietaryCaffeine"]),
        ("Herzfrequenz beim Laufen", ["heartRate"]),
        ("How many calories did I eat today?", ["dietaryEnergyConsumed"]),
        ("Wie viele Kalorien habe ich gegessen?", ["dietaryEnergyConsumed"]),
        ("Essential stats: steps and sleep", ["steps", "sleep"]),
        ("Ich esse gesund – zeig meine Schritte", ["dietaryEnergyConsumed", "dietaryProtein", "steps"]),
        ("Heart rate after eating", ["heartRate", "restingHeartRate"]),
        ("Wie viele Kalorien habe ich beim Laufen verbrannt?", ["activeEnergyBurned"]),
        ("Zeig meine Übelkeit", ["nausea"]),
        ("Show my nausea", ["nausea"]),
    ])
    func namesTheRequestedTypes(request: String, expected: [String]) {
        let named = prompt.namedTypes(in: request)
        #expect(Array(named.prefix(expected.count)) == expected, "\(request): \(named)")
    }

    @Test(arguments: [
        ("Zeig mir Atemstörungen im Schlaf und Umgebungslautstärke", ["sleep", "appleSleepingBreathingDisturbances", "environmentalAudioExposure", "sleepApneaEvent", "appleSleepingWristTemperature"]),
        ("Herzfrequenz, Ruhepuls und HRV", ["heartRate", "restingHeartRate", "heartRateVariabilitySDNN", "highHeartRateEvent", "lowHeartRateEvent"]),
        ("Mein Körperfettanteil und Taillenumfang", ["bodyFatPercentage", "waistCircumference"]),
        ("Zeig meine Gehgeschwindigkeit und Schrittlänge", ["steps", "walkingSpeed", "walkingStepLength", "runningStrideLength"]),
        ("Kopfschmerzen und Übelkeit diese Woche", ["headache", "nausea"]),
        ("Wie viel Koffein und Zucker hatte ich?", ["dietaryCaffeine", "dietarySugar"]),
        ("Blutdruck und Blutsauerstoff", ["bloodPressureSystolic", "bloodPressureDiastolic", "oxygenSaturation"]),
        ("Zeit im Tageslicht und Stehzeit", ["timeInDaylight", "appleStandTime"]),
        ("Bau mir eine Test-App für meinen Schlaf", ["sleep", "sleepApneaEvent", "appleSleepingWristTemperature", "appleSleepingBreathingDisturbances"]),
        ("Falls vorhanden, zeig mir meine Schritte", ["steps", "stepCount"]),
        ("Show my weight over time", ["bodyMass"]),
        ("Show my headache and nausea", ["headache", "nausea"]),
        ("Zeig mein Gewicht für zwei Profile", ["bodyMass"]),
        ("Show me a weight chart for spotting trends", ["bodyMass"]),
    ])
    func namesTheSameTypesAsTheGermanTitlesDid(request: String, expected: [String]) {
        #expect(prompt.namedTypes(in: request) == expected, "\(request)")
    }

    @Test(arguments: ["Zeig mir bitte wie lange ich letzte Nacht geschlafen habe", "Gewicht und BMI im Verlauf",
                      "Etwas Schönes für meinen Tag"])
    func fillerWordsNameNothingElse(request: String) {
        let named = prompt.namedTypes(in: request)
        #expect(!named.contains { ["lossOfTaste", "prolongedMenstrualPeriods", "bleedingAfterPregnancy", "bleedingAfterMenopause"].contains($0) },
                "\(request): \(named)")
        #expect(named.count <= 2, "\(request): \(named)")
    }

    @Test func planTakesUpToThreeKeysPerTypeAndDateNow() {
        let keys = prompt.plan(for: "Heart rate today", types: ["heartRate", "restingHeartRate"]).bindings.map(\.key)
        let perType = Dictionary(grouping: keys.dropLast()) { $0.split(separator: ".")[1] }
        #expect(perType.count == 2)
        #expect(perType.values.allSatisfy { $0.count <= CompactPrompt.maxKeysPerType })
        #expect(keys.first == "health.heartRate.todayAvg")
        #expect(keys.last == DataKey.dateNow)
        #expect(prompt.plan(for: "Herzfrequenz heute", types: ["heartRate"]).bindings.first?.key == "health.heartRate.todayAvg")
    }

    @Test func planOffersTheFallbackKeysWithoutTypes() {
        let keys = prompt.plan(for: "Etwas Schönes", types: []).bindings.map(\.key)
        #expect(keys == CompactBinding.fallbackKeys + [DataKey.dateNow])
    }

    @Test func coversTheWholeCatalog() {
        #expect(prompt.bindings.allSatisfy { DataCatalog.binding(for: $0.key)?.kind == $0.kind })
        #expect(prompt.types.count > 150)
        #expect(DataTopic.all.flatMap(\.types).allSatisfy(prompt.types.contains))
    }

    @Test func staysUnderItsSizeBound() {
        let many = (0..<500).map { CompactBinding(key: "health.metric\($0 / 3).k\($0)", kind: .number, display: .count,
                                                   title: String(repeating: "Gesundheit Messwert ", count: 10)) }
        let plan = CompactPrompt(bindings: many, fallbackKeys: []).plan(for: "", types: ["metric0", "metric1", "metric2"])
        #expect(plan.instructions.count <= CompactPrompt.maxCharacters)
        #expect(plan.bindings.count <= CompactPrompt.maxBindings)
        #expect(!plan.bindings.isEmpty)
    }
}

struct OnDeviceProviderTests {
    let compact = CompactPrompt(bindings: CompactBinding.catalog, fallbackKeys: CompactBinding.fallbackKeys)
    let prompt = MiniAppPrompt(formatDocument: "FORMAT", schema: ["type": "object"])

    @Test func draftBecomesAValidManifest() async throws {
        let model = FakeOnDeviceModel([OnDeviceFixtures.stepsDraft])
        let generator = MiniAppGenerator(provider: OnDeviceProvider(model: model, prompt: compact), prompt: prompt, maxRepairs: 1)
        let manifest = try await generator.generate(MiniAppRequest(instruction: "Meine Schritte als Ring", target: .new(existingIDs: [])))
        #expect(manifest.id == "schritte-heute")
        #expect(manifest.dataBindings == [DataKey.stepsToday, DataKey.dateNow, DataKey.stepsGoal])
        #expect(manifest.widgets.families.count == 2)
        #expect(model.calls.count == 1)
        #expect(model.calls[0].instructions.count <= CompactPrompt.maxCharacters)
        #expect(!model.calls[0].instructions.contains("FORMAT"))
        #expect(model.calls[0].schema.keys.contains(DataKey.stepsToday))
    }

    @Test func repairSendsTheLastDraftAndItsProblems() async throws {
        let broken = OnDeviceFixtures.stepsDraft.replacingOccurrences(of: #""text": "Heute""#, with: #""text": "Heute {weather.today}""#)
        let model = FakeOnDeviceModel([broken, OnDeviceFixtures.stepsDraft])
        let generator = MiniAppGenerator(provider: OnDeviceProvider(model: model, prompt: compact), prompt: prompt, maxRepairs: 1)
        _ = try await generator.generate(MiniAppRequest(instruction: "Schritte", target: .new(existingIDs: [])))
        #expect(model.calls.count == 2)
        #expect(model.calls[1].prompt.contains("Your previous draft"))
        #expect(model.calls[1].prompt.contains("weather.today"))
    }

    @Test func givesUpAfterOneRepair() async {
        let broken = OnDeviceFixtures.stepsDraft.replacingOccurrences(of: #""text": "Heute""#, with: #""text": "Heute {weather.today}""#)
        let model = FakeOnDeviceModel([broken, broken, OnDeviceFixtures.stepsDraft])
        let generator = MiniAppGenerator(provider: OnDeviceProvider(model: model, prompt: compact), prompt: prompt, maxRepairs: 1)
        await #expect(throws: AIError.self) {
            try await generator.generate(MiniAppRequest(instruction: "Schritte", target: .new(existingIDs: [])))
        }
        #expect(model.calls.count == 2)
    }

    @Test func refusesWhenUnavailable() async {
        let provider = OnDeviceProvider(model: FakeOnDeviceModel(availability: .modelNotReady), prompt: compact)
        await #expect(throws: AIError.onDeviceUnavailable(.modelNotReady)) {
            try await provider.reply(to: AIConversation(system: "", turns: [.user("Schritte")],
                                                        request: MiniAppRequest(instruction: "Schritte", target: .new(existingIDs: []))))
        }
        await #expect(throws: AIError.onDeviceUnavailable(.modelNotReady)) { try await provider.testConnection() }
    }

    @Test func unitValuesAndGoalsFollowTheCatalog() throws {
        let draft = """
        {"name": "Aktivität", "symbol": "flame", "tint": "red", "summary": "",
         "blocks": [{"kind": "ring", "text": "Bewegen", "key": "health.activity.move"},
                    {"kind": "value", "text": "Schlaf", "key": "health.sleep.asleep"},
                    {"kind": "ring", "text": "Ruhepuls", "key": "health.restingHeartRate.latest"}]}
        """
        let bindings = Dictionary(compact.bindings.map { ($0.key, $0) }) { a, _ in a }
        let converted = OnDeviceDraft.manifest(from: try JSONValue.decode(Data(draft.utf8)), bindings: bindings)
        let manifest = try ManifestExtractor.manifest(from: String(decoding: try converted.encoded(), as: UTF8.self)).get()
        #expect(MiniAppGenerator.issues(in: manifest, format: .layout) == [])
        #expect(manifest.dataBindings.contains("health.activity.moveGoal"))
        let json = String(decoding: try manifest.encoded(), as: UTF8.self).filter { !$0.isWhitespace }
        #expect(json.contains(#""format":"unit""#))
        #expect(!json.contains(#""value":"health.restingHeartRate.latest","goal""#))
    }

    @Test func refusesToEditAManifestTooLargeForTheDevice() async throws {
        let model = FakeOnDeviceModel([OnDeviceFixtures.stepsDraft])
        let generator = MiniAppGenerator(provider: OnDeviceProvider(model: model, prompt: compact), prompt: prompt, maxRepairs: 1)
        var large = try Fixtures.stepsManifest()
        large.summary = String(repeating: "Viel Text ", count: CompactPrompt.maxPromptCharacters / 10)
        await #expect(throws: AIError.tooLargeToEditOnDevice) {
            try await generator.generate(MiniAppRequest(instruction: "Mach es blau", current: large, target: .replace(id: large.id, version: 1)))
        }
        await #expect(throws: AIError.contextTooLong) {
            try await generator.generate(MiniAppRequest(instruction: String(repeating: "Schritte ", count: 1_000), target: .new(existingIDs: [])))
        }
        #expect(model.calls.isEmpty)
    }

    @Test func picksTypesWithTheModelAfterTheNamedOnes() async throws {
        let model = FakeOnDeviceModel([OnDeviceFixtures.stepsDraft], picks: ["heartRate", "unknownType"])
        let provider = OnDeviceProvider(model: model, prompt: compact)
        #expect(try await provider.types(for: "Wie viele Kalorien habe ich heute verbrannt?")
            == ["activeEnergyBurned", "basalEnergyBurned", "heartRate"])
        #expect(model.pickCalls.first?.choices.contains("sleep") == true)
        #expect(try await provider.types(for: "Etwas für meinen Morgen") == ["heartRate"])
    }

    @Test func fallsBackToTheNamedTypesWhenPickingFails() async throws {
        let model = FakeOnDeviceModel(picks: nil)
        let provider = OnDeviceProvider(model: model, prompt: compact)
        #expect(try await provider.types(for: "Show how long I slept last night") == ["sleep"])
        #expect(model.pickCalls.count == 1)
    }

    @Test func skipsPickingWhenTheRequestNamesEnough() async throws {
        let model = FakeOnDeviceModel()
        _ = try await OnDeviceProvider(model: model, prompt: compact).types(for: "Herzfrequenz, Ruhepuls und HRV")
        #expect(model.pickCalls.isEmpty)
    }

    @Test func editKeepsEveryWidgetAndPart() async throws {
        let original = try ManifestExtractor.manifest(from: OnDeviceFixtures.fiveWidgets).get()
        let blue = #"{"name": "Schritte", "symbol": "figure.walk", "tint": "blue", "summary": "", "blocks": []}"#
        let model = FakeOnDeviceModel([blue])
        let generator = MiniAppGenerator(provider: OnDeviceProvider(model: model, prompt: compact), prompt: prompt, maxRepairs: 1)
        let manifest = try await generator.generate(MiniAppRequest(instruction: "Mach es blau", current: original,
                                                                   target: .replace(id: original.id, version: original.version)))
        #expect(manifest.widgets == original.widgets)
        #expect(manifest.widgets.families.count == 5)
        #expect(manifest.layout == original.layout)
        #expect(manifest.tint != original.tint)
        #expect(model.calls[0].schema.minBlocks == 0)
        #expect(model.calls[0].prompt.contains("Change: Mach es blau"))
        #expect(!model.calls[0].prompt.contains("systemLarge"))
    }

    @Test func editAddsOnlyNewParts() async throws {
        let original = try ManifestExtractor.manifest(from: OnDeviceFixtures.fiveWidgets).get()
        let draft = """
        {"name": "Schritte", "symbol": "figure.walk", "tint": "green", "summary": "",
         "blocks": [{"kind": "ring", "text": "Schritte", "key": "health.steps.today"},
                    {"kind": "value", "text": "Schlaf", "key": "health.sleep.asleep"}]}
        """
        let model = FakeOnDeviceModel([draft], picks: ["sleep"])
        let generator = MiniAppGenerator(provider: OnDeviceProvider(model: model, prompt: compact), prompt: prompt, maxRepairs: 1)
        let manifest = try await generator.generate(MiniAppRequest(instruction: "Zeig auch meinen Schlaf", current: original,
                                                                   target: .replace(id: original.id, version: original.version)))
        #expect(manifest.widgets == original.widgets)
        #expect(manifest.dataBindings == original.dataBindings + ["health.sleep.asleep"])
        let layout = String(decoding: try JSONEncoder().encode(manifest.layout), as: UTF8.self)
        #expect(layout.contains("health.sleep.asleep"))
    }

    @Test func refusesAnEditItCannotApply() async throws {
        let original = try ManifestExtractor.manifest(from: OnDeviceFixtures.fiveWidgets).get()
        let same = #"{"name": "Schritte", "symbol": "figure.walk", "tint": "green", "summary": "", "blocks": []}"#
        let generator = MiniAppGenerator(provider: OnDeviceProvider(model: FakeOnDeviceModel([same]), prompt: compact),
                                         prompt: prompt, maxRepairs: 1)
        await #expect(throws: AIError.tooComplexOnDevice) {
            try await generator.generate(MiniAppRequest(instruction: "Tausch die Reihenfolge", current: original,
                                                        target: .replace(id: original.id, version: original.version)))
        }
    }

    @Test func budgetCountsTheRepairRound() async throws {
        let broken = OnDeviceFixtures.stepsDraft.replacingOccurrences(
            of: #""text": "Heute""#, with: "\"text\": \"\(String(repeating: "x", count: CompactPrompt.maxPromptCharacters)) {weather.today}\"")
        let model = FakeOnDeviceModel([broken, OnDeviceFixtures.stepsDraft])
        let generator = MiniAppGenerator(provider: OnDeviceProvider(model: model, prompt: compact), prompt: prompt, maxRepairs: 1)
        await #expect(throws: AIError.contextTooLong) {
            try await generator.generate(MiniAppRequest(instruction: "Schritte", target: .new(existingIDs: [])))
        }
        #expect(model.calls.count == 1)
    }

    @Test func idsAreValidForAnyName() {
        #expect(OnDeviceDraft.id(for: "Größe & Gewicht") == "grosse-gewicht")
        #expect(OnDeviceDraft.id(for: "💧") == "mini-app")
    }
}
