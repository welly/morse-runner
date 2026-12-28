// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Log.pas.
import Foundation

/// A contact in the log, checked against what the other station really sent.
public struct Contact: Identifiable, Equatable, Sendable {
    public let id: Int
    /// Seconds into the contest.
    public let time: Double
    public let call: String
    /// Signal report or name.
    public let exchange1: String
    /// Serial number, state, or member number.
    public let exchange2: String
    let multiplier: String
    public let isDupe: Bool
    public internal(set) var speed = ""

    struct Truth: Equatable, Sendable {
        let call: String
        let exchange1: String
        let exchange2: String
    }
    /// What was sent, once the other station has this contact in their log too.
    var truth: Truth?
    /// Still waiting to hear whether they have.
    public internal(set) var isPending = true

    /// They don't have this contact.
    public var isNotInLog: Bool { truth == nil && !isPending }
    public var callIsWrong: Bool { truth.map { $0.call != call } ?? false }
    public var exchange1IsWrong: Bool { truth.map { $0.exchange1 != exchange1 } ?? false }
    public var exchange2IsWrong: Bool { truth.map { $0.exchange2 != exchange2 } ?? false }

    public var isGood: Bool {
        truth != nil && !isDupe && !callIsWrong && !exchange1IsWrong && !exchange2IsWrong
    }

    /// "NIL", or what should have been logged.
    public var corrections: String {
        guard let truth else { return isPending ? "" : "NIL" }
        var parts: [String] = []
        if isDupe { parts.append("DUP") }
        if callIsWrong { parts.append(truth.call) }
        if exchange1IsWrong { parts.append(truth.exchange1) }
        if exchange2IsWrong { parts.append(truth.exchange2) }
        return parts.joined(separator: " ")
    }
}

public struct Score: Equatable, Sendable {
    public var points = 0
    public var multipliers = 0
    public var total: Int { points * multipliers }

    init() {}
    init(_ contacts: some Sequence<Contact>) {
        var seen = Set<String>()
        for contact in contacts {
            points += 1
            if !contact.multiplier.isEmpty { seen.insert(contact.multiplier) }
        }
        multipliers = seen.count
    }
}

/// The whole log. Scores are worked out from it afresh each time it changes.
public struct ContestLog: Equatable, Sendable {
    public internal(set) var contacts: [Contact] = [] {
        didSet {
            raw = Score(contacts)
            verified = Score(contacts.lazy.filter(\.isGood))
        }
    }
    /// As logged.
    public private(set) var raw = Score()
    /// Without mistakes.
    public private(set) var verified = Score()

    public init() {}

    func contains(_ call: String) -> Bool { contacts.contains { $0.call == call && $0.isGood } }

    /// Contacts an hour, over the last five minutes.
    func rate(at time: Double) -> Int {
        guard time > 0 else { return 0 }
        let period = min(300, time)
        let count = contacts.reversed().prefix { $0.time > time - period }.count
        return pascalRound(Double(count) / period * 3600)
    }

    /// Contacts in each five minutes.
    public func histogram(minutes: Int) -> [Int] {
        var bins = [Int](repeating: 0, count: max(1, (minutes + 4) / 5))
        for contact in contacts { bins[min(Int(contact.time / 300), bins.count - 1)] += 1 }
        return bins
    }
}
