import CoastwatchCore
import Foundation
import Synchronization

/// A clock tests can move forward.
final class MutableClock: DateProviding {
    private let current: Mutex<Date>

    init(_ date: Date) { current = Mutex(date) }

    func now() -> Date { current.withLock { $0 } }
    func advance(by seconds: TimeInterval) { current.withLock { $0 += seconds } }
}

/// An HTTP client whose responses are decided per test.
final class StubHTTPClient: HTTPClient {
    private let handler: @Sendable (URLRequest) throws -> Data
    private let requests = Mutex<[URLRequest]>([])

    init(_ handler: @escaping @Sendable (URLRequest) throws -> Data) {
        self.handler = handler
    }

    var requestCount: Int { requests.withLock { $0.count } }
    var requestedURLs: [URL] { requests.withLock { $0.compactMap(\.url) } }

    func data(for request: URLRequest) async throws -> Data {
        requests.withLock { $0.append(request) }
        return try handler(request)
    }
}

/// Counts how often a loader actually fetched.
final class FetchCounter: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func increment() { count.withLock { $0 += 1 } }
}

func pacific(_ text: String) -> Date {
    guard let date = PacificTime.parseLocalTimestamp(text) else { fatalError("Bad test date \(text)") }
    return date
}

func makeTemporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "CoastwatchTests-\(UUID().uuidString)", directoryHint: .isDirectory)
}

/// A Boolean a test can change while a stub reads it.
final class MutableFlag: Sendable {
    private let state: Mutex<Bool>
    init(_ value: Bool) { state = Mutex(value) }
    var value: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}
