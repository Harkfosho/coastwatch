import Foundation

/// Shares one fetch between callers that ask for the same key at the same time. Ranking loads
/// every beach at once, and beaches share tide stations and the surf zone forecast.
actor InFlightLoads {
    private var tasks: [String: Task<any Sendable, any Error>] = [:]

    func value<Value: Sendable>(for key: String, fetch: @escaping @Sendable () async throws -> Value) async throws -> Value {
        if let running = tasks[key], let value = try await running.value as? Value {
            return value
        }
        let task = Task<any Sendable, any Error> { try await fetch() }
        tasks[key] = task
        defer { tasks[key] = nil }
        guard let value = try await task.value as? Value else {
            throw LoadFailure(kind: .unknown, detail: "Unexpected value type for \(key)")
        }
        return value
    }
}
