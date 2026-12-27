import Foundation
import os

enum AppLog {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "saxon.vector-chat"

    static let transport = Logger(subsystem: subsystem, category: "transport")
    static let uwb = Logger(subsystem: subsystem, category: "uwb")
    static let targeting = Logger(subsystem: subsystem, category: "targeting")
    static let ui = Logger(subsystem: subsystem, category: "ui")
}
