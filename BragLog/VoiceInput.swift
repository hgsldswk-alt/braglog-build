import AVFoundation
import Speech
import SwiftUI

@MainActor
final class Dictation: ObservableObject {
    @Published private(set) var listening = false
    @Published var failed = false

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func toggle(base: String, update: @escaping (String) -> Void) {
        if listening { stop(); return }
        Task { await start(base: base, update: update) }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func start(base: String, update: @escaping (String) -> Void) async {
        guard !Launch.testing else { return }
        let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard speech == .authorized, mic, let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
            failed = true
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()
            self.request = request
            listening = true
            let prefix = base.trimmingCharacters(in: .whitespacesAndNewlines)
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    if let text = result?.bestTranscription.formattedString {
                        update(prefix.isEmpty ? text : prefix + " " + text)
                    }
                    if error != nil || result?.isFinal == true { self?.stop() }
                }
            }
        } catch {
            stop()
            failed = true
        }
    }
}

struct WritingToolsEnabled: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.writingToolsBehavior(.complete)
        } else {
            content
        }
    }
}

extension View {
    func writingToolsEnabled() -> some View { modifier(WritingToolsEnabled()) }
}
