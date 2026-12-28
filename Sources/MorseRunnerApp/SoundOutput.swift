// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import AVFoundation
import RunnerCore

/// Plays the session. Blocks are made on a queue of their own, a few ahead, so a busy window can't interrupt the sound.
final class SoundOutput: @unchecked Sendable {
    /// About 140 ms: enough not to break up, short enough that keys feel immediate.
    private static let blocksAhead = 3

    private let session: Session
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: Double(Audio.sampleRate), channels: 1)!
    private let queue = DispatchQueue(label: "radio.g3ajm.MorseRunner.sound", qos: .userInteractive)
    // Used only on the queue.
    private var scheduled = 0
    private var generation = 0
    private var isPlaying = false
    private let onFailure: @Sendable (String) -> Void

    init(session: Session, onFailure: @escaping @Sendable (String) -> Void) {
        self.session = session
        self.onFailure = onFailure
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        // Headphones plugged in, or another output chosen.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { if self.isPlaying { self.restart() } }
        }
    }

    func start() { queue.async { self.restart() } }

    func stop() {
        queue.async {
            self.generation += 1
            self.isPlaying = false
            self.player.stop()
            self.engine.pause()
        }
    }

    private func restart() {
        generation += 1
        scheduled = 0
        player.stop()
        do {
            engine.prepare()
            try engine.start()
        } catch {
            isPlaying = false
            onFailure("There is no sound output: \(error.localizedDescription)")
            return
        }
        isPlaying = true
        fill()
        player.play()
    }

    private func fill() {
        while scheduled < Self.blocksAhead, let samples = session.nextBlock() {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
            buffer.frameLength = buffer.frameCapacity
            buffer.floatChannelData![0].update(from: samples, count: samples.count)
            scheduled += 1
            let current = generation
            player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { [weak self] _ in
                guard let self else { return }
                self.queue.async {
                    guard current == self.generation else { return }
                    self.scheduled -= 1
                    self.fill()
                    if self.scheduled == 0 { self.isPlaying = false; self.engine.pause() }
                }
            }
        }
    }
}
