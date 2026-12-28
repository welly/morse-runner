// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): RndFunc.pas.
import Foundation

/// The simulator's only source of chance. Seeded, so a contest can be repeated in tests.
public final class RandomSource {
    private var state: UInt64

    public init(seed: UInt64 = UInt64.random(in: .min ... .max)) { state = seed }

    /// SplitMix64.
    private func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0 ..< 1
    func unit() -> Double { Double(next() >> 11) * 0x1p-53 }

    /// 0 ..< count (0 when count is 0)
    func below(_ count: Int) -> Int { min(Int(unit() * Double(count)), max(0, count - 1)) }

    func chance(_ probability: Double) -> Bool { unit() < probability }

    /// Never zero, so it can go into a logarithm.
    private func positive() -> Double { 1 - unit() }

    func normal() -> Double { sqrt(-2 * log(positive())) * cos(2 * .pi * unit()) }

    /// A bell curve around `mean`, redrawn until it is within `limit` of it.
    func gaussian(mean: Double, limit: Double) -> Double {
        while true {
            let value = normal() * 0.5 * limit
            if abs(value) <= limit { return mean + value }
        }
    }

    func rayleigh(mean: Double) -> Double { mean * sqrt(-log(positive()) - log(positive())) }

    /// -1 ..< 1
    func uniform() -> Double { 2 * unit() - 1 }

    func uShaped() -> Double { sin(.pi * (unit() - 0.5)) }

    func poisson(mean: Double) -> Int {
        let g = exp(-mean)
        var t = 1.0
        for n in 0..<30 {
            t *= unit()
            if t <= g { return n }
        }
        return 30
    }
}

/// Pascal's Round: halves go to the even number.
func pascalRound(_ x: Double) -> Int { Int(x.rounded(.toNearestOrEven)) }

/// Sound is made in blocks; the simulation's clock ticks once per block.
public enum Audio {
    public static let sampleRate = 11025
    public static let blockSize = 512
    /// Samples are scaled as 16-bit audio until the last moment.
    static let fullScale = 32768.0

    static func seconds(blocks: Int) -> Double { Double(blocks * blockSize) / Double(sampleRate) }
    static func blocks(seconds: Double) -> Int { pascalRound(Double(sampleRate) / Double(blockSize) * seconds) }
}
