import Foundation
import Observation
import Speech
import AVFoundation

@Observable
final class VoiceDictationService {
    enum DictationError: Equatable {
        case speechPermissionDenied
        case microphonePermissionDenied
        case recognizerUnavailable
        case audioSessionFailed

        var localizedMessage: String {
            switch self {
            case .speechPermissionDenied: return tr("dictation.error.speech_denied")
            case .microphonePermissionDenied: return tr("dictation.error.mic_denied")
            case .recognizerUnavailable: return tr("dictation.error.unavailable")
            case .audioSessionFailed: return tr("dictation.error.audio_failed")
            }
        }
    }

    var isRecording: Bool = false
    var liveTranscript: String = ""
    var lastError: DictationError? = nil

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var completion: ((String) -> Void)?
    private var isStarting: Bool = false
    private var pendingLocale: Locale = .current

    static func recognitionLocale(for language: AppLanguage) -> Locale {
        switch language {
        case .french: return Locale(identifier: "fr-FR")
        case .english: return Locale(identifier: "en-US")
        case .system: return Locale.current
        }
    }

    func clearError() {
        lastError = nil
    }

    func toggle(language: AppLanguage = .system, onResult: @escaping (String) -> Void) {
        if isRecording {
            finish(flush: true)
        } else if !isStarting {
            lastError = nil
            pendingLocale = Self.recognitionLocale(for: language)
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
                DispatchQueue.main.async { self?.finishStartFailure(.speechPermissionDenied) }
                return
            }
            Self.requestMicrophoneAccess { [weak self] micGranted in
                guard micGranted else {
                    DispatchQueue.main.async { self?.finishStartFailure(.microphonePermissionDenied) }
                    return
                }
                DispatchQueue.main.async { self?.beginAudioSession() }
            }
        }
    }

    private func finishStartFailure(_ error: DictationError) {
        completion = nil
        stopEngine()
        isRecording = false
        isStarting = false
        lastError = error
    }

    private func beginAudioSession() {
        stopEngine()
        let recognizer = SFSpeechRecognizer(locale: pendingLocale)
            ?? SFSpeechRecognizer(locale: Locale.current)
            ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer, recognizer.isAvailable else {
            finishStartFailure(.recognizerUnavailable)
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
            finishStartFailure(.audioSessionFailed)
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
            finishStartFailure(.audioSessionFailed)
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
