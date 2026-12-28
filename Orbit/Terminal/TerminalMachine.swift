import Foundation

/// How to reach one machine over SSH. Holds no secrets: the key is in the Keychain and passwords are never saved.
struct TerminalMachine: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var address: String
    var port = 22
    var user: String
    /// The machine of the fleet report this connection belongs to.
    var machineID: FleetMachine.ID?
}

struct TerminalMachineStore {
    private static let key = "TerminalMachines"

    var defaults: UserDefaults = .standard

    func machines() -> [TerminalMachine] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([TerminalMachine].self, from: $0) } ?? []
    }

    func machine(for machineID: FleetMachine.ID) -> TerminalMachine? {
        machines().first { $0.machineID == machineID }
    }

    /// Replaces the connection with the same id, or the one of the same fleet machine.
    func save(_ machine: TerminalMachine) throws {
        var all = machines()
        all.removeAll { $0.id != machine.id && $0.machineID != nil && $0.machineID == machine.machineID }
        if let index = all.firstIndex(where: { $0.id == machine.id }) {
            all[index] = machine
        } else {
            all.append(machine)
        }
        defaults.set(try JSONEncoder().encode(all), forKey: Self.key)
    }

    func remove(_ id: TerminalMachine.ID) throws {
        defaults.set(try JSONEncoder().encode(machines().filter { $0.id != id }), forKey: Self.key)
    }
}
