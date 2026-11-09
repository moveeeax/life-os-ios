import Accelerate
import AVFoundation
import os

/// Ani's voice: plays a recorded line and reads it as it plays, for the lips,
/// as the site does (life-os-cpp, frontend/src/pages/now/ani/voice.ts).
/// Loudness opens the jaw; where the sound's energy sits (its spectral
/// centroid over 200 Hz-4 kHz) picks the vowel: low for O and U, high for I
/// and E, A in between.
@MainActor
final class Voice {
    struct Mouth {
        var open: Float = 0
        var a: Float = 0, i: Float = 0, u: Float = 0, e: Float = 0, o: Float = 0
    }

    /// What the audio thread last measured.
    private final class Meter: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: (rms: Float(0), centroid: Float(0.5)))
        func set(_ rms: Float, _ centroid: Float) { lock.withLock { $0 = (rms, centroid) } }
        func get() -> (rms: Float, centroid: Float) { lock.withLock { $0 } }
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let meter = Meter()
    private var mouth = Mouth()
    private(set) var speaking = false

    init() {
        engine.attach(player)
    }

    /// Plays a line (MP3 from the server, or another type by its extension);
    /// returns when it ends.
    func say(_ audio: Data, type: String = "mp3") async {
        stop()
        let url = FileManager.default.temporaryDirectory.appending(path: "ani-line.\(type)")
        guard (try? audio.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)

        let format = file.processingFormat
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let meter = self.meter
        let rate = Float(format.sampleRate)
        guard let made = try? vDSP.DiscreteFourierTransform(previous: nil, count: 1024, direction: .forward,
                                                            transformType: .complexComplex, ofType: Float.self)
        else { return }
        nonisolated(unsafe) let dft = made
        player.installTap(onBus: 0, bufferSize: 1024, format: format,
                          block: Self.tap(meter: meter, dft: dft, sampleRate: rate))
        do { try engine.start() } catch { return }
        speaking = true
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack,
                                completionHandler: Self.ended(done))
            player.play()
        }
        stop()
    }

    func stop() {
        guard speaking else { return }
        player.stop()
        player.removeTap(onBus: 0)
        meter.set(0, 0.5)
        speaking = false
    }

    /// The mouth for this frame, eased as on the site.
    func read(_ dt: Float) -> Mouth {
        let (rms, centroid) = speaking ? meter.get() : (0, 0.5)
        // Speech sits around 0.02-0.2 RMS; below the floor is a pause.
        let open = min(1, max(0, (rms - 0.015) * 7))
        // Lips move fast but not in steps: opening quicker than closing.
        mouth.open += (open - mouth.open) * min(1, dt * (open > mouth.open ? 28 : 16))
        let w = mouth.open
        let lo = max(0, 1 - centroid * 2.2)
        let hi = max(0, centroid * 2.2 - 1.2)
        let mid = max(0, 1 - lo - hi)
        let k = min(1, dt * 20)
        mouth.a += (w * mid - mouth.a) * k
        mouth.o += (w * lo * 0.7 - mouth.o) * k
        mouth.u += (w * lo * 0.3 - mouth.u) * k
        mouth.e += (w * hi * 0.6 - mouth.e) * k
        mouth.i += (w * hi * 0.4 - mouth.i) * k
        return mouth
    }

    // AVFAudio calls the tap and the end of a line on its own threads: their
    // closures are made here, outside the main actor, or Swift's isolation
    // check stops the app when they run.
    private nonisolated static func tap(meter: Meter, dft: vDSP.DiscreteFourierTransform<Float>,
                                        sampleRate: Float) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let dft = dft
        return { buffer, _ in measure(buffer, dft: dft, sampleRate: sampleRate, into: meter) }
    }

    private nonisolated static func ended(_ done: CheckedContinuation<Void, Never>)
        -> @Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void {
        { _ in done.resume() }
    }

    /// RMS and the spectral centroid of a buffer (audio thread).
    private nonisolated static func measure(_ buffer: AVAudioPCMBuffer, dft: vDSP.DiscreteFourierTransform<Float>,
                                            sampleRate: Float, into meter: Meter) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        let n = 1024
        let count = Int(buffer.frameLength)
        guard count >= n else { return }
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(n))

        let real = Array(UnsafeBufferPointer(start: samples, count: n))
        let out = dft.transform(real: real, imaginary: [Float](repeating: 0, count: n))
        let hz = sampleRate / Float(n)
        var num: Float = 0, den: Float = 0
        for k in Int(200 / hz)..<min(n / 2, Int(4000 / hz)) {
            let p = (out.real[k] * out.real[k] + out.imaginary[k] * out.imaginary[k]).squareRoot()
            num += p * Float(k) * hz
            den += p
        }
        let centroid = den > 0 ? min(1, max(0, (num / den - 600) / 1800)) : 0.5
        meter.set(rms, centroid)
    }
}
