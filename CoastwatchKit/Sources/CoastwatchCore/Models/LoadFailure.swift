import Foundation

/// A user-presentable classification of why a load failed.
public struct LoadFailure: Error, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case offline
        case server
        case invalidData
        case unknown
    }

    public let kind: Kind
    /// Developer-facing detail, logged but never shown verbatim.
    public let detail: String

    public init(kind: Kind, detail: String) {
        self.kind = kind
        self.detail = detail
    }

    public init(_ error: any Error) {
        switch error {
        case let failure as LoadFailure:
            self = failure
        case let urlError as URLError:
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                 .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff:
                self.init(kind: .offline, detail: urlError.localizedDescription)
            default:
                self.init(kind: .unknown, detail: urlError.localizedDescription)
            }
        case let httpError as HTTPError:
            self.init(kind: .server, detail: String(describing: httpError))
        case is DecodingError:
            self.init(kind: .invalidData, detail: String(describing: error))
        default:
            self.init(kind: .unknown, detail: String(describing: error))
        }
    }
}
