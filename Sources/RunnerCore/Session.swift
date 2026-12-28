// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Main.pas.
import Foundation

public enum EntryField: Hashable, Sendable { case call, exchange1, exchange2 }

public struct Entry: Equatable, Sendable {
    public var call = ""
    public var exchange1 = ""
    public var exchange2 = ""
    /// Where the cursor is; nil when it is somewhere else in the window.
    public var focus: EntryField? = .call

    public subscript(field: EntryField) -> String {
        get {
            switch field {
            case .call: call
            case .exchange1: exchange1
            case .exchange2: exchange2
            }
        }
        set {
            switch field {
            case .call: call = newValue
            case .exchange1: exchange1 = newValue
            case .exchange2: exchange2 = newValue
            }
        }
    }
}

/// F1 to F8, and F12.
public enum MessageKey: Int, CaseIterable, Sendable {
    case cq = 1, exchange, tu, myCall, hisCall, b4, questionMark, nilMessage, nrQuestion

    var message: Message {
        switch self {
        case .cq: .cq
        case .exchange: .nr
        case .tu: .tu
        case .myCall: .myCall
        case .hisCall: .hisCall
        case .b4: .b4
        case .questionMark: .questionMark
        case .nilMessage: .nilMessage
        case .nrQuestion: .nrQuestion
        }
    }

    public var title: String {
        switch self {
        case .cq: "CQ"
        case .exchange: "Exch"
        case .tu: "TU"
        case .myCall: "<my>"
        case .hisCall: "<his>"
        case .b4: "B4"
        case .questionMark: "?"
        case .nilMessage: "NIL"
        case .nrQuestion: "NR?"
        }
    }
}

/// The other things the keyboard does during a run.
public enum OperatorAction: Sendable {
    /// Sends whatever comes next in the contact.
    case enter
    /// Saves the contact without sending anything.
    case save
    /// To the next field.
    case space
    case abort
    case wipe
    /// Their call and my exchange.
    case callAndExchange
    /// TU, and save.
    case thanksAndSave
}

public struct RunnerError: LocalizedError, Equatable {
    public let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Everything the window shows about a run.
public struct Snapshot: Equatable, Sendable {
    public var isRunning = false
    public var contest = ContestKind.cqWpx
    public var mode = RunMode.pileUp
    /// Minutes.
    public var duration = 30
    public var seconds = 0.0
    public var callers = 0
    public var rate = 0
    public var rit = 0
    public var log = ContestLog()
    public var stationInfo = ""
    public var message = ""
    public var messageIsError = false
    /// Changes when the simulator, rather than the operator, has changed the entry fields or moved the cursor.
    public var entryRevision = 0
    /// Counts the runs that reached the end of their time.
    public var completedRuns = 0

    public init() {}
}

/// A run as the operator sees it: starting and stopping, the entry fields, and what each key sends.
///
/// The sound is made on one thread while keys are pressed on another, so everything here takes a lock.
public final class Session: ContestHost, @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private let data: ContestData
    private var contest: Contest?
    private var settings = RunnerSettings()
    private var state = Snapshot()
    private var fields = Entry()
    private var recorder: WavWriter?

    /// His call, and my exchange, have been sent in this contact.
    private var callSent = false
    private var exchangeSent = false
    /// The cursor moves on once the message has started.
    private var mustAdvance = false

    public init(data: ContestData) { self.data = data }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    public var snapshot: Snapshot {
        locked {
            var snapshot = state
            if let contest {
                snapshot.seconds = contest.seconds
                snapshot.callers = contest.callerCount
                snapshot.rate = contest.log.rate(at: contest.seconds)
                snapshot.rit = contest.rit
                snapshot.log = contest.log
                snapshot.duration = contest.settings.duration
            }
            return snapshot
        }
    }

    public var entry: Entry { locked { fields } }

    // MARK: Running

    /// Checks the operator's call and exchange, for the settings as well as before a run.
    public static func problem(with settings: RunnerSettings) -> String? {
        if !Callsign.isValid(settings.call) || !Keyer.canSend(settings.call) {
            return "Enter your callsign before you start."
        }
        if SentExchange(settings.exchange, contest: settings.contest) == nil {
            return "The exchange should be \(settings.contest.exchangeHelp)."
        }
        return nil
    }

    public func start(_ settings: RunnerSettings, recordingTo url: URL? = nil, seed: UInt64? = nil) throws {
        try locked {
            stop()
            if let problem = Self.problem(with: settings) { throw RunnerError(problem) }
            let exchange = SentExchange(settings.exchange, contest: settings.contest)!
            let random = seed.map(RandomSource.init(seed:)) ?? RandomSource()
            let contest = try Contest(settings: settings, exchange: exchange, data: data, random: random)
            contest.host = self
            if let url {
                do { recorder = try WavWriter(url: url) } catch {
                    throw RunnerError("The recording could not be started: \(error.localizedDescription)")
                }
            }
            self.settings = settings
            self.contest = contest
            let completed = state.completedRuns
            let revision = state.entryRevision
            state = Snapshot()
            state.completedRuns = completed
            state.entryRevision = revision
            state.isRunning = true
            state.contest = contest.kind
            state.mode = contest.mode
            wipe()
            show("\(contest.stationCount.formatted()) callsigns loaded")
        }
    }

    public func stop() {
        locked {
            guard state.isRunning else { return }
            // The log and the clock stay as they were, until the next run.
            state = snapshot
            state.isRunning = false
            state.callers = 0
            contest = nil
            show("")
            if let recorder {
                self.recorder = nil
                do {
                    try recorder.finish()
                    show("Saved \(recorder.url.lastPathComponent)")
                } catch { show("The recording could not be saved: \(error.localizedDescription)", isError: true) }
            }
        }
    }

    public func update(_ settings: RunnerSettings) {
        locked {
            self.settings = settings
            contest?.update(settings)
        }
    }

    /// The next block of sound, or nil when nothing is running.
    public func nextBlock() -> [Float]? {
        locked {
            guard let contest, state.isRunning else { return nil }
            let samples = contest.nextBlock()
            if let notice = contest.notice {
                contest.notice = nil
                show(notice)
            }
            do { try recorder?.write(samples) } catch {
                recorder = nil
                show("The recording stopped: \(error.localizedDescription)", isError: true)
            }
            if contest.isFinished {
                stop()
                state.completedRuns += 1
            }
            return samples
        }
    }

    private func show(_ message: String, isError: Bool = false) {
        state.message = message
        state.messageIsError = isError
    }

    /// Callers on the frequency, for the automatic operator and tests.
    func withContest<T>(_ body: (Contest) -> T) -> T? { locked { contest.map(body) } }

    // MARK: Entry fields

    /// Keeps only what belongs in a field: capitals, and cut numbers turned back into figures.
    public static func filtered(_ text: String, for field: EntryField, in contest: ContestKind) -> String {
        let upper = text.uppercased()
        func alphanumeric(_ c: Character) -> Bool { c.isASCIILetter || c.isASCIIDigit }
        func figures(_ cuts: [Character: Character]) -> String {
            String(upper.map { cuts[$0] ?? $0 }.filter(\.isASCIIDigit))
        }
        switch (field, contest.sendsSerial) {
        case (.call, _): return String(upper.filter { alphanumeric($0) || $0 == "/" || $0 == "?" }.prefix(12))
        case (.exchange1, true): return String(figures(["A": "1", "E": "5", "N": "9"]).prefix(3))
        case (.exchange2, true): return String(figures(["A": "1", "N": "9", "T": "0"]).prefix(4))
        case (.exchange1, false): return String(upper.filter(\.isASCIILetter).prefix(10))
        case (.exchange2, false): return String(upper.filter(alphanumeric).prefix(12))
        }
    }

    /// The operator typed something.
    public func edit(_ field: EntryField, _ text: String) {
        locked {
            guard fields[field] != text else { return }
            fields[field] = text
            guard field == .call else { return }
            if text.isEmpty { exchangeSent = false }
            // A call can be corrected while it is being sent.
            if !(contest?.me.updateCall(text) ?? false) { callSent = false }
        }
    }

    /// The operator moved the cursor.
    public func focus(_ field: EntryField?) { locked { fields.focus = field } }

    private func moveFocus(to field: EntryField) {
        fields.focus = field
        state.entryRevision += 1
    }

    private func wipe() {
        fields = Entry()
        callSent = false
        exchangeSent = false
        mustAdvance = false
        if state.messageIsError { show("") }
        state.entryRevision += 1
    }

    // MARK: Keys

    public func press(_ key: MessageKey) {
        locked { if state.isRunning { send(key.message) } }
    }

    public func press(_ action: OperatorAction) {
        locked {
            // Between runs, only the fields work.
            if action == .wipe { wipe(); return }
            if action == .space { advanceOnSpace(); return }
            guard state.isRunning, let contest else {
                if action != .abort { show("Press Run to start.") }
                return
            }
            switch action {
            case .enter: enter(contest)
            case .save: save()
            case .space, .wipe: break
            case .abort:
                if contest.me.messages.contains(.hisCall) { callSent = false }
                if contest.me.messages.contains(.nr) { exchangeSent = false }
                contest.me.abort()
            case .callAndExchange:
                send(.hisCall)
                send(.nr)
            case .thanksAndSave:
                guard callIsValid() else { return }
                updateCallSent()
                if !callSent { send(.hisCall) }
                send(.tu)
                save()
            }
        }
    }

    /// Up or down by the chosen step; 0 resets it.
    public func changeRIT(by direction: Int) {
        locked {
            guard let contest else { return }
            let limit = RunnerSettings.ritLimit
            contest.rit = direction == 0 ? 0 : max(-limit, min(limit, contest.rit + direction * settings.ritStep))
        }
    }

    private func send(_ message: Message) {
        guard let contest else { return }
        if message == .hisCall {
            if !fields.call.isEmpty { contest.me.hisCall = fields.call }
            callSent = !fields.call.isEmpty
        }
        if message == .nr { exchangeSent = true }
        contest.me.send(message)
    }

    private func updateCallSent() {
        callSent = !fields.call.isEmpty && fields.call == contest?.me.hisCall
    }

    private func callIsValid() -> Bool {
        let isValid = Callsign.isValid(fields.call.replacingOccurrences(of: "?", with: ""))
        if !isValid { show("Invalid callsign", isError: true) }
        return isValid
    }

    /// Enter sends messages: it works out what the contact needs next.
    private func enter(_ contest: Contest) {
        mustAdvance = false
        state.stationInfo = fields.call.isEmpty ? "" : contest.stationInfo(fields.call)
        guard !fields.call.isEmpty else {
            send(.cq)
            if fields.focus == nil { moveFocus(to: .call) }
            return
        }

        updateCallSent()
        let callIsComplete = !fields.call.contains("?") && Callsign.isValid(fields.call)
        show("")
        let callWasSent = callSent, exchangeWasSent = exchangeSent
        let has1 = !fields.exchange1.isEmpty, has2 = !fields.exchange2.isEmpty

        if !callWasSent || (!exchangeWasSent && !has2) { send(.hisCall) }
        if !exchangeWasSent && callIsComplete { send(.nr) }
        if exchangeWasSent && (!has1 || !has2) { send(.questionMark) }

        if has1 && has2 && (callWasSent || exchangeWasSent) {
            if let problem = entryProblem(contest.kind) { show(problem, isError: true); return }
            send(.tu)
            save()
        } else {
            mustAdvance = callIsComplete
        }
    }

    private func entryProblem(_ kind: ContestKind) -> String? {
        if !Callsign.isValid(fields.call) { return "Invalid callsign" }
        if fields.exchange1.count < (kind.sendsName ? 2 : 3) { return "Missing or invalid \(kind.exchange1Title)" }
        if fields.exchange2.isEmpty { return "Missing or invalid \(kind.exchange2Title)" }
        return nil
    }

    private func save() {
        guard let contest, callIsValid() else { return }
        contest.save(call: fields.call.replacingOccurrences(of: "?", with: ""),
                     exchange1: fields.exchange1, exchange2: fields.exchange2)
        wipe()
    }

    private func fillReport() {
        if settings.contest.sendsSerial && fields.exchange1.isEmpty { fields.exchange1 = "599" }
    }

    private func advanceOnSpace() {
        mustAdvance = false
        switch fields.focus {
        case .call where settings.contest.sendsName: moveFocus(to: .exchange1)
        case .call, .exchange1:
            // The report is nearly always 599, so it is skipped.
            fillReport()
            moveFocus(to: .exchange2)
        case .exchange2, nil: moveFocus(to: .call)
        }
    }

    // MARK: ContestHost

    var enteredCall: String { fields.call }

    /// Once the first piece has gone, the cursor moves to where the exchange will be typed.
    func pieceSent() {
        guard mustAdvance else { return }
        mustAdvance = false
        fillReport()
        if fields.call.isEmpty || fields.call.contains("?") {
            moveFocus(to: .call)
        } else {
            moveFocus(to: settings.contest.sendsName ? .exchange1 : .exchange2)
        }
    }
}
