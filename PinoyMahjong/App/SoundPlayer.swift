import AVFoundation

/// Placeholder sound layer: short synthesized tones generated at runtime so
/// v1 ships no audio assets. Swap for real samples later without touching
/// call sites.
@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()

    enum Effect {
        case draw, discard, claim, win
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    /// The graph (attach/connect) is built once; starting the engine is
    /// retried on demand, because a phone call, Siri, or another app's audio
    /// stops it and it never restarts on its own.
    private var graphBuilt = false
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        // Interruption ended / engine reconfigured (route change, sample-rate
        // change): drop the stopped state so the next effect restarts it.
        for name in [AVAudioSession.interruptionNotification, Notification.Name.AVAudioEngineConfigurationChange] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    SoundPlayer.shared.handleAudioReset()
                }
            })
        }
    }

    private func handleAudioReset() {
        // A configuration change invalidates cached buffers' format.
        if engine.isRunning == false {
            buffers.removeAll()
        }
    }

    private func startIfNeeded() {
        if !graphBuilt {
            graphBuilt = true
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: nil)
            engine.mainMixerNode.outputVolume = 0.35
        }
        guard !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        do {
            try engine.start()
            player.play()
        } catch {
            // Still interrupted (e.g. mid-call): stay silent, retry next effect.
        }
    }

    func play(_ effect: Effect) {
        startIfNeeded()
        guard engine.isRunning else { return }
        if !player.isPlaying { player.play() }
        let buffer: AVAudioPCMBuffer?
        switch effect {
        case .draw:
            buffer = tone(key: "draw", frequencies: [880], duration: 0.06, decay: 18)
        case .discard:
            // Two quick partials read as a tile clack.
            buffer = tone(key: "discard", frequencies: [1600, 2400], duration: 0.05, decay: 30)
        case .claim:
            buffer = tone(key: "claim", frequencies: [660, 990], duration: 0.16, decay: 10)
        case .win:
            buffer = tone(key: "win", frequencies: [523.25, 659.25, 783.99], duration: 0.7, decay: 3)
        }
        if let buffer {
            player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        }
    }

    private func tone(key: String, frequencies: [Double], duration: Double, decay: Double) -> AVAudioPCMBuffer? {
        if let cached = buffers[key] { return cached }
        let format = engine.mainMixerNode.outputFormat(forBus: 0)
        let sampleRate = format.sampleRate
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        buffer.frameLength = frames
        for channel in 0..<Int(format.channelCount) {
            guard let samples = buffer.floatChannelData?[channel] else { continue }
            for frame in 0..<Int(frames) {
                let t = Double(frame) / sampleRate
                let envelope = exp(-decay * t)
                var value = 0.0
                for frequency in frequencies {
                    value += sin(2 * .pi * frequency * t)
                }
                samples[frame] = Float(value / Double(frequencies.count) * envelope)
            }
        }
        buffers[key] = buffer
        return buffer
    }
}
