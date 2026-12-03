import AVFoundation
import Foundation
import DictationCore

struct Recording {
    let url: URL
    let duration: TimeInterval
    let peakDB: Float
}

@MainActor final class Recorder {
    private var recorder: AVAudioRecorder?
    private var meter: Timer?
    private var peakDB: Float = -160
    private var url: URL?
    var isRecording: Bool { recorder?.isRecording == true }
    func start() throws {
        cancel()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("personal-dictation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let output = folder.appendingPathComponent("recording.wav")
        url = output
        do {
            let device = try AVAudioRecorder(url: output, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ])
            device.isMeteringEnabled = true
            guard device.prepareToRecord(), device.record() else {
                throw DictationError.message("Couldn't start the microphone. Check microphone permissions and your input device.")
            }
            recorder = device
            peakDB = -160
            meter = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateMeter() }
            }
            if let meter { RunLoop.main.add(meter, forMode: .common) }
        } catch { cancel(); throw error }
    }
    private func updateMeter() {
        recorder?.updateMeters()
        peakDB = max(peakDB, recorder?.peakPower(forChannel: 0) ?? -160)
    }
    func stop() -> Recording? {
        guard let recorder, let url else { return nil }
        updateMeter()
        let recording = Recording(url: url, duration: recorder.currentTime, peakDB: peakDB)
        recorder.stop()
        meter?.invalidate()
        meter = nil
        self.recorder = nil
        self.url = nil
        return recording
    }
    func cancel() {
        recorder?.stop()
        recorder = nil
        meter?.invalidate()
        meter = nil
        if let url { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        url = nil
    }
}
