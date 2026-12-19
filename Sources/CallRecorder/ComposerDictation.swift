import AVFoundation
import Combine
import Speech

protocol ComposerSpeechSession: AnyObject {
    var supported: Bool { get }
    func requestSpeech(_ reply: @escaping @MainActor (Bool) -> Void)
    func requestMicrophone(_ reply: @escaping @MainActor (Bool) -> Void)
    func listen(_ final: @escaping @MainActor (String?) -> Void) throws
    func finish()
    func cancel()
}

@MainActor final class ComposerDictation: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var error = ""

    private static weak var currentComposer: ComposerDictation?

    static func recordingWillStart() {
        currentComposer?.cancel()
    }

    private let makeSession: () -> ComposerSpeechSession
    private var session: ComposerSpeechSession?
    private var awaitingPermission = false

    init(makeSession: @escaping () -> ComposerSpeechSession = { LocalSpeechSession() }) {
        self.makeSession = makeSession
    }

    func start(allowed: @escaping () -> Bool, insert: @escaping (String) -> Void) {
        guard !active, allowed() else { return }
        let speech = makeSession()
        guard speech.supported else {
            error = "On-device dictation is unavailable for the current language."
            return
        }
        Self.currentComposer?.cancel()
        Self.currentComposer = self
        session = speech
        awaitingPermission = true
        error = ""
        active = true
        speech.requestSpeech { [weak self, weak speech] granted in
            guard let self, let speech, self.current(speech, allowed) else { return }
            guard granted else {
                self.fail("Allow Speech Recognition in System Settings to dictate.")
                return
            }
            speech.requestMicrophone { [weak self, weak speech] granted in
                guard let self, let speech, self.current(speech, allowed) else { return }
                guard granted else {
                    self.fail("Allow microphone access in System Settings to dictate.")
                    return
                }
                do {
                    self.awaitingPermission = false
                    try speech.listen { [weak self, weak speech] result in
                        guard let self, let speech, self.current(speech, allowed) else { return }
                        guard let text = result?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !text.isEmpty else {
                            self.fail("Couldn’t recognise speech on this Mac.")
                            return
                        }
                        self.cancel()
                        insert(text)
                    }
                } catch {
                    self.fail("Couldn’t start on-device dictation. Check the microphone and language settings.")
                }
            }
        }
    }

    private func current(_ speech: ComposerSpeechSession, _ allowed: () -> Bool) -> Bool {
        guard session === speech else { return false }
        guard allowed() else { cancel(); return false }
        return true
    }

    func stop() {
        guard !awaitingPermission else { cancel(); return }
        session?.finish()
    }

    func cancel() {
        if Self.currentComposer === self { Self.currentComposer = nil }
        let previous = session
        session = nil
        awaitingPermission = false
        previous?.cancel()
        active = false
        error = ""
    }

    private func fail(_ message: String) {
        cancel()
        error = message
    }
}

private final class LocalSpeechSession: ComposerSpeechSession {
    private let recogniser = SFSpeechRecognizer(locale: .current)
    private let engine = AVAudioEngine()
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private var task: SFSpeechRecognitionTask?
    private var tapped = false

    var supported: Bool { recogniser?.supportsOnDeviceRecognition == true }

    func requestSpeech(_ reply: @escaping @MainActor (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async { reply(status == .authorized) }
        }
    }

    func requestMicrophone(_ reply: @escaping @MainActor (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { reply(granted) }
        }
    }

    func listen(_ final: @escaping @MainActor (String?) -> Void) throws {
        guard let recogniser, supported, recogniser.isAvailable,
              SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw CocoaError(.featureUnsupported)
        }
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw CocoaError(.featureUnsupported) }
        task = recogniser.recognitionTask(with: request) { result, error in
            guard result?.isFinal == true || error != nil else { return }
            let text = error == nil ? result?.bestTranscription.formattedString : nil
            DispatchQueue.main.async { final(text) }
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [request] buffer, _ in
            request.append(buffer)
        }
        tapped = true
        try engine.start()
    }

    func finish() {
        guard tapped else { return }
        tapped = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request.endAudio()
    }

    func cancel() {
        finish()
        task?.cancel()
        task = nil
    }

    deinit { cancel() }
}
