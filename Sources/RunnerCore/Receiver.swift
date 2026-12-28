// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): MovAvg.pas, QuickAvg.pas, Mixers.pas, VolumCtl.pas, Qsb.pas.
import Accelerate
import Foundation

/// Several moving averages in a row, on a complex signal: the receiver's CW filter, and the slow
/// noise behind QSB. The original's running sums were single precision and drifted, so it swapped
/// between two filters; double precision doesn't need that.
struct BoxcarFilter {
    let points: Int
    private let passes: Int
    private let scale: Double
    private var history: [Double]
    private var sums: [Double]
    private var position = 0

    init(points: Int, passes: Int = 3, gainDB: Double = 0) {
        self.points = max(1, points)
        self.passes = passes
        scale = pow(10, 0.05 * gainDB) * pow(Double(self.points), -Double(passes))
        history = Array(repeating: 0, count: self.points * passes * 2)
        sums = Array(repeating: 0, count: passes * 2)
    }

    mutating func filter(re: Double, im: Double) -> (re: Double, im: Double) {
        var re = re, im = im
        var slot = position * passes * 2
        for pass in 0..<passes {
            let i = pass * 2
            sums[i] += re - history[slot]
            history[slot] = re
            re = sums[i]
            sums[i + 1] += im - history[slot + 1]
            history[slot + 1] = im
            im = sums[i + 1]
            slot += 2
        }
        position += 1
        if position == points { position = 0 }
        return (re * scale, im * scale)
    }
}

/// Shifts the filtered signal up to the operator's chosen pitch.
struct Modulator {
    private let sine: [Double]
    private let cosine: [Double]
    private var position = 0

    init(pitch: Int) {
        // A whole number of samples per cycle, as in the original, so the pitch is approximate.
        let count = max(2, pascalRound(Double(Audio.sampleRate) / Double(pitch)))
        sine = (0..<count).map { sin(2 * .pi * Double($0) / Double(count)) }
        cosine = (0..<count).map { cos(2 * .pi * Double($0) / Double(count)) }
    }

    mutating func modulate(re: Double, im: Double) -> Double {
        let value = re * sine[position] - im * cosine[position]
        position += 1
        if position == sine.count { position = 0 }
        return value
    }
}

/// The receiver's AGC: looks both ways along the signal, so strong stations are turned down before they start.
struct AGC {
    private static let maxOut = 20000.0
    private static let attack = 155
    private static let hold = 155
    private static let length = 2 * (attack + hold) + 1
    private static let noiseIn = pow(10, 0.05 * 76)
    private static let noiseOut = min(0.25 * maxOut, pow(10, 0.05 * 76))
    private static let beta = noiseIn / log(maxOut / (maxOut - noiseOut))

    private static let shape: [Float] = {
        var shape = [Float](repeating: 0, count: length)
        for i in 0..<attack {
            let value = Float(log(0.5 - 0.5 * cos(Double(i + 1) * .pi / Double(attack + 1))))
            shape[i] = value
            shape[length - 1 - i] = value
        }
        return shape
    }()

    private var samples = [Double](repeating: 0, count: length)
    /// Log magnitudes, stored twice so that any window of `length` is in one piece.
    private var magnitudes = [Float](repeating: 0, count: 2 * length)
    private var weighted = [Float](repeating: 0, count: length)
    private var position = 0

    mutating func process(_ value: Double) -> Double {
        let length = Self.length
        samples[position] = value
        let magnitude = Float(log(abs(value) + 1e-10))
        magnitudes[position] = magnitude
        magnitudes[position + length] = magnitude
        position += 1
        if position == length { position = 0 }

        var peak: Float = 0
        magnitudes.withUnsafeBufferPointer { window in
            vDSP_vadd(window.baseAddress! + position, 1, Self.shape, 1, &weighted, 1, vDSP_Length(length))
        }
        vDSP_maxv(weighted, 1, &peak, vDSP_Length(length))
        let envelope = exp(Double(max(peak, 1e-10)))
        let gain = Self.maxOut * (1 - exp(-envelope / Self.beta)) / envelope
        return samples[(position + length / 2) % length] * gain
    }
}

/// Fading: a Rayleigh channel. A narrow bandwidth is slow QSB, a wide one is auroral flutter.
struct Fading {
    private static let step = Audio.blockSize / 4
    private var filter: BoxcarFilter
    private var gain = 1.0

    init(bandwidth: Double, random: RandomSource) {
        filter = BoxcarFilter(points: Int((0.37 * Double(Audio.sampleRate) / (Double(Self.step) * bandwidth)).rounded(.up)))
        for _ in 0...(filter.points * 3) { gain = nextGain(random) }
    }

    private mutating func nextGain(_ random: RandomSource) -> Double {
        let (re, im) = filter.filter(re: random.uniform(), im: random.uniform())
        return sqrt((re * re + im * im) * 3 * Double(filter.points))
    }

    mutating func apply(to block: inout [Float], random: RandomSource) {
        for part in 0..<(block.count / Self.step) {
            let change = (nextGain(random) - gain) / Double(Self.step)
            for i in part * Self.step ..< (part + 1) * Self.step {
                block[i] *= Float(gain)
                gain += change
            }
        }
    }
}
