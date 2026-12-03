import Foundation

public enum ApplicationPastePolicy {
    public static func usesTerminalInput(bundle: String?) -> Bool {
        ["com.apple.Terminal", "com.googlecode.iterm2", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"].contains(bundle ?? "")
    }
    public static func prepareText(_ text: String, bundle: String?) -> String {
        // Only terminal hosts need line/control flattening; chat editors retain paragraphs.
        guard usesTerminalInput(bundle: bundle) else { return text }
        return text.unicodeScalars.map {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : String($0)
        }.joined()
    }
    public static func allowsMissingField(bundle: String?, captureError: Int32) -> Bool {
        ["com.openai.codex", "com.openai.chat"].contains(bundle ?? "") && captureError == -25212
    }
    public static func isCurrent(targetPID: Int32, currentPID: Int32?, capturedActivation: Int, currentActivation: Int) -> Bool {
        targetPID == currentPID && capturedActivation == currentActivation
    }
}
