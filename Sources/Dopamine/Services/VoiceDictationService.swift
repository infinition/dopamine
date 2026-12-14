import Foundation
import Speech
import AVFoundation

@Observable
final class VoiceDictationService {
    var isRecording: Bool = false
    var liveTranscript: String = ""

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale.current)

    func toggle(onResult: @escaping (String) -> Void) {
        if isRecording {
            stop()
        } else {
            start(onResult: onResult)
        }
    }

    private func start(onResult: @escaping (String) -> Void) {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard status == .authorized else { return }
            DispatchQueue.main.async {
                self?.beginAudioSession(onResult: onResult)
            }
        }
    }

    private func beginAudioSession(onResult: @escaping (String) -> Void) {
        stop()
        guard let recognizer, recognizer.isAvailable else { return }

        let engine = AVAudioEngine()
        audioEngine = engine

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        recognitionRequest = request

        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        engine.prepare()
        try? engine.start()
        isRecording = true

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                DispatchQueue.main.async {
                    self.liveTranscript = result.bestTranscription.formattedString
                    if result.isFinal {
                        onResult(self.liveTranscript)
                        self.stop()
                    }
                }
            }
            if error != nil {
                DispatchQueue.main.async { self.stop() }
            }
        }
    }

    func stop() {
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
                engine.inputNode.removeTap(onBus: 0)
            }
            audioEngine = nil
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
    }
}
