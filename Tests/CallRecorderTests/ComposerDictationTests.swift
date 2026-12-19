import Testing
@testable import CallRecorder

private final class FakeSpeech: ComposerSpeechSession {
    var supported = true
    var speech: (@MainActor (Bool) -> Void)?
    var microphone: (@MainActor (Bool) -> Void)?
    var result: (@MainActor (String?) -> Void)?
    var finished = false
    var cancelled = false

    func requestSpeech(_ reply: @escaping @MainActor (Bool) -> Void) { speech = reply }
    func requestMicrophone(_ reply: @escaping @MainActor (Bool) -> Void) { microphone = reply }
    func listen(_ final: @escaping @MainActor (String?) -> Void) throws { result = final }
    func finish() { finished = true }
    func cancel() { cancelled = true }

    @MainActor func grant() {
        speech?(true)
        microphone?(true)
    }
}

@MainActor @Suite struct ComposerDictationTests {
    @Test func unsupportedLanguageDoesNotRequestPermissions() {
        let fake = FakeSpeech()
        fake.supported = false
        let composer = ComposerDictation { fake }
        composer.start(allowed: { true }) { _ in Issue.record("Unexpected text") }
        #expect(!composer.active && !composer.error.isEmpty)
        #expect(fake.speech == nil)
    }

    @Test func permissionDenialStopsCapture() {
        for grantSpeech in [true, false] {
            let fake = FakeSpeech()
            let composer = ComposerDictation { fake }
            composer.start(allowed: { true }) { _ in Issue.record("Unexpected text") }
            fake.speech?(grantSpeech)
            if grantSpeech { fake.microphone?(false) }
            #expect(fake.cancelled && !composer.active)
            #expect(!composer.error.isEmpty)
            #expect(fake.result == nil)
        }
    }

    @Test func releasingWhilePromptedCannotStartCaptureLater() {
        let fake = FakeSpeech()
        let composer = ComposerDictation { fake }
        composer.start(allowed: { true }) { _ in Issue.record("Unexpected text") }
        composer.stop()
        fake.grant()
        #expect(fake.cancelled && !composer.active)
        #expect(fake.microphone == nil)
    }

    @Test func checksPolicyBeforeCaptureAndInsertion() {
        for revokeEarly in [true, false] {
            let fake = FakeSpeech()
            let composer = ComposerDictation { fake }
            var allowed = true
            composer.start(allowed: { allowed }) { _ in Issue.record("Unexpected text") }
            fake.speech?(true)
            allowed = !revokeEarly
            fake.microphone?(true)
            if revokeEarly { #expect(fake.result == nil) }
            allowed = false
            fake.result?("Discard")
            #expect(fake.cancelled && !composer.active)
        }
    }

    @Test func onlyCurrentSessionInsertsOnceAfterFinish() {
        let first = FakeSpeech(), second = FakeSpeech()
        var sessions = [first, second]
        let composer = ComposerDictation { sessions.removeFirst() }
        var messages = [String]()
        composer.start(allowed: { true }) { messages.append($0) }
        first.grant()
        composer.cancel()
        composer.start(allowed: { true }) { messages.append($0) }
        second.grant()
        composer.stop()
        first.result?("Old")
        #expect(second.finished && composer.active && messages.isEmpty)
        second.result?(" Draft ")
        second.result?("Repeat")
        #expect(messages == ["Draft"])
        #expect(!composer.active && composer.error.isEmpty)
    }

    @Test func recorderTakesPriorityOverLateSpeech() {
        let fake = FakeSpeech()
        let composer = ComposerDictation { fake }
        composer.start(allowed: { true }) { _ in Issue.record("Inserted after recording started") }
        fake.grant()
        ComposerDictation.recordingWillStart()
        fake.result?("Discard")
        #expect(fake.cancelled && !composer.active)
    }
}
