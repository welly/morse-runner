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
    /// The Sweepstakes exchange, as it has been understood so far.
    public var exchangeSummary = ""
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
    public func problem(with settings: RunnerSettings) -> String? {
        if !Callsign.isValid(settings.call) || !Keyer.canSend(settings.call) {
            return "Enter your callsign before you start."
        }
        if sentExchange(settings) == nil { return "The exchange should be \(exchangeHelp(settings))." }
        return nil
    }

    /// What the operator sends. The usual one depends on where they are.
    public func exchange(_ settings: RunnerSettings) -> String {
        settings.exchange ?? defaultExchange(settings)
    }

    public func defaultExchange(_ settings: RunnerSettings) -> String {
        settings.contest.defaultExchange(for: settings.call, data.countries)
    }

    public func exchangeHelp(_ settings: RunnerSettings) -> String {
        settings.contest.exchangeHelp(settings.contest.sent(by: settings.call, data.countries))
    }

    private func sentExchange(_ settings: RunnerSettings) -> SentExchange? {
        SentExchange(exchange(settings), format: settings.contest.sent(by: settings.call, data.countries))
    }

    /// In the ARRL DX contest it depends on which side the operator is.
    public func exchange2Title(_ settings: RunnerSettings) -> String {
        let format = settings.contest.received(from: "", by: settings.call, data.countries)
        return settings.contest.exchange2Title(sendsPower: format.second == .power)
    }

    public func start(_ settings: RunnerSettings, recordingTo url: URL? = nil, seed: UInt64? = nil) throws {
        try locked {
            stop()
            let settings = settings.applied
            if let problem = problem(with: settings) { throw RunnerError(problem) }
            let exchange = sentExchange(settings)!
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
            self.settings = settings.applied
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

    /// What the station in the call field would send.
    private var format: ExchangeFormat {
        settings.contest.received(from: workedCall, by: settings.call, data.countries)
    }

    /// Keeps only what belongs in a field: capitals, and cut numbers turned back into figures.
    public func filtered(_ text: String, for field: EntryField) -> String {
        // In the HST what is typed is what counts.
        locked { Self.filtered(text, for: field, format: format, mapsLetters: !settings.isHST) }
    }

    static func filtered(_ text: String, for field: EntryField, format: ExchangeFormat, mapsLetters: Bool = true) -> String {
        let upper = text.uppercased()
        func keep(_ limit: Int, _ others: String = "", letters: Bool = false, figures: Bool = false) -> String {
            String(upper.filter { (letters && $0.isASCIILetter) || (figures && $0.isASCIIDigit) || others.contains($0) }.prefix(limit))
        }
        func figures(_ limit: Int, _ cuts: [Character: Character], and others: String = "") -> String {
            String(upper.map { mapsLetters ? cuts[$0] ?? $0 : $0 }.filter { $0.isASCIIDigit || others.contains($0) }.prefix(limit))
        }
        switch field {
        case .call: return keep(12, "/?", letters: true, figures: true)
        case .exchange1:
            switch format.first {
            case .report: return figures(3, ["A": "1", "E": "5", "N": "9"])
            case .name: return keep(10, letters: true)
            case .fieldDayClass: return keep(3, "ABCDEF", figures: true)
            case .numberAndPrecedence: return ""
            }
        case .exchange2:
            switch format.second {
            case .serial: return figures(4, ["A": "1", "N": "9", "T": "0"])
            case .cqZone: return figures(2, ["A": "1", "N": "9", "T": "0", "O": "0"])
            case .region: return figures(1, ["A": "1"])
            case .power: return keep(4, "KWANOT", figures: true)
            case .prefecture: return figures(4, ["N": "9", "T": "0", "O": "0"], and: "LMHP")
            case .city: return figures(7, ["N": "9", "T": "0", "O": "0"], and: "LMHP")
            case .section: return keep(3, letters: true)
            case .state: return keep(6, letters: true)
            case .place, .nothing: return keep(6, "/", letters: true, figures: true)
            case .stateOrMexico: return keep(4, letters: true, figures: true)
            case .member, .stateOrDX, .zoneOrSociety: return keep(12, letters: true, figures: true)
            case .checkAndSection: return keep(32, "/ ", letters: true, figures: true)
            }
        }
    }

    /// The whole exchange, where it is typed into one field.
    private var sweepstakes: SweepstakesExchange? {
        settings.contest.hasOneField ? SweepstakesExchange(fields.exchange2) : nil
    }

    /// Their call. In the Sweepstakes a call typed with the exchange corrects it.
    private var workedCall: String { sweepstakes?.call ?? fields.call }

    /// The operator typed something.
    public func edit(_ field: EntryField, _ text: String) {
        locked {
            guard fields[field] != text else { return }
            fields[field] = text
            state.exchangeSummary = sweepstakes?.summary(call: fields.call) ?? ""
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
        state.exchangeSummary = ""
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
            let call = workedCall
            if !call.isEmpty { contest.me.hisCall = call }
            callSent = !call.isEmpty
        }
        if message == .nr { exchangeSent = true }
        contest.me.send(message)
    }

    private func updateCallSent() {
        let call = workedCall
        callSent = !call.isEmpty && call == contest?.me.hisCall
    }

    private func callIsValid() -> Bool {
        let isValid = Callsign.isValid(workedCall.replacingOccurrences(of: "?", with: ""))
        if !isValid { show("Invalid callsign", isError: true) }
        return isValid
    }

    /// Enter sends messages: it works out what the contact needs next.
    private func enter(_ contest: Contest) {
        mustAdvance = false
        let call = workedCall
        state.stationInfo = call.isEmpty ? "" : contest.stationInfo(call)
        guard !call.isEmpty else {
            send(.cq)
            if fields.focus == nil { moveFocus(to: .call) }
            return
        }

        updateCallSent()
        let callIsComplete = !call.contains("?") && Callsign.isValid(call)
        show("")
        let callWasSent = callSent, exchangeWasSent = exchangeSent
        var has1 = !fields.exchange1.isEmpty
        // In the NAQP, the rest of the world sends only a name.
        var has2 = !fields.exchange2.isEmpty || format.second == .nothing
        if let sweepstakes {
            has1 = true
            has2 = sweepstakes.problem == nil
            if exchangeWasSent, !fields.exchange2.isEmpty, let problem = sweepstakes.problem { show(problem, isError: true) }
        }

        if !callWasSent || (!exchangeWasSent && fields.exchange2.isEmpty) { send(.hisCall) }
        if !exchangeWasSent && callIsComplete { send(.nr) }
        if exchangeWasSent && (!has1 || !has2) { send(.questionMark) }

        if has1 && has2 && (callWasSent || exchangeWasSent) {
            if let problem = entryProblem(contest) { show(problem, isError: true); return }
            send(.tu)
            save()
        } else {
            mustAdvance = callIsComplete
        }
    }

    private func entryProblem(_ contest: Contest) -> String? {
        guard Callsign.isValid(workedCall) else { return "Invalid callsign" }
        let format = format
        let least1 = switch format.first {
        case .report: 3
        case .name, .fieldDayClass: 2
        case .numberAndPrecedence: 0
        }
        let least2 = switch format.second {
        case .nothing: 0
        case .section, .state, .stateOrMexico: 2
        case .prefecture: 3
        case .city: 4
        default: 1
        }
        if fields.exchange1.count < least1 { return "Missing or invalid \(contest.kind.exchange1Title)" }
        if fields.exchange2.count < least2 { return "Missing or invalid \(exchange2Title(settings))" }
        return nil
    }

    private func save() {
        guard let contest, callIsValid() else { return }
        let call = workedCall.replacingOccurrences(of: "?", with: "")
        if let sweepstakes {
            contest.save(call: call, exchange1: "\(sweepstakes.number ?? 0) \(sweepstakes.precedence ?? "?")",
                         exchange2: "\(sweepstakes.check ?? "?") \(sweepstakes.section ?? "?")")
        } else {
            contest.save(call: call, exchange1: fields.exchange1, exchange2: fields.exchange2)
        }
        wipe()
    }

    private func fillReport() {
        if settings.contest.sendsReport && fields.exchange1.isEmpty { fields.exchange1 = "599" }
    }

    /// Whether there is something to copy in the first field.
    private var startsWithFirst: Bool { !settings.contest.sendsReport && !settings.contest.hasOneField }

    private func advanceOnSpace() {
        mustAdvance = false
        if fields.focus == .call, settings.contest == .fieldDay, let contest { state.stationInfo = contest.stationInfo(fields.call) }
        switch fields.focus {
        case .call where startsWithFirst: moveFocus(to: .exchange1)
        case .call, .exchange1:
            // The report is nearly always 599, so it is skipped.
            fillReport()
            moveFocus(to: .exchange2)
        case .exchange2, nil: moveFocus(to: .call)
        }
    }

    // MARK: ContestHost

    var enteredCall: String { workedCall }

    /// Once the first piece has gone, the cursor moves to where the exchange will be typed.
    func pieceSent() {
        guard mustAdvance else { return }
        mustAdvance = false
        fillReport()
        if fields.call.isEmpty || fields.call.contains("?") {
            moveFocus(to: .call)
        } else {
            if settings.fillsCheckAndSection, fields.exchange2.isEmpty, let contest, contest.kind.hasOneField,
               contest.random.chance(0.5), let known = contest.checkAndSection(for: fields.call) {
                fields.exchange2 = known + " "
                state.exchangeSummary = sweepstakes?.summary(call: fields.call) ?? ""
            }
            moveFocus(to: startsWithFirst ? .exchange1 : .exchange2)
        }
    }
}
