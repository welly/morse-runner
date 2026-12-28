// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

/// Works a contest by itself, using only the keys a person has. It cheats when copying: it asks the
/// simulator who is calling, then makes as many mistakes as it is told to.
public final class AutomaticOperator {
    public let session: Session
    private let random: RandomSource
    /// The chance of copying each thing wrongly.
    private let mistakes: Double
    private var wait = 0
    private var typed: String?

    public init(session: Session, mistakes: Double = 0, seed: UInt64 = 1) {
        self.session = session
        self.mistakes = mistakes
        random = RandomSource(seed: seed)
    }

    /// Call once for each block of sound.
    public func tick() {
        enum Step { case none, busy, cq, answer(String), copy(String, String), repeatExchange }
        let step: Step = session.withContest { contest in
            guard contest.me.state != .sending else { return .busy }
            let callers = contest.stations.compactMap { $0 as? DxStation }
            // Wait for everyone to finish, as a polite operator would.
            if callers.contains(where: { $0.state == .sending }) { return .busy }
            if let typed, let caller = callers.first(where: { $0.myCall == typed }) {
                switch caller.op.state {
                case .needEnd:
                    let sent = caller.sentTruth
                    if contest.kind.hasOneField { return .copy("", sent.exchange1 + " " + sent.exchange2) }
                    return .copy(sent.exchange1, sent.format.second == .nothing ? "" : sent.exchange2)
                case .needNr, .needCall, .needCallNr: return .repeatExchange
                default: return .answer(typed)
                }
            }
            let waiting = callers.filter { $0.op.state == .needQso && !$0.op.isGhosting }
            guard let caller = waiting.max(by: { $0.amplitude < $1.amplitude }) else { return .cq }
            return .answer(caller.myCall)
        } ?? .none

        if case .busy = step { wait = 8; return }
        wait -= 1
        guard wait <= 0 else { return }
        wait = 40
        switch step {
        case .none, .busy: break
        case .cq:
            typed = nil
            session.press(.wipe)
            session.press(.enter)
        case .answer(let call):
            typed = call
            session.press(.wipe)
            session.edit(.call, call)
            session.press(.enter)
        case .repeatExchange:
            session.press(.callAndExchange)
        case .copy(let first, var second):
            if random.chance(mistakes) {
                // A wrong section, or a wrong figure.
                second = second.contains(" ") ? second.dropLast(3).trimmingCharacters(in: .whitespaces) + " KY" : "1" + second.dropLast()
            }
            session.edit(.exchange1, first)
            session.edit(.exchange2, second)
            session.press(.enter)
            typed = nil
            wait = 2
        }
    }
}
