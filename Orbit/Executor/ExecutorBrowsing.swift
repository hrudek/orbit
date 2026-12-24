import Foundation

protocol ExecutorBrowsing: Sendable {
    func search(_ input: JSONValue) async throws -> JSONValue
    func describe(_ paths: [String]) async throws -> JSONValue
}

struct ExecutorTimeoutError: Error {}

func withExecutorTimeout<T: Sendable>(_ timeout: Duration,
                                      _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(for: timeout)
            throw ExecutorTimeoutError()
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw ExecutorTimeoutError() }
        return first
    }
}
