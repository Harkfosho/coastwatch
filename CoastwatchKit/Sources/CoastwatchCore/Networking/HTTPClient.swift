import Foundation
import os

/// The only seam between the app and the network. Repositories depend on this protocol,
/// so tests and UI-test runs swap in a fake that serves recorded responses.
public protocol HTTPClient: Sendable {
    func data(for request: URLRequest) async throws -> Data
}

public enum HTTPError: Error, Equatable, Sendable {
    case invalidResponse
    case status(Int)
    /// The API answered 200 but reported an error in its body (NOAA does this).
    case api(message: String)
}

public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession
    private static let logger = Logger(subsystem: "dev.harkirat.coastwatch", category: "network")

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HTTPError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            Self.logger.error("HTTP \(http.statusCode, privacy: .public) from \(request.url?.host() ?? "?", privacy: .public)")
            throw HTTPError.status(http.statusCode)
        }
        return data
    }
}

extension URLRequest {
    /// A GET request with a generic client identifier (no personal data) and a sane timeout.
    static func get(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Coastwatch/1.0 (+https://github.com/Harkfosho/coastwatch)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
}

extension URLComponents {
    /// Builds a URL from a base and query items, failing loudly if the static base is malformed.
    static func url(_ base: String, _ items: [String: String]) throws -> URL {
        guard var components = URLComponents(string: base) else { throw HTTPError.invalidResponse }
        components.queryItems = items.sorted(by: { $0.key < $1.key }).map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw HTTPError.invalidResponse }
        return url
    }
}
