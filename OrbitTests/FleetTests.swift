import Foundation
import Testing

private let now = Fixtures.date("2026-12-27T21:35:00Z")
private let english = Locale(identifier: "en_US")

private func report(checked: String = "2026-12-27T21:30:00Z", _ machines: JSONValue...) -> JSONValue {
    ["available": true, "checked": .string(checked), "machines": .array(machines)]
}

private func machine(_ json: JSONValue) throws -> FleetMachine {
    try #require(FleetMachine(json: json))
}

private func status(_ json: JSONValue, stale: Bool = false) throws -> FleetStatus {
    FleetStatus(try machine(json), stale: stale, now: now)
}

@Suite("Fleet report")
struct FleetReportTests {
    @Test func decodesTheContract() throws {
        let json = try JSONValue.decode(Data(#"""
        {"available": true, "checked": "2026-12-27T21:30:00Z", "machines": [{
          "id": "studio-laptop", "name": "Studio", "kind": "laptop", "model": "Fieldbook", "os": "Linux", "picture": "fieldbook-0123456789ab",
          "online": true, "lastSeen": "2026-12-27T21:30:00.250Z",
          "tailscale": {"state": "on", "version": "1.106.4", "updateAvailable": true}, "ssh": "on",
          "login": {"host": "studio.example.net", "port": 2222, "user": "sam"},
          "t3": {"state": "running", "version": "0.1.16"},
          "metrics": {"cpu": 0.14, "memory": 0.61, "disk": 1, "uptimeSeconds": 262920, "temperatureC": 48,
                      "battery": 0.83, "charging": true},
          "services": [{"name": "Docker", "state": "on", "detail": "12 containers"}],
          "issues": [{"level": "warning", "text": "Disk 91% full"}, {"level": "critical", "text": "Backup failed"}]}]}
        """#.utf8))
        let fleet = try #require(Fleet(json: json))
        #expect(fleet.checked == Fixtures.date("2026-12-27T21:30:00Z"))
        let laptop = try #require(fleet.machines.first)
        #expect(laptop.name == "Studio")
        #expect(laptop.kind == .laptop)
        #expect(laptop.picture == "fieldbook-0123456789ab")
        #expect(laptop.online == true)
        #expect(laptop.lastSeen != nil)
        #expect(laptop.tailscale == .init(state: .on, version: "1.106.4", updateAvailable: true))
        #expect(laptop.ssh == .on)
        #expect(laptop.login == .init(host: "studio.example.net", port: 2222, user: "sam"))
        #expect(laptop.t3 == .init(state: .running, version: "0.1.16"))
        #expect(laptop.metrics == .init(cpu: 0.14, memory: 0.61, disk: 1, uptime: 262_920, temperature: 48, battery: 0.83, charging: true))
        #expect(laptop.services == [.init(name: "Docker", state: .on, detail: "12 containers")])
        #expect(laptop.issues.map(\.text) == ["Backup failed", "Disk 91% full"])
    }

    @Test func toleratesUnknownFieldsKindsAndStates() throws {
        let fleet = try #require(Fleet(json: report(
            ["id": "a", "kind": "mainframe", "online": "maybe", "tailscale": ["state": "paused"], "ssh": 3,
             "login": ["host": "", "port": 70_000, "user": 7], "t3": ["state": "updating"], "metrics": ["cpu": "high", "disk": 1.4], "services": [["state": "on"], ["name": "Web"]],
             "issues": [["level": "notice", "text": "Hello"], ["level": "critical"]], "color": "red"],
            ["kind": "laptop"], "not a machine", ["id": "a", "kind": "pi"])))
        #expect(fleet.machines.count == 1)
        let first = try #require(fleet.machines.first)
        #expect(first.name == "a")
        #expect(first.kind == .server)
        #expect(first.online == nil)
        #expect(first.tailscale?.state == .unknown)
        #expect(first.ssh == .unknown)
        #expect(first.login == .init())
        #expect(first.t3?.state == .unknown)
        #expect(first.metrics == .init(disk: 1))
        #expect(first.services == [.init(name: "Web", state: .unknown)])
        #expect(first.issues == [.init(critical: false, text: "Hello")])
    }

    @Test func isNoFleetWithoutAReport() {
        #expect(Fleet(json: ["available": false]) == nil)
        #expect(Fleet(json: ["available": true, "machines": [["id": "a"]]]) == nil)
        #expect(Fleet(json: report()) == nil)
        #expect(Fleet(json: "text") == nil)
    }

    @Test func isStaleAfterTenMinutes() throws {
        let fleet = try #require(Fleet(json: report(["id": "a"])))
        #expect(!fleet.isStale(at: fleet.checked.addingTimeInterval(600)))
        #expect(fleet.isStale(at: fleet.checked.addingTimeInterval(601)))
        #expect(fleet.isStale(at: fleet.checked.addingTimeInterval(-601)))
    }

    @Test func countsTheMachinesThatNeedAttention() throws {
        let warning: JSONValue = [["level": "warning", "text": "Restart required"], ["level": "warning", "text": "/tmp 81% full"]]
        let critical: JSONValue = [["level": "critical", "text": "Unreachable"]]
        let one = try #require(Fleet(json: report(["id": "a", "online": true, "issues": warning], ["id": "b", "online": true],
                                                  ["id": "p", "kind": "phone", "online": false, "issues": critical])))
        #expect(one.attention?.text == "1 needs attention")
        #expect(one.attention?.critical == false)
        let offline = try #require(Fleet(json: report(["id": "a", "online": false], ["id": "p", "kind": "phone", "online": false], ["id": "c"])))
        #expect(offline.attention?.text == "1 needs attention")
        #expect(offline.attention?.critical == false)
        let two = try #require(Fleet(json: report(["id": "a", "online": true, "issues": warning], ["id": "b", "online": true, "issues": critical])))
        #expect(two.attention?.text == "2 need attention")
        #expect(two.attention?.critical == true)
        #expect(try #require(Fleet(json: report(["id": "b", "online": true]))).attention == nil)
    }

    @Test func anOfflineFoldableIsAPhoneAndNeedsNoAttention() throws {
        let fleet = try #require(Fleet(json: report(["id": "fold", "kind": "foldable", "online": false], ["id": "a", "online": true])))
        #expect(fleet.attention == nil)
        #expect(fleet.ordered.map(\.id) == ["a", "fold"])
    }

    @Test func machinesThatNeedAttentionComeFirstAndPhonesLast() throws {
        let warning: JSONValue = [["level": "warning", "text": "Restart required"]]
        let critical: JSONValue = [["level": "critical", "text": "Backup failed"]]
        let fleet = try #require(Fleet(json: report(
            ["id": "phone", "kind": "phone", "online": false], ["id": "fine", "online": true], ["id": "warning", "online": true, "issues": warning],
            ["id": "unknown"], ["id": "offline", "online": false, "issues": critical], ["id": "critical", "online": true, "issues": critical],
            ["id": "warning2", "issues": warning], ["id": "critical2", "online": true, "issues": critical])))
        #expect(fleet.ordered.map(\.id) == ["critical", "critical2", "offline", "warning", "warning2", "fine", "unknown", "phone"])
        #expect(fleet.ordered(by: .problems) == fleet.ordered)
        #expect(fleet.ordered(by: .name).map(\.id) == fleet.machines.map(\.id).sorted())
        #expect(fleet.entries(in: [], networkFirst: false).map(\.id) == fleet.ordered.map { .machine($0.id) })
        let order = ["fine", "gone", "phone", "critical", "warning", "unknown", "offline"].map(FleetEntry.ID.machine)
        #expect(fleet.entries(in: order, networkFirst: false).map(\.id)
            == ["fine", "phone", "critical", "warning", "unknown", "offline", "critical2", "warning2"].map(FleetEntry.ID.machine))
    }

    @Test func aSearchReadsNameModelSystemAndKind() throws {
        let laptop = try machine(["id": "studio-one", "kind": "laptop", "model": "Fieldbook 14", "os": "Linux 7.0"])
        for query in ["", "STUDIO", " fieldbook ", "linux", "laptop"] { #expect(laptop.matches(query), "\(query)") }
        #expect(!laptop.matches("cloud"))
    }

    @Test func demoCoversEveryKindAndLevel() throws {
        let fleet = try #require(Fleet(json: FleetDemo.report(now: now)))
        #expect(Set(fleet.machines.map(\.kind)) == Set(FleetMachine.Kind.allCases))
        let levels = fleet.machines.map { FleetStatus($0, stale: false, now: now).level }
        for level in [FleetStatus.Level.online, .warning, .critical, .offline] { #expect(levels.contains(level)) }
        #expect(!fleet.isStale(at: now))
    }
}

@Suite("Fleet status line")
struct FleetStatusTests {
    @Test func problemsComeFirstAndTheMostSeriousWins() throws {
        #expect(try status(["id": "a", "online": true, "tailscale": ["state": "on"],
                            "issues": [["level": "warning", "text": "Disk 91% full"], ["level": "critical", "text": "Backup failed"]]])
            == .init(level: .critical, line: "Backup failed · +1", symbol: "exclamationmark.octagon.fill"))
        #expect(try status(["id": "a", "online": true, "issues": [["level": "warning", "text": "Restart required"]]])
            == .init(level: .warning, line: "Restart required", symbol: "exclamationmark.triangle.fill"))
        let unknown = try status(["id": "a", "issues": [["level": "warning", "text": "Restart required"]]])
        #expect(unknown == .init(level: .warning, line: "Restart required", symbol: "exclamationmark.triangle.fill"))
        #expect(!unknown.level.title.contains("Online"))
    }

    @Test func aLongIssueIsCutAtItsColon() throws {
        #expect(try status(["id": "a", "online": true, "issues": [["level": "warning", "text": "5 failed units: a, b, c +2"]]]).line
            == "5 failed units")
        #expect(try status(["id": "a", "online": true, "issues": [["level": "warning", "text": "5 failed units: a, b, c +2"],
                                                                   ["level": "warning", "text": "Restart required"],
                                                                   ["level": "warning", "text": "/tmp 81% full"]]]).line
            == "5 failed units · +2")
        #expect(try status(["id": "a", "online": true, "issues": [["level": "warning", "text": "Backup due at 21:30"]]]).line
            == "Backup due at 21:30")
    }

    @Test func offlineComesBeforeTheIssues() throws {
        #expect(try status(["id": "a", "online": false, "lastSeen": "2026-12-27T18:35:00Z",
                            "issues": [["level": "warning", "text": "Restart required"]]])
            == .init(level: .offline, line: "Offline · 3 hr ago", symbol: "wifi.slash"))
        #expect(try status(["id": "a", "online": false]) == .init(level: .offline, line: "Offline", symbol: "wifi.slash"))
        #expect(try status(["id": "a", "online": false, "issues": [["level": "critical", "text": "Unreachable"]]])
            == .init(level: .offline, line: "Offline", symbol: "wifi.slash"))
    }

    @Test func anOfflinePhoneIsNeverAProblem() throws {
        #expect(try status(["id": "p", "kind": "phone", "online": false, "lastSeen": "2026-12-27T21:15:00Z",
                            "issues": [["level": "critical", "text": "Unreachable"]]])
            == .init(level: .offline, line: "Offline · 20 min ago", symbol: "wifi.slash"))
    }

    @Test func healthyMachinesNameTheirConnections() throws {
        #expect(try status(["id": "a", "online": true, "tailscale": ["state": "on"], "t3": ["state": "running"]])
            == .init(level: .online, line: "Tailscale · T3", symbol: "point.3.connected.trianglepath.dotted"))
        #expect(try status(["id": "a", "online": true, "tailscale": ["state": "off"], "t3": ["state": "installed"]]).line
            == "Tailscale off · T3 off")
        #expect(try status(["id": "a", "online": true, "tailscale": ["state": "unknown"], "t3": ["state": "missing"]]).line
            == "Online")
        #expect(try status(["id": "a", "online": true, "tailscale": ["state": "unknown"], "t3": ["state": "running"]]).line
            == "Online · T3")
        #expect(try status(["id": "a", "tailscale": ["state": "unknown"]]).line == "State unknown")
        #expect(try status(["id": "a", "online": true]).line == "Online")
        #expect(try status(["id": "a"]) == .init(level: .unknown, line: "State unknown", symbol: "questionmark.circle"))
    }

    @Test func aStaleReportNeverReadsAsCurrent() throws {
        #expect(try status(["id": "a", "online": true, "lastSeen": "2026-12-27T21:05:00Z", "tailscale": ["state": "on"]], stale: true)
            == .init(level: .stale, line: "Seen 30 min ago", symbol: "clock"))
        #expect(try status(["id": "a", "online": true], stale: true).line == "State unknown")
        #expect(try status(["id": "a", "online": true, "issues": [["level": "critical", "text": "Backup failed"]]], stale: true)
            == .init(level: .stale, line: "Backup failed", symbol: "exclamationmark.octagon.fill"))
        #expect(try status(["id": "a", "online": false, "lastSeen": "2026-12-27T18:35:00Z"], stale: true)
            == .init(level: .stale, line: "Offline · 3 hr ago", symbol: "wifi.slash"))
    }
}

@Suite("Fleet times")
struct FleetFormatTests {
    @Test(arguments: [(-90.0, "just now"), (59, "just now"), (60, "1 min ago"), (3_599, "59 min ago"), (3_600, "1 hr ago"),
                      (86_399, "23 hr ago"), (86_400, "1 day ago"), (172_800, "2 days ago")])
    func ago(seconds: Double, text: String) {
        #expect(FleetFormat.ago(now.addingTimeInterval(-seconds), now: now) == text)
    }

    @Test(arguments: [(1_500.0, "25 min"), (8_100, "2 hr, 15 min"), (86_400, "1 day"), (180_000, "2 days, 2 hr")])
    func uptime(seconds: Double, text: String) {
        #expect(FleetFormat.uptime(seconds, locale: english) == text)
    }

    @Test func aCheckFromAnotherDayNamesTheDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Fixtures.berlin
        let today = FleetFormat.time(Fixtures.date("2026-12-27T20:05:00Z"), now: now, locale: Fixtures.german, calendar: calendar)
        #expect(today == "21:05")
        let earlier = FleetFormat.time(Fixtures.date("2026-12-26T20:05:00Z"), now: now, locale: Fixtures.german, calendar: calendar)
        #expect(earlier.contains("26") && earlier.contains("Dec") && earlier.contains("21:05"))
    }
}

@Suite("Fleet details")
struct FleetDetailsTests {
    @Test func aPhoneHasOnlyTheRowsItReports() throws {
        let phone = FleetDetails(try machine(["id": "p", "kind": "phone", "online": false, "os": "iOS", "lastSeen": "2026-12-27T21:15:00Z",
                                              "tailscale": ["state": "off"]]), now: now, locale: english)
        #expect(phone.connections.map(\.title) == ["Tailscale"])
        #expect(phone.online.note == "Last seen 20 min ago")
        #expect(phone.facts.map(\.title) == ["System"])
        #expect(phone.meters.isEmpty)
        #expect(phone.services.isEmpty)
    }

    @Test func aStaleReportSaysWhatWas() throws {
        func online(_ value: Bool) throws -> FleetDetails.Row {
            FleetDetails(try machine(["id": "a", "online": .bool(value), "lastSeen": "2026-12-27T21:15:00Z"]), stale: true, now: now,
                         locale: english).online
        }
        #expect(try online(true).value == "Was online")
        #expect(try online(true).note == "Last seen 20 min ago")
        #expect(try online(false).value == "Was offline")
    }

    @Test func unknownStaysUnknown() throws {
        let details = FleetDetails(try machine(["id": "a", "tailscale": ["state": "unknown"], "ssh": "unknown", "t3": ["state": "unknown"]]),
                                   now: now, locale: english)
        #expect(details.connections.map(\.title) == ["Tailscale", "T3 Code", "SSH"])
        #expect(([details.online] + details.connections).map(\.value) == ["Unknown", "Unknown", "Unknown", "Unknown"])
        #expect(([details.online] + details.connections).allSatisfy { $0.tone == .unknown })
    }

    @Test func numbersFollowTheRegion() throws {
        let json: JSONValue = ["id": "a", "online": true, "tailscale": ["state": "on", "version": "1.2", "updateAvailable": true],
                               "metrics": ["disk": 0.5, "uptimeSeconds": 93_600, "temperatureC": 50, "battery": 0.8, "charging": true]]
        let us = FleetDetails(try machine(json), now: now, locale: english)
        #expect(us.connections.first?.note == "Version 1.2 · Update available")
        #expect(us.meters == [.init(title: "Disk", value: 0.5)])
        #expect(us.facts.map(\.value) == ["1 day, 2 hr", "122\u{A0}°F", "80%, charging"])
        let german = FleetDetails(try machine(json), now: now, locale: Fixtures.german)
        #expect(german.facts.map(\.value) == ["1 day, 2 hr", "50\u{A0}°C", "80\u{A0}%, charging"])
    }
}

@MainActor
@Suite("Fleet loading")
struct FleetModelTests {
    let store = FleetStore(url: Fixtures.temporaryDirectory().appending(path: "current.json"))
    let first = report(["id": "a", "online": true])

    private func model(_ fake: FakeExecutor?, owner: String? = "a") -> FleetModel {
        FleetModel(store: store, timeout: .seconds(2), owner: { owner }, caller: { fake })
    }

    @Test func showsTheCachedReportAndMarksItOldWhenALoadFails() async throws {
        let fake = FakeExecutor([.value(first)])
        let loaded = model(fake)
        #expect(loaded.fleet == nil)
        await loaded.load()
        #expect(fake.calls.map(\.path) == ["tools.orbit-fleet.current"])
        #expect(loaded.fleet == Fleet(json: first))

        let offline = model(FakeExecutor([]))
        let checked = try #require(offline.fleet?.checked)
        #expect(offline.fleet == loaded.fleet)
        #expect(!offline.isStale(at: checked))
        await offline.load()
        #expect(offline.fleet == loaded.fleet)
        #expect(offline.isStale(at: checked))
    }

    @Test func aLoadAfterAFailureIsCurrentAgain() async throws {
        try store.save(first, owner: "a")
        let fake = FakeExecutor([.value(first)])
        fake.failures = [FleetModel.tool: .network("offline")]
        let model = model(fake)
        await model.load()
        #expect(model.failed)
        fake.failures = [:]
        await model.load()
        #expect(!model.failed)
    }

    @Test(arguments: [ExecutorError.toolFailed("No tool at tools.orbit-fleet.current. Use search to find exact paths."), nil])
    func anAbsentAppOrReportGoesBackToHomeWithoutAFleet(_ failure: ExecutorError?) async throws {
        try store.save(first, owner: "a")
        let fake = FakeExecutor([.value(["available": false])])
        if let failure { fake.failures = [FleetModel.tool: failure] }
        let model = model(fake)
        #expect(model.fleet != nil)
        await model.load()
        #expect(model.fleet == nil)
        #expect(!model.failed)
        #expect(store.load(owner: "a") == nil)
    }

    @Test func aDisconnectedPhoneForgetsTheFleet() async throws {
        try store.save(first, owner: "a")
        let model = model(nil, owner: nil)
        #expect(model.fleet == nil)
        await model.load()
        #expect(store.load(owner: "a") == nil)
    }

    @Test func anExpiredSignInKeepsTheReportAsOld() async throws {
        try store.save(first, owner: "a")
        let model = model(nil)
        await model.load()
        #expect(model.fleet != nil)
        #expect(model.failed)
    }

    @Test func anUnreadableAnswerKeepsTheReportAndAnApprovalIsCancelled() async throws {
        try store.save(first, owner: "a")
        let approval = ExecutorApproval(requestID: "r1", message: "Allow?", approvalURL: nil)
        let fake = FakeExecutor([.value("text"), .approvalRequired(approval)])
        let model = model(fake)
        await model.load()
        #expect(model.failed)
        await model.load()
        #expect(model.failed)
        #expect(model.fleet == Fleet(json: first))
        #expect(fake.resumed.map(\.1) == [.cancel])
    }

    @Test func aDamagedCacheIsIgnored() throws {
        try store.save("text", owner: "a")
        #expect(model(nil).fleet == nil)
    }

    @Test func anotherAccountNeverSeesTheFleet() async throws {
        let session = Session(FakeExecutor([.value(first)]))
        let model = session.model(store)
        await model.load()
        #expect(model.fleet != nil)

        session.owner = "b"
        session.fake.failures = [FleetModel.tool: .network("offline")]
        #expect(model.fleet == nil)
        await model.load()
        #expect(model.failed)
        #expect(model.fleet == nil)
        #expect(session.model(store).fleet == nil)
    }

    @Test func anAnswerForTheOldAccountIsDropped() async throws {
        let (gate, started) = (Gate(), Gate())
        let old = FakeExecutor([.value(first)])
        old.beforeCall = {
            await started.open()
            await gate.wait()
        }
        let session = Session(old)
        let model = session.model(store)
        let load = Task { await model.load() }
        await started.wait()

        let second = report(["id": "b", "online": true])
        session.owner = "b"
        session.fake = FakeExecutor([.value(second)])
        await model.load()
        #expect(model.fleet == Fleet(json: second))
        await gate.open()
        await load.value
        #expect(model.fleet == Fleet(json: second))
        #expect(!model.failed)
        #expect(store.load(owner: "a") == nil)
        #expect(store.load(owner: "b") == second)
    }

    @Test func everySignInAndSignOutIsAnotherCredential() async throws {
        let defaults = UserDefaults(suiteName: "fleet-\(UUID())")!
        let credentials = FakeCredentialStore(.personalToken("t", organization: "acme"))
        let whoami = #"{"organization":{"id":"o1","slug":"acme","name":"Dev"}}"#
        func service() -> ExecutorService {
            let folder = Fixtures.temporaryDirectory()
            return ExecutorService(store: credentials, http: FakeHTTP(Array(repeating: (200, whoami), count: 8)), client: FakeExecutor([]),
                                   appStore: OrbitAppStore(directory: folder.appending(path: "apps"),
                                                           manifests: MiniAppStore(directory: folder.appending(path: "manifests"))),
                                   traits: OrbitAppTraitsStore(url: folder.appending(path: "traits.json")),
                                   operations: OrbitPublishStore(directory: folder.appending(path: "operations")),
                                   defaults: defaults, clientVersion: "1")
        }
        let first = service()
        let atStart = first.credentialID
        #expect(service().credentialID == atStart)
        await first.usePersonalToken("other")
        #expect(first.connection == .personalToken)
        let afterSignIn = first.credentialID
        #expect(afterSignIn != atStart)
        #expect(service().credentialID == afterSignIn)
        await first.disconnect()
        #expect(first.credentialID != afterSignIn)
    }
}

@MainActor
@Suite("Fleet pictures")
struct FleetPictureTests {
    let store = FleetStore(url: Fixtures.temporaryDirectory().appending(path: "Fleet/current.json"))
    let bytes = Data("not a real photo".utf8)

    private func shows(_ ids: String...) -> ExecutorToolResult {
        .value(["available": true, "checked": "2026-12-27T21:30:00Z",
                "machines": .array(ids.map { ["id": .string("m-" + $0), "picture": .string($0)] })])
    }

    private var photo: ExecutorToolResult { .value(["available": true, "data": .string(bytes.base64EncodedString())]) }

    private func load(_ model: FleetModel) async {
        await model.load()
        await model.loadingPictures?.value
    }

    @Test(arguments: ["../current.json", "a/b", "A-1", "", ".", String(repeating: "a", count: 81)])
    func onlyAPlainNameIsAPicture(_ id: String) throws {
        #expect(try machine(["id": "a", "picture": .string(id)]).picture == nil)
    }

    @Test func loadsAPictureOnceAndShowsItOffline() async throws {
        let session = Session(FakeExecutor([shows("one-1", "one-1"), photo, shows("one-1")]))
        let model = session.model(store)
        #expect(model.pictures.file("one-1") == nil)
        await load(model)
        await load(model)
        #expect(session.fake.calls.map(\.path) == [FleetModel.tool, FleetPictures.tool, FleetModel.tool])
        #expect(session.fake.calls[1].input == ["id": "one-1"])
        #expect(try Data(contentsOf: #require(model.pictures.file("one-1"))) == bytes)
        #expect(session.model(store).pictures.file("one-1") != nil)
    }

    @Test func aNewIDReplacesThePicture() async throws {
        let session = Session(FakeExecutor([shows("one-1"), photo, shows("one-2"), photo]))
        let model = session.model(store)
        await load(model)
        let old = try #require(model.pictures.file("one-1"))
        await load(model)
        #expect(model.pictures.file("one-2") != nil)
        #expect(model.pictures.file("one-1") == nil)
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test func aMissingPictureKeepsTheReportAndIsTriedAgain() async throws {
        let session = Session(FakeExecutor([shows("one-1", "two-1"), .value(["available": false]), photo, shows("one-1", "two-1")]))
        let model = session.model(store)
        await load(model)
        #expect(model.pictures.file("one-1") == nil)
        #expect(model.pictures.file("two-1") != nil)
        session.fake.failures = [FleetPictures.tool: .network("offline")]
        await load(model)
        #expect(!model.failed)
        #expect(session.fake.calls.last?.input == ["id": "one-1"])
        #expect(model.pictures.file("two-1") != nil)
    }

    @Test func signingOutRemovesThePictures() async throws {
        let session = Session(FakeExecutor([shows("one-1"), photo]))
        let model = session.model(store)
        await load(model)
        let file = try #require(model.pictures.file("one-1"))
        session.owner = nil
        await model.load()
        #expect(model.pictures.file("one-1") == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aPictureForTheOldAccountIsDropped() async throws {
        let session = Session(FakeExecutor([shows("one-1"), photo]))
        let model = session.model(store)
        await model.load()
        session.owner = "b"
        await model.loadingPictures?.value
        #expect(model.pictures.file("one-1") == nil)
    }
}

/// The connection of the phone, which the tests change under a model.
@MainActor
private final class Session {
    var owner: String? = "a"
    var fake: FakeExecutor

    init(_ fake: FakeExecutor) {
        self.fake = fake
    }

    func model(_ store: FleetStore) -> FleetModel {
        FleetModel(store: store, timeout: .seconds(5), owner: { self.owner }, caller: { self.fake })
    }
}
