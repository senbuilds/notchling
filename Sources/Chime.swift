// Chimes — only for the two moments that need you back: approval, done.
//
// No system sounds (Tink/Submarine are hard, "system notification" sounds).
// A soft bell is synthesised live: sine fundamental + slightly detuned
// partials, slow attack, exponential decay — like a wind chime at a distance.
// Loud enough to call you back, never loud enough to startle. 44.1k, no files.

import AVFoundation
import Foundation

private struct Note {
    let freq: Double
    let at: Double
    let decay: Double
    let gain: Double
}

@MainActor
final class Chime {
    static let shared = Chime()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var cache: [String: AVAudioPCMBuffer] = [:]

    private init() {
        format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    /// Render both waveforms up front — a second of audio is ~10⁵ sin() calls,
    /// and doing that on the first chime makes it land half a beat late.
    func prewarm() {
        _ = buffer(Self.permission, key: "permission")
        _ = buffer(Self.done, key: "done")
    }

    // MARK: - The two voices

    /// Approval: two taps rising a perfect fourth. Rising = a question.
    /// Pitched a little lower than "done", longer decay — a knock, then waiting.
    private static let permission: [Note] = [
        Note(freq: 587.33, at: 0.00, decay: 1.30, gain: 0.85),   // D5
        Note(freq: 783.99, at: 0.16, decay: 1.60, gain: 1.00),   // G5
    ]

    /// Done: C–E–G arpeggio, a light chime settling on a stable chord.
    private static let done: [Note] = [
        Note(freq: 523.25, at: 0.00, decay: 0.90, gain: 0.55),   // C5
        Note(freq: 659.25, at: 0.09, decay: 1.00, gain: 0.65),   // E5
        Note(freq: 783.99, at: 0.18, decay: 1.70, gain: 0.85),   // G5
        Note(freq: 1046.5, at: 0.27, decay: 2.00, gain: 0.40),   // C6, a touch of air
    ]

    func playPermission() { play(Self.permission, key: "permission") }
    func playDone()       { play(Self.done,       key: "done") }

    /// `Notchling --test-sound`: play both voices, then exit.
    func audition() {
        for (name, notes) in [("approval", Self.permission), ("done", Self.done)] {
            guard let buf = buffer(notes, key: name), let ch = buf.floatChannelData else { continue }
            var peak: Float = 0
            for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(ch[0][i])) }
            print(String(format: "▸ %@  %.1fs  peak %.2f",
                         name, Double(buf.frameLength) / format.sampleRate, peak))
        }
        playPermission()
        RunLoop.main.run(until: Date().addingTimeInterval(2.4))
        playDone()
        RunLoop.main.run(until: Date().addingTimeInterval(3.0))
    }

    // MARK: - Playback

    private func buffer(_ notes: [Note], key: String) -> AVAudioPCMBuffer? {
        if let cached = cache[key] { return cached }
        guard let made = render(notes) else { return nil }
        cache[key] = made
        return made
    }

    private func play(_ notes: [Note], key: String) {
        guard Config.shared.soundEnabled,
              let buf = buffer(notes, key: key) else { return }

        // Volume goes through the mixer, not re-synthesis: config edits apply at once.
        engine.mainMixerNode.outputVolume = Float(max(0, min(1, Config.shared.soundVolume)))

        // The system stops the engine when the output device changes; check every time.
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() }
            catch { return }   // no output device etc. — stay silent, never break the island
        }
        if !player.isPlaying { player.play() }
        player.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
    }

    // MARK: - Synthesis

    /// Fundamental + three partials, deliberately detuned (×2.01 / ×3.01):
    /// exact integer ratios sound like an organ; a little beating sounds like metal.
    /// Envelope: 12 ms cosine rise (no click) + exponential decay.
    private func render(_ notes: [Note]) -> AVAudioPCMBuffer? {
        let sr = format.sampleRate
        let tail = (notes.map { $0.at + $0.decay }.max() ?? 1) + 0.15
        let n = AVAudioFrameCount(tail * sr)

        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n),
              let ch = buf.floatChannelData else { return nil }
        buf.frameLength = n

        let partials: [(mult: Double, gain: Double)] = [
            (1.00, 1.00), (2.01, 0.24), (3.01, 0.09), (4.02, 0.035),
        ]
        let attack = 0.012
        let master = 0.20          // keep synthesis quiet; loudness lives in the mixer

        for i in 0..<Int(n) {
            let t = Double(i) / sr
            var s = 0.0

            for note in notes {
                let dt = t - note.at
                guard dt >= 0, dt < note.decay else { continue }

                let rise = dt < attack ? (1 - cos(.pi * dt / attack)) / 2 : 1
                let env = rise * exp(-dt * 4.5 / note.decay)

                var acc = 0.0
                for p in partials {
                    // higher partials die faster — real bells go bright, then warm
                    let pf = exp(-dt * 1.6 * (p.mult - 1) / note.decay)
                    acc += sin(2 * .pi * note.freq * p.mult * dt) * p.gain * pf
                }
                s += acc * env * note.gain
            }

            let v = Float(tanh(s * master))   // soft clip: stacking notes never distorts
            ch[0][i] = v
            ch[1][i] = v
        }
        return buf
    }
}
