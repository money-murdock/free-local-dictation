import AppKit
import CoreGraphics
import DictationCore

final class FnMonitor {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var gesture = FnGesture()
    private var pressedKeys = Set<Int64>()
    var onAction: ((GestureAction) -> Void)?
    var onEscape: (() -> Void)?
    var onLostAccess: (() -> Void)?
    var onKeyboardInput: (() -> Void)?
    var running: Bool {
        guard let tap else { return false }
        return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
    }

    func start() -> Bool {
        stop()
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << 14)
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                               eventsOfInterest: CGEventMask(mask), callback: { _, type, event, pointer in
            guard let pointer else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<FnMonitor>.fromOpaque(pointer).takeUnretainedValue()
            return monitor.handle(type, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return false }
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            gesture = FnGesture()
            pressedKeys.removeAll()
            DispatchQueue.main.async { [weak self] in self?.onLostAccess?() }
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        // The tap is installed on the main run loop. Invalidate focus immediately so
        // a ready processing continuation cannot overtake this input; this callback only bumps a counter.
        if type == .keyDown { onKeyboardInput?() }
        if type == .keyDown { pressedKeys.insert(key) }
        if type == .keyUp { pressedKeys.remove(key) }
        let transition: Bool? = type == .flagsChanged && key == 63 ? event.flags.contains(.maskSecondaryFn) : nil
        if transition == true {
            // Modifier releases arrive as flagsChanged, not keyUp. Keep them out of this set.
            let modifiers: Set<Int> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
            pressedKeys = Set((0..<128).filter { !modifiers.contains($0) && CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }.map(Int64.init))
        }
        let modifiers = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        if type == .keyDown && key == 53 { DispatchQueue.main.async { [weak self] in self?.onEscape?() } }
        let action = gesture.handle(fnTransition: transition, otherKey: !modifiers.isEmpty || !pressedKeys.isEmpty || type.rawValue == 14 || (type == .flagsChanged && key != 63))
        if action != .none { DispatchQueue.main.async { [weak self] in self?.onAction?(action) } }
        // Suppress only the standalone Fn flag, leaving Fn keyboard shortcuts intact.
        if type == .flagsChanged && modifiers.isEmpty && event.getIntegerValueField(.keyboardEventKeycode) == 63 { return nil }
        return Unmanaged.passUnretained(event)
    }
    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        gesture = FnGesture()
        pressedKeys.removeAll()
    }
    deinit { stop() }
}
