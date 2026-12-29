import Foundation
import Testing

private let now = Fixtures.date("2026-12-27T21:35:00Z")
private let checked: JSONValue = "2026-12-27T21:30:00Z"
private let english = Locale(identifier: "en_US")
private let on: JSONValue = ["state": "on"]

private func fleet(_ network: JSONValue?, checked: JSONValue = checked) throws -> Fleet {
    var report: [String: JSONValue] = ["available": true, "checked": checked,
                                       "machines": [["id": "b", "online": true], ["id": "a", "online": false]]]
    report["network"] = network
    return try #require(Fleet(json: .object(report)))
}

private func network(available: Bool = true, internet: JSONValue = on, clients: JSONValue = .null, _ devices: JSONValue...) throws -> FleetNetwork {
    try #require(FleetNetwork(json: ["available": .bool(available), "checked": checked, "internet": internet, "clients": clients,
                                     "devices": .array(devices)]))
}

private func status(_ network: FleetNetwork, _ freshness: FleetNetwork.Freshness = .current) -> FleetStatus {
    FleetStatus(network, freshness: freshness, now: now)
}

@Suite("Fleet network")
struct FleetNetworkTests {
    @Test func decodesTheContract() throws {
        let json = try JSONValue.decode(Data(#"""
        {"available": true, "checked": "2026-12-27T21:30:00Z", "internet": {"state": "on", "latencyMs": 12},
         "clients": {"wifi": 18, "wired": 7},
         "devices": [{"id": "balcony-ap", "name": "Balcony AP", "kind": "accesspoint", "model": "Access Point 6", "online": true, "clients": 3,
                      "uptimeSeconds": 93600, "uplink": {"via": "Workshop Switch", "mbps": 100, "expectedMbps": 1000}}]}
        """#.utf8))
        let network = try #require(try fleet(json).network)
        #expect(network.available)
        #expect(network.checked == Fixtures.date("2026-12-27T21:30:00Z"))
        #expect(network.internet == .init(state: .on, latency: 12))
        #expect(network.clients == .init(wifi: 18, wired: 7))
        #expect(network.devices == [.init(id: "balcony-ap", name: "Balcony AP", kind: .accesspoint, model: "Access Point 6", online: true,
                                          clients: 3, uptime: 93_600, uplink: .init(via: "Workshop Switch", mbps: 100, expectedMbps: 1_000))])
    }

    @Test(arguments: [nil, .null, "text", 3, [], [:], ["available": false], ["available": true, "internet": ["state": "off"]],
                      ["checked": "yesterday", "internet": ["state": "off"]], ["checked": checked],
                      ["checked": checked, "internet": "on", "clients": [], "devices": "none"]] as [JSONValue?])
    func withoutUsableDataThereAreOnlyTheMachines(_ json: JSONValue?) throws {
        #expect(try fleet(json) == fleet(nil))
        #expect(try fleet(json).entries(by: .problems, networkFirst: true).map(\.id) == [.machine("a"), .machine("b")])
    }

    @Test func malformedFieldsAreUnknown() throws {
        let network = try network(internet: ["state": "maybe", "latencyMs": -1], clients: ["wifi": -2, "wired": .int(.max)],
                                  ["id": "a", "kind": "camera", "online": "no", "clients": "many", "uptimeSeconds": -1,
                                   "uplink": ["via": "", "mbps": 0, "expectedMbps": "fast"]],
                                  ["kind": "switch"], "not a device", ["id": "a", "name": "Again"])
        #expect(network.internet == .init(state: .unknown))
        #expect(network.clients == nil)
        #expect(network.devices == [.init(id: "a", name: "a", kind: .other)])
        #expect(network.problems.isEmpty)
        #expect(status(network) == .init(level: .unknown, line: "Internet unknown", symbol: "questionmark.circle"))
    }

    @Test func theTileNamesTheMostImportantProblem() throws {
        let up: JSONValue = ["id": "s", "name": "Studio Switch", "online": true]
        let down: JSONValue = ["id": "b", "name": "Balcony AP", "online": false]
        #expect(status(try network(up)) == .init(level: .online, line: "1 of 1 online", symbol: "wifi"))
        #expect(status(try network()).line == "Internet online")
        #expect(status(try network(up, ["id": "x"])) == .init(level: .unknown, line: "1 device unknown", symbol: "questionmark.circle"))
        #expect(status(try network(up, down)) == .init(level: .warning, line: "Balcony AP offline", symbol: "exclamationmark.triangle.fill"))
        #expect(status(try network(up, down, ["id": "l", "online": false])).line == "2 devices offline")
        let offline = try network(internet: ["state": "off"], down)
        #expect(status(offline) == .init(level: .critical, line: "Internet offline", symbol: "exclamationmark.octagon.fill"))
        #expect(offline.problems.map(\.text) == ["Internet offline", "Balcony AP offline"])
    }

    @Test func itsProblemsAreNotTheMachines() throws {
        let fleet = try fleet(["checked": checked, "internet": ["state": "off"]])
        #expect(fleet.attention?.text == "1 needs attention")
        #expect(fleet.attention?.critical == false)
    }

    @Test(arguments: FleetSort.allCases)
    func aProblemComesFirstAndOtherwiseTheMachinesDo(_ sort: FleetSort) throws {
        let fleet = try fleet(["checked": checked, "internet": on])
        #expect(fleet.entries(by: sort, networkFirst: false).map(\.id) == [.machine("a"), .machine("b"), .network])
        #expect(fleet.entries(by: sort, networkFirst: true).map(\.id) == [.network, .machine("a"), .machine("b")])
    }

    @Test func aHeldOrderKeepsTheNetworkInPlace() throws {
        let fleet = try fleet(["checked": checked, "internet": ["state": "off"]])
        #expect(fleet.entries(in: [.machine("b"), .machine("a"), .network], networkFirst: true).map(\.id)
            == [.machine("b"), .machine("a"), .network])
        #expect(fleet.entries(in: [.machine("b"), .machine("a")], networkFirst: true).map(\.id) == [.machine("b"), .machine("a"), .network])
        #expect(fleet.entries(in: [], networkFirst: true).first?.id == .network)
    }

    @Test func itAgesApartFromTheMachines() throws {
        let fresh = try network()
        #expect(fresh.freshness(at: now, loadFailed: false, reportStale: false) == .current)
        #expect(fresh.freshness(at: now, loadFailed: false, reportStale: true) == .current)
        #expect(fresh.freshness(at: now, loadFailed: true, reportStale: true) == .old)
        #expect(fresh.freshness(at: fresh.checked.addingTimeInterval(600), loadFailed: false, reportStale: false) == .current)
        #expect(fresh.freshness(at: fresh.checked.addingTimeInterval(601), loadFailed: false, reportStale: false) == .old)
        let failed = try network(available: false)
        #expect(failed.freshness(at: now, loadFailed: false, reportStale: false) == .unavailable)
        #expect(failed.freshness(at: now, loadFailed: true, reportStale: true) == .old)
    }

    @Test func aStaleTileShowsNoProblem() throws {
        let offline = try network(internet: ["state": "off"])
        #expect(status(offline, .old) == .init(level: .stale, line: "Checked 5 min ago", symbol: "clock"))
        #expect(status(offline, .unavailable) == .init(level: .stale, line: "UniFi unavailable", symbol: "clock"))
    }

    @Test func groupsTheDevicesAndHintsAtASlowUplink() throws {
        let uplink: JSONValue = ["via": "Studio Switch", "mbps": 100, "expectedMbps": 1_000]
        let network = try network(
            internet: ["state": "on", "latencyMs": 12.4], clients: ["wifi": 18, "wired": 7],
            ["id": "b", "name": "Balcony AP", "kind": "accesspoint", "model": "Access Point 6", "online": true, "clients": 1, "uptimeSeconds": 93_600,
             "uplink": uplink],
            ["id": "l", "name": "Lounge AP", "kind": "accesspoint", "online": false, "clients": 4, "uplink": uplink],
            ["id": "x", "name": "Camera", "kind": "camera"],
            ["id": "s", "name": "Studio Switch", "kind": "switch", "online": true, "clients": 9, "uplink": ["mbps": 2_500, "expectedMbps": 2_500]],
            ["id": "g", "name": "North Gateway", "kind": "gateway", "online": true, "uplink": ["expectedMbps": 1_000]])
        let details = FleetNetworkDetails(network, locale: english)
        #expect(details.totals == [
            .init(title: "Internet", symbol: "globe", value: "Online", note: "Latency 12 ms", tone: .on),
            .init(title: "Clients", symbol: "laptopcomputer.and.iphone", value: "25", note: "18 on Wi-Fi · 7 wired"),
        ])
        #expect(details.groups.map(\.title) == ["Gateway", "Switch", "Access Points", "Other Device"])
        #expect(details.groups.map { $0.rows.map(\.value) } == [["Online"], ["Online"], ["Online", "Offline"], ["Unknown"]])
        #expect(details.groups.map { $0.rows.map(\.note) } == [
            [nil], ["Uplink 2.5 Gbit/s"],
            ["Access Point 6 · Up 1 day, 2 hr · 1 client\nUplink 100 Mbit/s via Studio Switch, both ends support 1 Gbit/s", nil], [nil],
        ])
        #expect(network.problems.map(\.text) == ["Lounge AP offline"])
        #expect(FleetNetworkDetails(network, stale: true, locale: english).groups[2].rows.map(\.value) == ["Was online", "Was offline"])
    }

    @Test func aPartOfTheClientsIsNoTotal() throws {
        let network = try network(clients: ["wifi": 18])
        #expect(network.clients?.total == nil)
        #expect(FleetNetworkDetails(network, locale: english).totals.last?.value == "18 on Wi-Fi")
    }

    @Test func aSearchReadsTheNetworkAndItsDevices() throws {
        let network = try network(["id": "b", "name": "Balcony AP", "model": "Access Point 6"])
        for query in ["", " network ", "UNIFI", "balcony", "point 6"] { #expect(network.matches(query), "\(query)") }
        #expect(!network.matches("laptop"))
    }

    @Test func theDemoIsHealthyWithOneSlowUplink() throws {
        let network = try #require(Fleet(json: FleetDemo.report(now: now))?.network)
        #expect(status(network) == .init(level: .online, line: "6 of 6 online", symbol: "wifi"))
        #expect(FleetNetworkDetails(network).groups.flatMap(\.rows).filter { $0.note?.contains("both ends support") == true }.map(\.title) == ["Balcony AP"])
    }

    @MainActor
    @Test func isSavedAndForgottenWithTheReport() async throws {
        let store = FleetStore(url: Fixtures.temporaryDirectory().appending(path: "current.json"))
        let time = JSONValue.string(Date.now.formatted(.iso8601))
        let report: JSONValue = ["available": true, "checked": time, "machines": [["id": "a"]],
                                 "network": ["available": true, "checked": time, "internet": ["state": "off"]]]
        let fake = FakeExecutor([.value(report), .value(["available": false])])
        let model = FleetModel(store: store, owner: { "a" }, caller: { fake })
        await model.load()
        #expect(model.networkHasProblem(at: .now))

        fake.failures = [FleetModel.tool: .network("offline")]
        let offline = FleetModel(store: store, owner: { "a" }, caller: { fake })
        #expect(offline.networkHasProblem(at: .now))
        await offline.load()
        #expect(offline.fleet?.network != nil)
        #expect(!offline.networkHasProblem(at: .now))

        fake.failures = [:]
        await model.load()
        #expect(model.fleet == nil)
        #expect(store.load(owner: "a") == nil)
    }
}
