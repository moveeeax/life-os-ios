import AVFoundation
import Observation
import Speech

/// The sheet's microphone: speech in Russian into text as it is heard, by
/// the system's recognizer, from AVAudioEngine's input.
///
/// The audio session goes to .playAndRecord with .defaultToSpeaker while it
/// listens and back to what Ani's `Voice` plays with (.playback, spokenAudio)
/// when it stops, so her voice is not left on the earpiece or muted.
@MainActor
@Observable
final class Dictation {
    enum Failure: Error {
        /// The microphone or speech recognition is not allowed.
        case denied
        /// No recognizer for Russian, or it cannot run now.
        case unavailable
    }

    private(set) var listening = false
    /// What is heard so far.
    private(set) var text = ""

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru_RU"))

    func start() async throws {
        guard !listening else { return }
        guard await Self.speechAllowed() else { throw Failure.denied }
        guard await AVAudioApplication.requestRecordPermission() else { throw Failure.denied }
        guard let recognizer, recognizer.isAvailable else { throw Failure.unavailable }

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { restore(); throw Failure.unavailable }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.feed(request))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            restore()
            throw Failure.unavailable
        }
        text = ""
        self.engine = engine
        self.request = request
        task = recognizer.recognitionTask(with: request, resultHandler: Self.heard(self))
        listening = true
    }

    /// Stops listening; the last words still arrive into `text`.
    func stop() {
        guard listening else { return }
        listening = false
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        request?.endAudio()
        request = nil
        restore()
    }

    /// Stops listening and waits, a second and a half at most, for the
    /// recognizer's final words; what is heard by then.
    func finish() async -> String {
        stop()
        for _ in 0..<15 where task != nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return text
    }

    private func got(_ words: String?, final: Bool, failed: Bool) {
        if let words { text = words }
        if final || failed {
            task = nil
            stop()
        }
    }

    /// The session as `Voice` sets it, given back to other apps.
    private func restore() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.playback, mode: .spokenAudio)
    }

    // The recognizer and the audio tap call back on their own threads: their
    // closures are made here, outside the main actor (as in Voice).

    private nonisolated static func speechAllowed() async -> Bool {
        await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }

    private nonisolated static func feed(_ request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let request = request
        return { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func heard(_ owner: Dictation)
        -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak owner] result, error in
            let words = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in owner?.got(words, final: final, failed: failed) }
        }
    }
}
