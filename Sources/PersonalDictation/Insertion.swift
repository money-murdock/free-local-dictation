import AppKit
import ApplicationServices
import DictationCore
import Carbon

struct InsertionTarget {
    let pid: pid_t
    let name: String
    let element: AXUIElement?
    let selection: CFTypeRef?
    let focusEpoch: Int
    let bundleIdentifier: String?
    @MainActor private static var currentFocusEpoch = 0
    @MainActor static func noteFocusChange() { currentFocusEpoch += 1 }

    @MainActor static func prepareAccessibility(for app: NSRunningApplication) {
        noteFocusChange()
        guard AXIsProcessTrusted(), app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.25)
        // Electron's documented third-party assistive-technology handshake.
        // Unsupported native applications simply return attributeUnsupported.
        _ = AXUIElementSetAttributeValue(application, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    @MainActor static func capture(recordDiagnostics: Bool = false) -> InsertionTarget? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            if recordDiagnostics { InsertionDiagnostics.capture(error: nil, stage: "no_external_target_or_permission") }
            return nil
        }
        // Terminal Accessibility text is usually scrollback rather than the CLI's input.
        // Use the same app-targeted paste for every window/tab, independent of session or cwd.
        if ApplicationPastePolicy.prefersApplicationPaste(bundle: app.bundleIdentifier) {
            guard !IsSecureEventInputEnabled() else {
                if recordDiagnostics { InsertionDiagnostics.capture(error: nil, stage: "secure_terminal_input_excluded") }
                return nil
            }
            if recordDiagnostics { InsertionDiagnostics.capture(error: nil, stage: "terminal_application_target") }
            return InsertionTarget(pid: app.processIdentifier, name: app.localizedName ?? "Terminal", element: nil,
                                   selection: nil, focusEpoch: currentFocusEpoch, bundleIdentifier: app.bundleIdentifier)
        }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.25)
        var captureError = AXError.success
        let element: AXUIElement? = FocusedFieldResolver.resolve(query: {
            var focused: CFTypeRef?
            captureError = AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focused)
            guard captureError == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
            return (focused as! AXUIElement)
        }, enableAccessibility: {
            let error = AXUIElementSetAttributeValue(application, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            if recordDiagnostics { InsertionDiagnostics.accessibilityEnable(error) }
        })
        guard let element else {
            if recordDiagnostics { InsertionDiagnostics.capture(error: captureError, stage: "focused_field_unavailable") }
            if !IsSecureEventInputEnabled(), ApplicationPastePolicy.allowsMissingField(bundle: app.bundleIdentifier, captureError: captureError.rawValue) {
                return InsertionTarget(pid: app.processIdentifier, name: app.localizedName ?? "ChatGPT", element: nil, selection: nil, focusEpoch: currentFocusEpoch, bundleIdentifier: app.bundleIdentifier)
            }
            return nil
        }
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        guard (subrole as? String) != "AXSecureTextField" else {
            if recordDiagnostics { InsertionDiagnostics.capture(error: nil, stage: "secure_field_excluded") }
            return nil
        }
        var selection: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selection)
        if recordDiagnostics { InsertionDiagnostics.capture(error: captureError, stage: "field_captured") }
        return InsertionTarget(pid: app.processIdentifier, name: app.localizedName ?? "your app", element: element, selection: selection, focusEpoch: currentFocusEpoch, bundleIdentifier: app.bundleIdentifier)
    }

    @MainActor func stillFocused(checkSelection: Bool = true) -> Bool {
        guard ApplicationPastePolicy.isCurrent(targetPID: pid, currentPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            capturedActivation: focusEpoch, currentActivation: Self.currentFocusEpoch) else { return false }
        guard let element else { return !IsSecureEventInputEnabled() }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let current = InsertionTarget.capture(), let currentElement = current.element, CFEqual(element, currentElement) else { return false }
        if checkSelection, let selection { return current.selection.map { CFEqual(selection, $0) } ?? false }
        return true
    }
}

@MainActor enum Inserter {
    static func paste(_ text: String, target: InsertionTarget, session: Int, activeSession: Int) -> TextInsertionResult {
        guard AXIsProcessTrusted(), InsertionPolicy.canInsert(targetPID: target.pid,
            currentPID: NSWorkspace.shared.frontmostApplication?.processIdentifier, session: session,
            activeSession: activeSession) else { return .destinationChanged }
        if target.element == nil { return sendApplicationPaste(text, target: target) }
        return TextInsertion.insert(text, into: MacTextDestination(target: target))
    }
    private static func sendApplicationPaste(_ text: String, target: InsertionTarget) -> TextInsertionResult {
        guard !IsSecureEventInputEnabled(), target.stillFocused(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else { return .destinationChanged }
        InsertionDiagnostics.applicationPaste()
        let pasteText = ApplicationPastePolicy.prepareText(text, bundle: target.bundleIdentifier)
        guard !pasteText.isEmpty else { return .failed }
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        guard clipboard.setString(pasteText, forType: .string) else { return .failed }
        // Keep this text on the clipboard: restoring before an asynchronous paste is consumed
        // can make the destination paste unrelated old content. Never send a global shortcut.
        guard target.stillFocused() else { return .destinationChanged }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(target.pid)
        up.postToPid(target.pid)
        return .pasteSent
    }
}

// This destination is used only synchronously on the app's main actor.
private struct MacTextDestination: TextInsertionDestination {
    let target: InsertionTarget
    func isCurrent(checkSelection: Bool) -> Bool {
        MainActor.assumeIsolated { target.stillFocused(checkSelection: checkSelection) }
    }
    var isEditable: Bool {
        guard let element = target.element else { return false }
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success,
              let role = role as? String else {
            MainActor.assumeIsolated { InsertionDiagnostics.field(role: nil, enabled: nil, editable: nil, readOnly: nil) }
            return false
        }
        func flag(_ name: String) -> Bool? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
            return value as? Bool
        }
        let enabled = flag(kAXEnabledAttribute), editable = flag("AXEditable"), readOnly = flag("AXReadOnly")
        MainActor.assumeIsolated { InsertionDiagnostics.field(role: role, enabled: enabled, editable: editable, readOnly: readOnly) }
        return Editability.permitsTyping(role: role, enabled: enabled, editable: editable, readOnly: readOnly)
    }
    var supportsDirectWrite: Bool {
        guard let element = target.element else { return false }
        var settable = DarwinBoolean(false)
        let supported = AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success && settable.boolValue
        MainActor.assumeIsolated { InsertionDiagnostics.directWritable(supported) }
        return supported
    }
    func writeDirect(_ text: String) -> Bool {
        guard let element = target.element else { return false }
        let error = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString)
        MainActor.assumeIsolated { InsertionDiagnostics.directResult(error) }
        return error == .success
    }
    func typeUnicode(_ text: String) -> Bool {
        MainActor.assumeIsolated { InsertionDiagnostics.typing() }
        // Deliver to the captured PID, never whichever application becomes frontmost.
        // No clipboard writes, paste shortcut, Return key or activation of another app.
        for units in UnicodeTyping.chunks(text) {
            guard isCurrent(checkSelection: false),
                  let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return false }
            down.flags = []
            up.flags = []
            units.withUnsafeBufferPointer { buffer in
                down.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress!)
                up.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress!)
            }
            down.postToPid(target.pid)
            up.postToPid(target.pid)
        }
        return true
    }
}
