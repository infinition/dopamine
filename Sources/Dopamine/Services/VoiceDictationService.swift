import Foundation
import Observation
import Speech
import AVFoundation

@Observable
final class VoiceDictationService {
    var isRecording: Bool = false
    var liveTranscript: String = ""

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var completion: ((String) -> Void)?
    private var isStarting: Bool = false

    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
        ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))

    func toggle(onResult: @escaping (String) -> Void) {
        if isRecording {
            finish(flush: true)
        } else if !isStarting {
            completion = onResult
            requestPermissionsAndStart()
        }
    }

    func stop() {
        completion = nil
        stopEngine()
        isRecording = false
        isStarting = false
        liveTranscript = ""
    }

    private func requestPermissionsAndStart() {
        isStarting = true
        Self.requestSpeechAccess { [weak self] speechGranted in
            guard speechGranted else {
                DispatchQueue.main.async { self?.finishStartFailure() }
                return
            }
            Self.requestMicrophoneAccess { [weak self] micGranted in
                guard micGranted else {
                    DispatchQueue.main.async { self?.finishStartFailure() }
                    return
                }
                DispatchQueue.main.async { self?.beginAudioSession() }
            }
        }
    }

    private func finishStartFailure() {
        completion = nil
        stopEngine()
        isRecording = false
        isStarting = false
    }

    private func beginAudioSession() {
        stopEngine()
        guard let recognizer, recognizer.isAvailable else {
            finishStartFailure()
            return
        }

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
        guard format.sampleRate > 0, format.channelCount > 0 else {
            finishStartFailure()
            return
        }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            finishStartFailure()
            return
        }

        liveTranscript = ""
        isRecording = true
        isStarting = false

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let result {
                    self.liveTranscript = result.bestTranscription.formattedString
                    if result.isFinal {
                        self.finish(flush: true)
                        return
                    }
                }
                if error != nil {
                    self.finish(flush: true)
                }
            }
        }
    }

    private func finish(flush: Bool) {
        let text = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let callback = completion
        completion = nil
        stopEngine()
        isRecording = false
        isStarting = false
        liveTranscript = ""
        if flush, let callback, !text.isEmpty {
            callback(text)
        }
    }

    private func stopEngine() {
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
            audioEngine = nil
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
    }

    private static func requestSpeechAccess(_ completion: @escaping (Bool) -> Void) {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            completion(true)
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { status in
                DispatchQueue.main.async { completion(status == .authorized) }
            }
        default:
            completion(false)
        }
    }

    private static func requestMicrophoneAccess(_ completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        default:
            completion(false)
        }
    }
}
