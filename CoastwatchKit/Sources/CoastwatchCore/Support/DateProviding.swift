import Foundation

/// Abstracts "now" so cache expiry and scoring can be tested deterministically.
public protocol DateProviding: Sendable {
    func now() -> Date
}

public struct SystemDateProvider: DateProviding {
    public init() {}
    public func now() -> Date { Date() }
}

/// Always returns the same instant. Used for UI-test runs and previews.
public struct FixedDateProvider: DateProviding {
    public let date: Date
    public init(_ date: Date) { self.date = date }
    public func now() -> Date { date }
}
