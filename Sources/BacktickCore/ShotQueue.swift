import Foundation

/// The batch of captures waiting to be pasted. Thread-safe.
public final class ShotQueue {
    public struct Shot: Equatable {
        public let id: UUID
        public var url: URL
    }

    private let lock = NSLock()
    private var items: [Shot] = []

    /// Called after every change, on the thread that made the change.
    public var onChange: (() -> Void)?

    public init() {}

    public var count: Int { lock.withLock { items.count } }
    public var shots: [Shot] { lock.withLock { items } }

    @discardableResult
    public func add(_ url: URL) -> UUID {
        let id = UUID()
        lock.withLock { items.append(Shot(id: id, url: url)) }
        onChange?()
        return id
    }

    /// Returns false when the shot is no longer queued (for example, already pasted).
    @discardableResult
    public func rename(id: UUID, to url: URL) -> Bool {
        let found: Bool = lock.withLock {
            guard let i = items.firstIndex(where: { $0.id == id }) else { return false }
            items[i].url = url
            return true
        }
        if found { onChange?() }
        return found
    }

    /// Removes and returns every queued URL, oldest first.
    public func drain() -> [URL] {
        let urls: [URL] = lock.withLock {
            defer { items.removeAll() }
            return items.map(\.url)
        }
        onChange?()
        return urls
    }

    public func clear() { _ = drain() }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f
    }()

    public static func timestampName(_ date: Date) -> String {
        formatter.string(from: date) + ".png"
    }
}
