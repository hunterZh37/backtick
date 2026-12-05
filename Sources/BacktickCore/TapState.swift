import Foundation

/// What the key tap believes is on screen. A window can close without telling the tap
/// (display change, screen lock, sleep). A stale `overlayOpen` turned every ` into
/// "cancel capture" until relaunch, so before each press the tap trusts the windows, not its flags.
public struct TapState: Equatable {
    public var overlayOpen: Bool
    public var dragging: Bool
    public var browserOpen: Bool
    /// A capture was routed, but the main queue has not shown the overlay yet.
    public var startPending: Bool

    public init(overlayOpen: Bool = false, dragging: Bool = false, browserOpen: Bool = false,
                startPending: Bool = false) {
        self.overlayOpen = overlayOpen
        self.dragging = dragging
        self.browserOpen = browserOpen
        self.startPending = startPending
    }

    /// Clears flags the windows contradict. Returns true when it cleared one.
    public mutating func reconcile(overlayVisible: Bool, browserVisible: Bool) -> Bool {
        var cleared = false
        if (overlayOpen || dragging) && !overlayVisible && !startPending {
            overlayOpen = false
            dragging = false
            cleared = true
        }
        if browserOpen && !browserVisible {
            browserOpen = false
            cleared = true
        }
        return cleared
    }
}
