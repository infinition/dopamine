import Foundation

/// Holds block-based NotificationCenter observer tokens and removes them on deinit.
final class NotificationObserverBag: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    func add(_ token: NSObjectProtocol, to center: NotificationCenter = .default) {
        lock.lock()
        entries.append((center, token))
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        let current = entries
        entries.removeAll()
        lock.unlock()
        for entry in current {
            entry.center.removeObserver(entry.token)
        }
    }

    deinit {
        removeAll()
    }
}
