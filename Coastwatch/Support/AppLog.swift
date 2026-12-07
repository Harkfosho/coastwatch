import os

enum AppLog {
    static let storage = Logger(subsystem: "dev.harkirat.coastwatch", category: "storage")
    static let intents = Logger(subsystem: "dev.harkirat.coastwatch", category: "intents")
    static let navigation = Logger(subsystem: "dev.harkirat.coastwatch", category: "navigation")
}
