import AVFoundation
import Foundation
import Observation
import Speech

// The engine's render callback is the sole writer until end() closes the request.
private final class SpeechAudioInput: @unchecked Sendable {
    private let lock = NSLock()
    private let request: SFSpeechAudioBufferRecognitionRequest
    private var ended = false

    init(_ request: SFSpeechAudioBufferRecognitionRequest) { self.request = request }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            if !ended { request.append(buffer) }
        }
    }

    func end() {
        lock.withLock {
            guard !ended else { return }
            ended = true
            request.endAudio()
        }
    }
}

@MainActor
@Observable
final class SpeechDictation {
    private(set) var text = ""
    private(set) var notice: String?
    private(set) var active = false
    private(set) var preparing = false
    private let engine = AVAudioEngine()
    private var audio: SpeechAudioInput?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var timer: Task<Void, Never>?
    private var sessionID = UUID()
    private var audioSessionActive = false

    func start(locale: String) async {
        guard !active, !preparing else { return }
        stop()
        let id = sessionID
        preparing = true
        defer { if sessionID == id { preparing = false } }
        notice = nil

        let authorized = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard sessionID == id else { return }
        guard authorized else {
            notice = "Autorisez la reconnaissance vocale dans Réglages."
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            notice = "La reconnaissance hors ligne est indisponible pour cette langue."
            return
        }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard sessionID == id else { return }
        guard microphone else {
            notice = "Autorisez le microphone dans Réglages."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            audioSessionActive = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw CocoaError(.featureUnsupported)
            }
            text = ""
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            let audio = SpeechAudioInput(request)
            self.audio = audio
            self.recognizer = recognizer
            input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
                audio.append(buffer)
            }
            recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let partial = result?.bestTranscription.formattedString
                let finished = result?.isFinal == true
                let failed = error != nil
                Task { @MainActor [weak self] in
                    guard let self, self.sessionID == id else { return }
                    if let partial { self.text = partial }
                    if failed && self.text.isEmpty { self.notice = "La reconnaissance vocale a été interrompue." }
                    if finished || failed { self.stop() }
                }
            }
            engine.prepare()
            try engine.start()
            active = true
            timer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(60)) }
                catch { return }
                self?.finish()
            }
        } catch {
            stop()
            notice = "Le microphone est indisponible."
        }
    }

    func finish() {
        guard active else { return }
        endCapture()
        let id = sessionID
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) }
            catch { return }
            guard let self, self.sessionID == id else { return }
            self.stop()
        }
    }

    func stop() {
        sessionID = UUID()
        preparing = false
        endCapture()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
    }

    func sendToKeyboard() {
        do {
            try DictationTransfer.send(text)
            notice = "Transcription disponible dans l’onglet Presse-papiers du clavier."
        } catch {
            notice = "Impossible d’accéder au conteneur partagé."
        }
    }

    private func endCapture() {
        timer?.cancel()
        timer = nil
        if let audio {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            audio.end()
            self.audio = nil
        }
        if audioSessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            audioSessionActive = false
        }
        active = false
    }
}
