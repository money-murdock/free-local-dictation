import Foundation
import AVFoundation
import DictationCore
import Darwin

enum DictationError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

@MainActor final class LocalServices {
    let runtime = URL(fileURLWithPath: "/opt/homebrew/bin/whisper-cli")
    var model: URL {
        if let path = ProcessInfo.processInfo.environment["DICTATION_SPEECH_MODEL"] { return URL(fileURLWithPath: path) }
        return Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/ggml-small.en.bin")
    }
    var cleanupModel: String {
        let saved = UserDefaults.standard.string(forKey: "cleanupModel") ?? "qwen2.5:7b"
        return saved.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func validate() throws {
        guard FileManager.default.isExecutableFile(atPath: runtime.path) else {
            throw DictationError.message("Speech runtime missing. Install it with: brew install whisper.cpp")
        }
        guard FileManager.default.fileExists(atPath: model.path) else {
            throw DictationError.message("English speech model missing. Rebuild the app after downloading ggml-small.en.bin.")
        }
    }
    func transcribe(_ audio: URL) async throws -> String {
        try validate()
        // Scan the actual recorded samples as a second silence gate, including CLI fixtures.
        let file = try AVAudioFile(forReading: audio)
        guard Double(file.length) / file.processingFormat.sampleRate >= 0.35 else { return "" }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.processingFormat.sampleRate * 0.02)) else {
            throw DictationError.message("Couldn't inspect the recording.")
        }
        var activeFrames = 0
        var totalFrames = 0
        while file.framePosition < file.length {
            try Task.checkCancellation()
            try file.read(into: buffer)
            if let channels = buffer.floatChannelData, buffer.frameLength > 0 {
                var energy: Float = 0
                for channel in 0..<Int(buffer.format.channelCount) {
                    for index in 0..<Int(buffer.frameLength) { energy += channels[channel][index] * channels[channel][index] }
                }
                totalFrames += 1
                if energy / Float(buffer.frameLength * buffer.format.channelCount) > 0.00001 { activeFrames += 1 }
            }
        }
        guard TextPolicy.acceptSignal(activeFrames: activeFrames, totalFrames: totalFrames) else { return "" }
        let prefix = FileManager.default.temporaryDirectory.appendingPathComponent("personal-dictation-\(UUID().uuidString)")
        let log = prefix.appendingPathExtension("log")
        let transcript = prefix.appendingPathExtension("txt")
        FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let handle = try FileHandle(forWritingTo: log)
        defer {
            try? handle.close()
            try? FileManager.default.removeItem(at: log)
            try? FileManager.default.removeItem(at: transcript)
        }
        let process = Process()
        process.executableURL = runtime
        process.arguments = ["-m", model.path, "-f", audio.path, "-l", "en", "-otxt", "-of", prefix.path,
                             "-nt", "-np", "-sns", "-t", "6", "-bs", "1", "-bo", "1"]
        process.standardOutput = handle
        process.standardError = handle
        try process.run()
        let deadline = Date().addingTimeInterval(120)
        do {
            while process.isRunning {
                try Task.checkCancellation()
                guard Date() < deadline else { throw DictationError.message("Speech recognition timed out. Try a shorter recording.") }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            try Task.checkCancellation()
        } catch {
            if process.isRunning {
                process.terminate()
                let pid = process.processIdentifier
                // Reap before deleting output so a canceled process can't recreate transcripts later.
                for _ in 0..<20 where process.isRunning { try? await Task.sleep(nanoseconds: 10_000_000) }
                if process.isRunning { kill(pid, SIGKILL) }
                process.waitUntilExit()
            }
            throw error
        }
        guard process.terminationStatus == 0 else {
            throw DictationError.message("Local speech recognition failed (exit \(process.terminationStatus)). Check the model and microphone, then try again.")
        }
        return TextPolicy.transcript(try String(contentsOf: transcript, encoding: .utf8)) ?? ""
    }
    func clean(_ text: String) async throws -> String {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/chat")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 90
        request.httpBody = try CleanupRequest.body(text: text, model: cleanupModel)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForResource = 95
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw DictationError.message("Ollama couldn't clean up the text. Make sure Ollama is running with \(cleanupModel) installed.")
        }
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard object?["done"] as? Bool == true, object?["done_reason"] as? String != "length",
              let message = object?["message"] as? [String: Any], let output = message["content"] as? String,
              let json = output.data(using: .utf8),
              let edited = try JSONSerialization.jsonObject(with: json) as? [String: Any],
              let editedText = edited["text"] as? String,
              let validated = TextPolicy.validatedCleanup(editedText, original: text) else {
            throw DictationError.message("Ollama's edit could not be validated. Your original transcript is available.")
        }
        return validated
    }
}
