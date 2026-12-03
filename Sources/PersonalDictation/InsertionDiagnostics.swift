import Foundation
import ApplicationServices
import DictationCore

/// Fixed metadata fields only. Never pass field values, dictation, selections or window titles here.
@MainActor enum InsertionDiagnostics {
    struct Report: Codable {
        var version = "0.1.9"
        var attemptedAt = Date()
        var targetBundle: String?
        var stage = "recording_started"
        var captureError: Int32?
        var accessibilityEnableError: Int32?
        var role: String?
        var enabled: Bool?
        var editable: Bool?
        var readOnly: Bool?
        var directWritable: Bool?
        var directWriteError: Int32?
        var result: String?
    }
    private static var report = Report()
    private static var location: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Personal Dictation/insertion.json")
    }
    static func begin(bundle: String?) { report = Report(); report.targetBundle = bundle; save() }
    static func capture(error: AXError?, stage: String) {
        report.captureError = error?.rawValue
        report.stage = stage
        save()
    }
    static func field(role: String?, enabled: Bool?, editable: Bool?, readOnly: Bool?) {
        report.role = role
        report.enabled = enabled
        report.editable = editable
        report.readOnly = readOnly
        report.stage = "checking_editability"
    }
    static func directWritable(_ value: Bool) { report.directWritable = value }
    static func accessibilityEnable(_ error: AXError) { report.accessibilityEnableError = error.rawValue }
    static func directResult(_ error: AXError) { report.directWriteError = error.rawValue; report.stage = "direct_write" }
    static func typing() { report.stage = "unicode_typing" }
    static func applicationPaste() { report.stage = "application_paste_queued" }
    static func finish(_ result: TextInsertionResult) { report.result = String(describing: result); save() }
    static func text() -> String { (try? String(contentsOf: location, encoding: .utf8)) ?? "No insertion attempt has been recorded yet." }
    private static func save() {
        do {
            let folder = location.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(report).write(to: location, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: location.path)
        } catch { /* Diagnostics must never interfere with recording or insertion. */ }
    }
}
