import os

enum AppLog {
    static let storage = Logger(subsystem: "app.coastwatch", category: "storage")
    static let intents = Logger(subsystem: "app.coastwatch", category: "intents")
    static let navigation = Logger(subsystem: "app.coastwatch", category: "navigation")
}
