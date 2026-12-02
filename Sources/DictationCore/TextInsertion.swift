import Foundation

public enum TextInsertionResult: Equatable {
    case inserted
    case pasteSent
    case destinationChanged
    case unsupported
    case failed
}

public protocol TextInsertionDestination {
    func isCurrent(checkSelection: Bool) -> Bool
    var isEditable: Bool { get }
    var supportsDirectWrite: Bool { get }
    func writeDirect(_ text: String) -> Bool
    func typeUnicode(_ text: String) -> Bool
}

public enum TextInsertion {
    public static func insert(_ text: String, into destination: TextInsertionDestination) -> TextInsertionResult {
        guard destination.isCurrent(checkSelection: true) else { return .destinationChanged }
        guard destination.isEditable else { return .unsupported }
        let direct = destination.supportsDirectWrite
        guard destination.isCurrent(checkSelection: true) else { return .destinationChanged }
        if direct { return destination.writeDirect(text) ? .inserted : .failed }
        // Control characters may act as shortcuts or submit a chat message when typed.
        guard text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else { return .unsupported }
        return destination.typeUnicode(text) ? .inserted : .failed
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
