import Foundation

public enum TextInsertionResult: Equatable {
    case pasteSent
    case destinationChanged
    case unsupported
    case failed
}

public protocol TextInsertionDestination {
    func isCurrent(checkSelection: Bool) -> Bool
    var isEditable: Bool { get }
    func pasteText(_ text: String) -> TextInsertionResult
}

public enum TextInsertion {
    public static func insert(_ text: String, into destination: TextInsertionDestination) -> TextInsertionResult {
        guard destination.isCurrent(checkSelection: true) else { return .destinationChanged }
        guard destination.isEditable else { return .unsupported }
        guard !text.isEmpty else { return .failed }
        guard destination.isCurrent(checkSelection: true) else { return .destinationChanged }
        // Normal paste reaches editor input handlers; AX setters can silently do nothing.
        return destination.pasteText(text)
    }
}

public enum UnicodeTyping {
    /// Quartz keyboard events carry at most 20 UTF-16 units. Never split a surrogate pair.
    public static func chunks(_ text: String) -> [[UInt16]] {
        var chunks: [[UInt16]] = []
        var current: [UInt16] = []
        for scalar in text.unicodeScalars {
            let units = Array(String(scalar).utf16)
            if current.count + units.count > 20 { chunks.append(current); current = [] }
            current.append(contentsOf: units)
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}

public enum Editability {
    public static func permitsTyping(role: String, enabled: Bool?, editable: Bool?, readOnly: Bool?) -> Bool {
        guard enabled != false, editable != false, readOnly != true else { return false }
        return ["AXTextArea", "AXTextField", "AXSearchField", "AXComboBox"].contains(role)
    }
}
