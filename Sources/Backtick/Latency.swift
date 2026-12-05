import Foundation
import os

enum Latency {
    private static let logger = Logger(subsystem: "dev.hunter.backtick", category: "latency")

    /// Logs milliseconds from `start` (uptime nanoseconds) to now.
    static func record(_ name: String, since start: UInt64) {
        let ms = Double(DispatchTime.now().uptimeNanoseconds &- start) / 1_000_000
        logger.notice("\(name, privacy: .public)=\(ms, format: .fixed(precision: 1), privacy: .public)")
    }
}
