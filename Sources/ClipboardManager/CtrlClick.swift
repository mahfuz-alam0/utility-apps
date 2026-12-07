import AppKit

/// Makes ⌃-click a plain left click (macOS normally turns it into a right click) by stripping ⌃ from left-mouse events.
/// Needs Accessibility: an event tap that modifies events.
enum CtrlClick {
    private static var tap: CFMachPort?

    private static let callback: CGEventTapCallBack = { _, type, event, _ in
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .leftMouseDown, .leftMouseUp:
            event.flags.remove(.maskControl)
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }

    /// False when the tap can't be created (no Accessibility yet); the system prompt is shown then.
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        if !on {
            if let tap { CFMachPortInvalidate(tap) }  // also invalidates its run-loop source
            tap = nil
            return true
        }
        if tap != nil { return true }
        let mask = CGEventMask(1) << CGEventType.leftMouseDown.rawValue | CGEventMask(1) << CGEventType.leftMouseUp.rawValue
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback, userInfo: nil) else {
            Paste.ensureAccess()
            return false
        }
        tap = port
        // ponytail: tap runs on the main run loop, so a main-thread stall (big screenshot PNG convert) delays clicks; dedicated thread + CFRunLoopRun if lag shows
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        return true
    }
}
