// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Station.pas, MyStn.pas, DxStn.pas, QrmStn.pas, QrnStn.pas.
import Foundation

enum Message: Hashable {
    case none, cq, nr, tu, myCall, hisCall, b4, questionMark, nilMessage, garbage
    case rNr, rNr2, deMyCall1, deMyCall2, deMyCallNr1, deMyCallNr2, myCallNr1, myCallNr2, myCall2
    case nrQuestion, longCQ, qrl, qrl2, qsy, again
}

enum StationState { case listening, copying, preparingToSend, sending }
enum StationEvent { case timeout, messageSent, meStarted, meFinished }

/// Anything heard on the frequency: the operator, a caller, or interference.
class Station {
    static let never = Int.max

    unowned let contest: Contest
    var random: RandomSource { contest.random }
    var myCall = ""
    var hisCall = ""
    var exchange1 = ""
    var exchange2 = ""
    /// What kind of exchange this station sends.
    var format = ExchangeFormat(first: .report, second: .serial)
    var nr = 1
    var rst = 599
    var amplitude = 0.0
    /// Overall and character speed; they differ only with Farnsworth timing.
    var wpm = 25
    var characterWPM = 25
    var isSlowed = false
    /// Set for a LID who will send a wrong number, then correct it.
    var sendsWrongNumber = false
    /// Fixed for the station's life, so that its habits are too.
    let habit: Double
    /// The SST greeting this station uses, once chosen.
    var greeting: String?

    var state = StationState.listening
    var messages: Set<Message> = []
    private(set) var text = ""
    var envelope: [Float] = []
    private(set) var sentSamples = 0
    /// Blocks until `.timeout`.
    var timeout = Station.never

    /// Offset from the operator's frequency, in Hz.
    var pitch = 0
    private var phase = 0.0

    init(contest: Contest) {
        self.contest = contest
        habit = contest.random.unit()
    }

    func process(_ event: StationEvent) {}

    // MARK: Sending

    func send(_ message: Message) {
        if envelope.isEmpty { messages = [] }
        guard message != .none else { state = .listening; return }
        messages.insert(message)
        contest.send(message, from: self)
    }

    /// Sends text, or adds it to what is being sent. `<my>` is this station's call and `<#>` its exchange.
    func send(text newText: String) {
        var message = newText.replacingOccurrences(of: "<my>", with: myCall)
        if message.contains("<#>") {
            // A number sent wrongly is corrected in the same breath, and right after that.
            let first = exchangeText()
            let rest = exchangeText()
            let steps = quickReportSteps(first) ?? quickReportSteps(rest) ?? 0
            if let range = message.range(of: "<#>") {
                message.replaceSubrange(range, with: Self.quicken(first, steps: steps))
            }
            message = message.replacingOccurrences(of: "<#>", with: Self.quicken(rest, steps: steps))
        }
        text = text.isEmpty ? message : text + " " + message
        startSending(text)
    }

    func startSending(_ text: String) {
        if envelope.isEmpty {
            sentSamples = 0
            phase = 0
        }
        envelope = keyed(text)
        state = .sending
        timeout = Self.never
    }

    func keyed(_ text: String) -> [Float] {
        let level = Float(amplitude)
        return contest.keyer.envelope(text, speed: wpm, characterSpeed: characterWPM).map { $0 * level }
    }

    func clearText() { text = "" }

    func nextBlock() -> [Float] {
        let start = min(sentSamples, envelope.count)
        let block = Array(envelope[start..<min(start + Audio.blockSize, envelope.count)])
        sentSamples += Audio.blockSize
        if sentSamples >= envelope.count { envelope = [] }
        return block
    }

    /// The phase for this station's next sample.
    func nextPhase() -> Double {
        let current = phase
        phase += 2 * .pi * Double(pitch) / Double(Audio.sampleRate)
        if phase > 2 * .pi { phase -= 2 * .pi }
        return current
    }

    func tick() {
        if state == .sending {
            guard envelope.isEmpty else { return }
            text = ""
            state = .listening
            process(.messageSent)
        } else {
            if timeout > -1 && timeout != Self.never { timeout -= 1 }
            if timeout == 0 { process(.timeout) }
        }
    }

    // MARK: Exchange

    /// How many WPM faster this station sends 5NN, or nil when it doesn't.
    private func quickReportSteps(_ exchange: String) -> Int? {
        let settings = contest.settings
        guard Self.startsWithReport(exchange), format.first == .report, settings.faster5NN, !isSlowed,
              contest.mode != .competition else { return nil }
        guard self === contest.me || (100 * habit).truncatingRemainder(dividingBy: 1) < 0.8 else { return nil }
        let rate = 1.2 + 0.1 * floor(4 * (10000 * habit).truncatingRemainder(dividingBy: 1))
        return pascalRound(Double(wpm) * rate - Double(wpm))
    }

    private static func startsWithReport(_ exchange: String) -> Bool {
        exchange.hasPrefix("5NN") || exchange.hasPrefix("599")
    }

    private static func quicken(_ exchange: String, steps: Int) -> String {
        guard steps > 0, startsWithReport(exchange) else { return exchange }
        return String(repeating: Keyer.speedUp, count: steps) + exchange.prefix(3)
            + String(repeating: Keyer.speedDown, count: steps) + exchange.dropFirst(3)
    }

    /// The exchange as sent: cut numbers, and a LID's mistakes.
    func exchangeText() -> String {
        let isMe = self === contest.me
        let isHST = contest.settings.isHST
        func padded(_ number: Int, _ digits: Int) -> String {
            let text = String(number)
            return String(repeating: "0", count: max(0, digits - text.count)) + text
        }
        let first = format.first == .report ? String(rst) : exchange1
        var text: String
        switch (contest.kind, format.second) {
        case (.cwt, _): text = "\(first)  \(exchange2)"
        case (.arrl10, .serial): text = "\(first) \(nr)"
        case (_, .serial):
            var digits = 3
            if !isMe, contest.settings.serialNumbers != .start {
                let range = contest.serialRange
                digits = habit < 0.5 ? range.digits : String(range.low).count
            }
            text = first + padded(nr, digits)
        case (_, .checkAndSection): text = "\(nr)\(exchange1) \(myCall) \(exchange2)"
        default: text = exchange2.isEmpty ? first : "\(first) \(exchange2)"
        }

        if sendsWrongNumber && format.second == .serial {
            var result = Array(text)
            let wrong: ClosedRange<Character> = "2"..."7"
            if let i = result.indices.suffix(2).last(where: { wrong.contains(result[$0]) }) {
                let digit = result[i].wholeNumberValue! + (random.chance(0.5) ? -1 : 1)
                result[i] = Character(String(digit))
                text = String(result) + "EEEEE " + padded(nr, 3)
            }
        }
        sendsWrongNumber = false

        func replace(_ old: String, _ new: String) { text = text.replacingOccurrences(of: old, with: new) }
        if format.first == .report {
            if !isMe && !isHST && random.chance(0.05) { replace("599", "ENN") }
            replace("599", "5NN")
        }
        // Everything is sent in full in the HST.
        guard !isHST else { return text }

        switch format.second {
        case .serial, .cqZone, .power:
            replace("000", "TTT")
            replace("00", "TT")
            if format.second == .serial && random.chance(0.98) { replace("0", "T") }
            if isMe {
                replace("0", "T")
                replace("9", "N")
                if format.second == .cqZone { replace("1", "A") }
            } else if format.second != .cqZone {
                if random.chance(0.4) { replace("0", "O") } else if random.chance(0.97) { replace("0", "T") }
            }
            if format.second == .serial {
                if random.chance(0.97) { replace("9", "N") }
            } else if habit < 0.7 {
                replace("0", "T")
                replace("1", "A")
                replace("9", "N")
            }
        case .prefecture, .city:
            // As they do in Japan.
            guard !isMe else { break }
            if random.chance(0.4) {
                replace("00", "TT")
                replace("0", "O")
            } else if random.chance(0.8) {
                replace("0", "T")
            }
            if random.chance(0.1) { replace("9", "N") }
        default: break
        }
        return text
    }

    /// What should be in the log.
    var sentTruth: Contact.Truth {
        let first = switch format.first {
        case .report: String(rst)
        case .numberAndPrecedence: "\(nr)\(exchange1)"
        case .name, .fieldDayClass: exchange1
        }
        let second = switch format.second {
        case .serial: String(nr)
        case .nothing: exchange2.isEmpty ? "DX" : exchange2
        default: exchange2
        }
        return Contact.Truth(call: myCall, exchange1: first, exchange2: second, format: format)
    }

    var speedText: String { wpm < characterWPM ? "\(wpm)/\(characterWPM)" : "\(wpm)" }
}

/// The operator.
final class MyStation: Station {
    /// What is still to be sent, the current piece first. The other station's call is a piece of its
    /// own, because it can still be corrected while it is being sent.
    private enum Piece: Equatable { case text(String), hisCall }
    private var pieces: [Piece] = []

    override init(contest: Contest) {
        super.init(contest: contest)
        amplitude = 300_000
    }

    func setSpeed(_ speed: Int) {
        wpm = speed
        characterWPM = contest.keyer.farnsworth ? max(speed, contest.settings.farnsworthCharacterSpeed) : speed
    }

    override func process(_ event: StationEvent) {
        if event == .messageSent { contest.meFinishedSending() }
    }

    func abort() {
        envelope = []
        messages = [.garbage]
        clearText()
        pieces = []
        state = .listening
        process(.messageSent)
    }

    override func send(text: String) {
        let parts = text.components(separatedBy: "<his>")
        for (i, part) in parts.enumerated() {
            if i > 0 { pieces.append(.hisCall) }
            if !part.isEmpty { pieces.append(.text(part)) }
        }
        if state != .sending {
            sendNextPiece()
            contest.meStartedSending()
        }
    }

    private func sendNextPiece() {
        clearText()
        switch pieces.first {
        case .text(let text): super.send(text: text)
        case .hisCall: super.send(text: hisCall)
        case nil: break
        }
    }

    override func nextBlock() -> [Float] {
        let block = super.nextBlock()
        if envelope.isEmpty {
            if !pieces.isEmpty { pieces.removeFirst() }
            if !pieces.isEmpty { sendNextPiece() }
            contest.host?.pieceSent()
        }
        return block
    }

    /// Takes a corrected call into what is being sent, if it isn't too late. False if the call must be sent again.
    func updateCall(_ call: String) -> Bool {
        guard !call.isEmpty else { return false }
        if pieces.first == .hisCall {
            let new = keyed(call)
            if new.count >= sentSamples, envelope.count >= sentSamples,
               new[..<sentSamples] == envelope[..<sentSamples] {
                envelope = new
                hisCall = call
                return true
            }
        }
        if pieces.dropFirst().contains(.hisCall) {
            hisCall = call
            return true
        }
        return false
    }
}

/// A station calling the operator.
final class DxStation: Station {
    private(set) var op: DxOperator!
    private var fading: Fading
    private var normalWPM = 0
    private var normalCharacterWPM = 0
    private var slowedBy = 0.0

    override init(contest: Contest) {
        let random = contest.random
        var bandwidth = 0.1 + random.unit() / 2
        if contest.settings.flutter && random.chance(0.3) { bandwidth = 3 + random.unit() * 30 }
        fading = Fading(bandwidth: bandwidth, random: random)
        super.init(contest: contest)

        let entry = contest.pickStation()
        hisCall = contest.settings.call
        myCall = entry.call
        op = DxOperator(call: myCall, contest: contest)
        op.onSlowDown = { [unowned self] in self.slowDown(by: $0) }
        sendsWrongNumber = contest.settings.lids && random.chance(0.1)
        (wpm, characterWPM) = op.pickSpeed()
        normalWPM = wpm
        normalCharacterWPM = characterWPM
        contest.setExchange(of: self, from: entry)
        rst = contest.settings.lids && contest.kind.sendsReport && random.chance(0.03) ? 559 + 10 * random.below(4) : 599
        amplitude = 9000 + 18000 * (1 + random.uShaped())
        pitch = pascalRound(random.gaussian(mean: 0, limit: contest.mode == .single ? 50 : 300))
        // The end of the operator's message follows at once.
        state = .copying
    }

    /// QRS for an operator who is having trouble; nil is back to normal.
    private func slowDown(by factor: Double?) {
        guard let factor else {
            isSlowed = false
            slowedBy = 0
            wpm = normalWPM
            characterWPM = normalCharacterWPM
            return
        }
        guard !isSlowed || slowedBy != factor else { return }
        isSlowed = true
        slowedBy = factor
        wpm = max(5, pascalRound(Double(normalWPM) * (1 - factor)))
        if wpm >= normalWPM && normalWPM > 5 { wpm = max(5, normalWPM - 4) }
        if contest.keyer.farnsworth {
            // Mostly wider gaps; the characters slow by half as much, or not at all.
            let characters = op.skill == 3 ? normalCharacterWPM
                : pascalRound(Double(normalCharacterWPM) * (1 - factor / 2))
            characterWPM = max(wpm, characters)
        } else {
            characterWPM = wpm
        }
    }

    override func process(_ event: StationEvent) {
        guard op.state != .done else { return }
        let me = contest.me!
        switch event {
        case .messageSent:
            timeout = me.state == .sending ? Self.never : op.replyTimeout()

        case .timeout:
            if state == .listening {
                // No reply: give up, or try again.
                op.receive([.none])
                if op.state == .failed { contest.remove(self); return }
                state = op.isGhosting ? .listening : .preparingToSend
            }
            if state == .preparingToSend {
                for _ in 0..<op.repeats { send(op.reply()) }
            }

        case .meFinished:
            if state == .sending {
                // The operator sent TU over a correction to their call: they have moved on.
                if op.state == .needCall && me.messages.contains(.tu) { op.receive(me.messages) }
                return
            }
            // CQ, TU and NIL are understood even when only partly heard.
            if state == .copying || !me.messages.isDisjoint(with: [.cq, .tu, .nilMessage]) {
                op.receive(me.messages)
            } else {
                op.receive([.garbage])
            }
            if op.state == .failed { contest.remove(self); return }
            if op.isGhosting {
                state = .listening
            } else {
                timeout = op.sendDelay()
                state = .preparingToSend
            }

        case .meStarted:
            if state != .sending { state = .copying }
            timeout = Self.never
        }
    }

    override func nextBlock() -> [Float] {
        var block = super.nextBlock()
        if contest.settings.qsb { fading.apply(to: &block, random: random) }
        return block
    }
}

/// QRM: someone who opens up on the frequency.
final class QrmStation: Station {
    private var patience: Int

    override init(contest: Contest) {
        let random = contest.random
        patience = 1 + random.below(5)
        super.init(contest: contest)
        myCall = contest.pickStation().call
        hisCall = contest.settings.call
        amplitude = 5000 + 25000 * random.unit()
        pitch = pascalRound(random.gaussian(mean: 0, limit: 300))
        wpm = 30 + random.below(20)
        characterWPM = wpm
        switch random.below(7) {
        case 0: send(.qrl)
        case 1, 2: send(.qrl2)
        case 3, 4, 5: send(.longCQ)
        default: send(.qsy)
        }
    }

    override func process(_ event: StationEvent) {
        switch event {
        case .messageSent:
            patience -= 1
            if patience == 0 {
                contest.remove(self)
            } else {
                timeout = pascalRound(random.gaussian(mean: Double(Audio.blocks(seconds: 4)), limit: Double(Audio.blocks(seconds: 2))))
            }
        case .timeout: send(.longCQ)
        case .meStarted, .meFinished: break
        }
    }

    override func send(text: String) {
        super.send(text: text.replacingOccurrences(of: "<his>", with: hisCall))
    }
}

/// QRN: a burst of static crashes.
final class QrnStation: Station {
    override init(contest: Contest) {
        super.init(contest: contest)
        let random = contest.random
        amplitude = 1e5 * pow(10, 2 * random.unit())
        envelope = (0..<Audio.blocks(seconds: random.unit()) * Audio.blockSize).map { _ in
            random.chance(0.01) ? Float((random.unit() - 0.5) * amplitude) : 0
        }
        state = .sending
    }

    override func process(_ event: StationEvent) {
        if event == .messageSent { contest.remove(self) }
    }
}
