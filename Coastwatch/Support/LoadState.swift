import CoastwatchCore
import Foundation

enum LoadState<Value> {
    case idle
    case loading
    case loaded(Value)
    case failed(LoadFailure)

    var value: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }

    var isIdle: Bool {
        if case .idle = self { return true }
        return false
    }
}

extension LoadFailure {
    var title: LocalizedStringResource {
        switch kind {
        case .offline: "You're offline"
        case .server: "The data service had a problem"
        case .invalidData: "Unexpected data"
        case .unknown: "Something went wrong"
        }
    }

    var message: LocalizedStringResource {
        switch kind {
        case .offline: "Connect to the internet and try again."
        case .server: "Try again in a few minutes."
        case .invalidData: "The data service sent something Coastwatch couldn't read."
        case .unknown: "Please try again."
        }
    }

    var symbolName: String {
        kind == .offline ? "wifi.slash" : "exclamationmark.triangle"
    }
}

/// "Updated 12:01 PM" or "Offline · saved 9:00 AM".
func freshnessText(fetchedAt: Date?, isStale: Bool) -> LocalizedStringResource? {
    guard let fetchedAt else { return nil }
    let time = Format.time(fetchedAt)
    return isStale ? "Offline · showing data from \(time)" : "Updated \(time)"
}
