// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): MorseKey.pas, MorseTbl.pas, FarnsKeyer.pas.
import Foundation

/// Turns text into the shaped envelope of its keying. This is Morse Runner's own keyer rather than
/// CWKit's: its edges, its spacing and its whole blocks are part of how the simulator behaves.
///
/// A word space is 5 units, not 7, so "PARIS " is 48 units, each sized to keep the speed right.
struct Keyer {
    /// In a message, the characters after this are 1 WPM faster (or slower): the quick 5NN.
    static let speedUp: Character = "<"
    static let speedDown: Character = ">"

    /// Farnsworth timing, for the SST: characters at one speed, the gaps stretched to give another.
    let farnsworth: Bool

    private static let rampLength = pascalRound(2.7 * 0.005 * Double(Audio.sampleRate))

    /// The edge of a dit or dah: a Blackman-Harris step, which has no key clicks.
    private static let rampOn: [Float] = {
        var total = 0.0
        let sums = (0..<rampLength).map { i -> Double in
            let x = 2 * .pi * Double(i) / Double(rampLength)
            total += 0.35875 - 0.48829 * cos(x) + 0.14128 * cos(2 * x) - 0.01168 * cos(3 * x)
            return total
        }
        return sums.map { Float($0 / total) }
    }()
    private static let rampOff = Array(rampOn.reversed())

    static let table: [Character: String] = [
        "1": ".----", "2": "..---", "3": "...--", "4": "....-", "5": ".....",
        "6": "-....", "7": "--...", "8": "---..", "9": "----.", "0": "-----",
        "A": ".-", "B": "-...", "C": "-.-.", "D": "-..", "E": ".", "F": "..-.", "G": "--.",
        "H": "....", "I": "..", "J": ".---", "K": "-.-", "L": ".-..", "M": "--", "N": "-.",
        "O": "---", "P": ".--.", "Q": "--.-", "R": ".-.", "S": "...", "T": "-", "U": "..-",
        "V": "...-", "W": ".--", "X": "-..-", "Y": "-.--", "Z": "--..",
        "/": "-..-.", ".": ".-.-.-", ",": "--..--", "?": "..--..", "=": "-...-",
    ]

    private enum Element {
        case mark(units: Int)
        /// `after` a character, one unit of the gap has already been sent.
        case gap(units: Int, afterCharacter: Bool)
        case speed(Int)
    }

    private func elements(_ text: String) -> [Element] {
        var result: [Element] = []
        var lastGap: Int?
        for character in text {
            switch character {
            case Self.speedUp: result.append(.speed(1))
            case Self.speedDown: result.append(.speed(-1))
            case " ":
                if farnsworth {
                    if let lastGap, case .gap(units: 3, afterCharacter: true) = result[lastGap], lastGap == result.count - 1 {
                        result[lastGap] = .gap(units: 5, afterCharacter: true)
                    } else {
                        result.append(.gap(units: 5, afterCharacter: false))
                        lastGap = result.count - 1
                    }
                } else {
                    result.append(.gap(units: 2, afterCharacter: false))
                    lastGap = result.count - 1
                }
            default:
                guard let code = Self.table[character] else { continue }
                for sign in code { result.append(.mark(units: sign == "." ? 1 : 3)) }
                result.append(.gap(units: 3, afterCharacter: true))
                lastGap = result.count - 1
            }
        }
        // The gap after the message, a little longer than between characters.
        if let lastGap {
            if case .gap(_, true) = result[lastGap] {
                result[lastGap] = .gap(units: 4, afterCharacter: true)
            } else if !farnsworth {
                result[lastGap] = .gap(units: 3, afterCharacter: false)
            }
        }
        return result
    }

    /// `text` as an envelope from 0 to 1, padded to whole blocks.
    func envelope(_ text: String, speed: Int, characterSpeed: Int) -> [Float] {
        let rate = Double(Audio.sampleRate)
        var wpm = max(1, speed)
        var unit: Int
        var gapUnit: Int
        if farnsworth {
            let character = Double(max(characterSpeed, wpm))
            unit = pascalRound(60 * rate / character / 48)
            gapUnit = pascalRound((60 / Double(wpm) - 31 * 60 / character / 48) * rate / 17)
        } else {
            unit = pascalRound(1.25 * rate / Double(wpm))
            gapUnit = unit
        }

        let elements = elements(text)
        var result: [Float] = []
        var position = 0
        func ensure(_ count: Int) {
            if result.count < count { result.append(contentsOf: repeatElement(0, count: count - result.count)) }
        }
        for element in elements {
            switch element {
            case .speed(let change):
                wpm = max(1, wpm + change)
                unit = pascalRound(1.25 * rate / Double(wpm))
                gapUnit = unit
            case .mark(let units):
                let ramp = Self.rampLength
                let off = position + units * unit
                ensure(off + ramp)
                for i in 0..<ramp { result[position + i] = Self.rampOn[i] }
                if off > position + ramp { for i in (position + ramp)..<off { result[i] = 1 } }
                for i in 0..<ramp { result[off + i] = Self.rampOff[i] }
                position = off + unit
            case .gap(let units, let afterCharacter):
                // The unit already sent after a character was at character speed.
                position += units * gapUnit - (afterCharacter ? unit : 0)
            }
        }
        let blocks = (position + Audio.blockSize - 1) / Audio.blockSize
        let length = blocks * Audio.blockSize
        ensure(length)
        if result.count > length { result.removeLast(result.count - length) }
        return result
    }

    /// How long a word is, in units. The HST scores calls by it.
    static func length(_ text: String) -> Int {
        text.reduce(-3) { total, character in
            (table[character] ?? "").reduce(total + 2) { $0 + ($1 == "." ? 2 : 4) }
        }
    }

    static func canSend(_ text: String) -> Bool { text.allSatisfy { $0 == " " || table[$0] != nil } }
}
