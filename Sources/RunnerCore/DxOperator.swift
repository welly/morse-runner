// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): DxOper.pas.
import Foundation

enum OperatorState {
    /// Waiting for the contact before to finish.
    case needPreviousEnd
    /// Calling, and waiting to hear their own call.
    case needQso
    /// Been called; waiting for the exchange.
    case needNr
    /// Has the exchange, but their call was wrong.
    case needCall
    /// Their call was wrong, and the exchange is still to come.
    case needCallNr
    /// Has everything; waiting for TU.
    case needEnd
    case done, failed
}

enum CallMatch { case no, yes, almost }

/// The person at the other end: what they heard, how patient they are and what they say next.
final class DxOperator {
    static let fullPatience = 5
    /// "?" alone could be anybody.
    private static let lowConfidence = 2

    let call: String
    /// 1 to 3
    let skill: Int
    private unowned let contest: Contest
    private var random: RandomSource { contest.random }
    /// Fixed, so they answer in the same way each time.
    private let habit: Double

    var state = OperatorState.done
    /// How many more silences they will put up with. At 0 they are "ghosting": listening, but no longer sending.
    private(set) var patience = 0
    private(set) var repeats = 1
    /// How well the call last sent matches theirs, 0 to 100.
    private(set) var confidence = 0
    private var lastCheckedCall = ""
    private var lastMatch = CallMatch.no
    private var silences = 0
    private var incompleteCalls = 0
    private var requests = 0
    private var sentCorrectionAndExchange = false
    var onSlowDown: ((Double?) -> Void)?

    init(call: String, contest: Contest) {
        self.call = call
        self.contest = contest
        habit = contest.random.unit()
        skill = 1 + contest.random.below(3)
        setState(.needPreviousEnd)
    }

    var isGhosting: Bool { patience == 0 }

    // MARK: Timing

    private var isHST: Bool { contest.settings.isHST }

    func sendDelay() -> Int {
        if state == .needPreviousEnd { return Station.never }
        if isHST { return Audio.blocks(seconds: 0.05 + 0.5 * random.unit() * 10 / Double(contest.settings.wpm)) }
        return Audio.blocks(seconds: 0.1 + 0.5 * random.unit())
    }

    func replyTimeout() -> Int {
        let blocks = Double(Audio.blocks(seconds: isHST ? 60 / Double(contest.settings.wpm) : Double(6 - skill)))
        return pascalRound(random.gaussian(mean: blocks, limit: blocks / 2))
    }

    func pickSpeed() -> (overall: Int, character: Int) {
        let settings = contest.settings
        if isHST { return (settings.wpm, settings.wpm) }
        let slower = settings.wpm < 15 ? min(settings.slowerBy, 4) : settings.slowerBy
        let speed = pascalRound(Double(settings.wpm - slower) + Double(slower + settings.fasterBy) * random.unit())
        return (speed, contest.keyer.farnsworth ? max(speed, settings.farnsworthCharacterSpeed) : speed)
    }

    /// Early in a contest, numbers grow with the time and the operator's skill.
    func serialNumber() -> Int { 1 + pascalRound(random.unit() * contest.minutes * Double(skill)) }

    // MARK: Patience

    private func losePatience() {
        guard state != .done else { return }
        if patience > 0 { patience -= 1 }
        if patience == 0 {
            switch state {
            case .needPreviousEnd, .needQso:
                state = .failed
            case .needCallNr, .needCall, .needEnd:
                if contest.settings.callersStay && silences < 3 {
                    gainPatience(1)
                } else {
                    state = .failed
                }
            default: break
            }
            if patience == 0 { return }
        }

        guard contest.settings.callersSlowDown, !contest.settings.lids,
              [.needCall, .needCallNr, .needNr, .needEnd].contains(state),
              incompleteCalls >= (skill == 3 ? 4 : 3) else { return }
        let drop = [0.20, 0.16, 0.12][skill - 1]
        onSlowDown?(incompleteCalls >= 4 ? drop + 0.02 : drop)
    }

    private func gainPatience(_ value: Int = 0) {
        guard state != .done else { return }
        if value > 0 {
            patience = min(value, Self.fullPatience)
        } else if patience < Self.fullPatience {
            // From 0 this is lowered again at once, leaving two more tries.
            patience = contest.mode == .single ? 4 : patience == 0 ? 3 : min(patience + 2, 4)
        }
    }

    private func setState(_ new: OperatorState) {
        if state != new {
            // Keep counting where they are still being called wrongly.
            if !([.needCallNr, .needEnd].contains(state) && new == .needCall) { incompleteCalls = 0 }
            state = new
            silences = 0
            if ![.needCall, .needCallNr, .needEnd].contains(new) { onSlowDown?(nil) }
        }
        patience = new == .needQso ? 3 + pascalRound(random.rayleigh(mean: 3)) : Self.fullPatience
        repeats = new == .needQso && contest.mode != .single && !isHST && random.chance(0.1) ? 2 : 1
        if new == .needQso { sentCorrectionAndExchange = false }
        if new == .needNr { requests = 0 }
    }

    // MARK: Is that me?

    /// Compares a call, perhaps partial or with "?", with theirs. With `lid`, they may get it wrong.
    func match(_ pattern: String, lid: Bool = false) -> CallMatch {
        if pattern != lastCheckedCall {
            lastCheckedCall = pattern
            (lastMatch, confidence) = Self.compare(pattern, with: call)
        }
        if lid, contest.settings.lids, pattern.count > 3, !pattern.contains("?") {
            if lastMatch == .yes && random.chance(0.01) { return .almost }
            if lastMatch == .almost && random.chance(0.04) { return .yes }
        }
        return lastMatch
    }

    static func compare(_ pattern: String, with call: String) -> (CallMatch, Int) {
        let pattern = Array(pattern), call = Array(call)
        guard !call.isEmpty else { return (.no, 0) }
        func almost(wrong: Int) -> (CallMatch, Int) {
            let confidence = 100 * (call.count - wrong) / call.count
            return (.almost, confidence == 0 ? lowConfidence : confidence)
        }

        if pattern.contains("?") {
            // Each ? is one character, anywhere in the call; one at the end is any number, or none.
            let wanted = pattern.last == "?" ? pattern.dropLast() : pattern[...]
            guard wanted.count <= call.count else { return (.no, 0) }
            let found = (0...(call.count - wanted.count)).contains { start in
                zip(wanted, call[start...]).allSatisfy { $0 == "?" || $0 == $1 }
            }
            return found ? almost(wrong: call.count - pattern.filter { $0 != "?" }.count) : (.no, 0)
        }

        // Edit distance: the number of characters wrong, missing or extra.
        var row = Array(0...call.count)
        for (x, character) in pattern.enumerated() {
            var diagonal = row[0]
            row[0] = x + 1
            for y in 1...call.count {
                let above = row[y]
                row[y] = character == call[y - 1] ? diagonal : 1 + min(above, row[y - 1], diagonal)
                diagonal = above
            }
        }
        let distance = row[call.count]
        if distance == 0 { return (.yes, 100) }
        if 2 * distance <= call.count - 1 { return almost(wrong: distance) }
        if !pattern.isEmpty, String(call).contains(String(pattern)) { return almost(wrong: call.count - pattern.count) }
        return (.no, 0)
    }

    /// As `match`, but a partial match gives way to a caller who matches better.
    func confidentMatch(_ call: String, lid: Bool = false) -> CallMatch {
        let result = match(call, lid: lid)
        return result == .almost && confidence < contest.bestConfidence ? .no : result
    }

    private var isInQso: Bool { confidence >= contest.bestConfidence || contest.bestCall == call }

    // MARK: Conversation

    func receive(_ messages: Set<Message>) {
        // After a CQ they can call, whatever else was sent.
        if messages.contains(.cq) || messages.contains(.nilMessage) {
            switch state {
            case .needPreviousEnd: setState(.needQso)
            case .needQso: losePatience()
            case .needNr, .needCall, .needCallNr: state = .failed
            case .needEnd: state = messages.contains(.cq) ? .done : .failed
            case .done, .failed: break
            }
            return
        }

        if messages.contains(.hisCall) {
            switch confidentMatch(contest.me.hisCall, lid: true) {
            case .yes:
                switch state {
                case .needPreviousEnd, .needQso, .needCallNr: setState(.needNr)
                case .needNr, .needEnd: gainPatience()
                case .needCall: setState(.needEnd)
                case .done, .failed: break
                }
            case .almost:
                switch state {
                case .needPreviousEnd, .needQso, .needNr: setState(.needCallNr)
                case .needEnd: setState(.needCall)
                default: break
                }
                incompleteCalls += 1
            case .no:
                switch state {
                case .needQso, .needNr, .needCall, .needCallNr: state = .needPreviousEnd
                case .needEnd: state = .done
                default: break
                }
            }
        }

        if messages.contains(.b4) {
            switch state {
            case .needPreviousEnd, .needQso: setState(.needQso)
            case .needNr, .needEnd: state = .failed
            default: break
            }
        }

        if messages.contains(.nr) {
            let copied = { self.random.chance(0.9) || self.contest.mode == .single || self.isHST }
            switch state {
            case .needQso: state = .needPreviousEnd
            case .needNr: if copied() { setState(.needEnd) } else { gainPatience() }
            case .needCallNr: if copied() { setState(.needCall) } else { gainPatience() }
            case .needCall, .needEnd: gainPatience()
            default: break
            }
        }

        if messages.contains(.tu) {
            switch state {
            case .needPreviousEnd, .needQso: setState(.needQso)
            case .needNr, .needCall: if isInQso { state = .done } else { setState(.needQso) }
            case .needCallNr:
                if isInQso && sentCorrectionAndExchange { state = .done } else { setState(.needQso) }
            case .needEnd: state = .done
            default: break
            }
        }

        if messages.contains(.questionMark) {
            switch state {
            case .needPreviousEnd: if contest.host?.enteredCall.isEmpty ?? true { setState(.needQso) }
            case .needCall, .needCallNr, .needEnd: if !messages.contains(.hisCall) { incompleteCalls += 1 }
            default: break
            }
        }

        // They were sending, and missed some of it.
        if !contest.settings.lids && messages == [.garbage] {
            switch state {
            case .needQso, .needNr, .needCall, .needCallNr: gainPatience()
            default: break
            }
        }

        silences = messages == [.none] ? silences + 1 : 0
        if state != .needPreviousEnd { losePatience() }
    }

    func reply() -> Message {
        guard !isGhosting else { return .none }
        switch state {
        case .needPreviousEnd, .done, .failed: return .none
        case .needQso: return .myCall
        case .needNr:
            if patience == Self.fullPatience - 1 { return .nrQuestion }
            requests += 1
            return (requests - 1) % 3 == 0 || random.chance(0.2) ? .nrQuestion : .again
        case .needCall:
            if isHST { return .deMyCallNr1 }
            if contest.kind == .sweepstakes { return habit < 1 / 3 ? .deMyCallNr1 : .myCallNr1 }
            return [.deMyCallNr1, .deMyCallNr2, .myCallNr1, .myCallNr1, .myCallNr2, .myCall][Int(habit * 6)]
        case .needCallNr:
            if isHST { return .deMyCall1 }
            switch Int(habit * 6) {
            case 0: return .deMyCall1
            case 1: return .deMyCall2
            case 2, 3: return .myCall
            case 4: return .myCall2
            default:
                if contest.settings.lids && habit < 0.88 {
                    // A LID gives their exchange before they have copied the operator's.
                    sentCorrectionAndExchange = true
                    return .myCallNr1
                }
                return habit < 0.95 ? .myCall : .myCall2
            }
        case .needEnd:
            if patience < Self.fullPatience - 1 { return .nr }
            return isHST || contest.kind == .sweepstakes || random.chance(0.9) ? .rNr : .rNr2
        }
    }
}
