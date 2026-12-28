// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Contest.pas, StnColl.pas, CqWpx.pas, CWOPS.pas, CWSST.pas, ArrlFd.pas, ArrlSS.pas.
import Foundation

/// What the contest needs to know from the operator's side.
protocol ContestHost: AnyObject {
    /// What is in the call field now.
    var enteredCall: String { get }
    /// A piece of the operator's message has been sent.
    func pieceSent()
}

/// One run of the simulator: the operator, the callers and the sound of the band.
final class Contest {
    let kind: ContestKind
    let mode: RunMode
    let random: RandomSource
    let keyer: Keyer
    let data: ContestData
    private(set) var settings: RunnerSettings
    private(set) var me: MyStation!
    private(set) var stations: [Station] = []
    weak var host: ContestHost?

    var log: ContestLog
    /// Something to tell the operator.
    var notice: String?
    private(set) var isFinished = false

    private(set) var block = 0
    private let book: [StationEntry]
    /// In the HST nobody calls twice.
    private var used = Set<Int>()
    private let serials: SerialNumberGenerator
    let serialRange: SerialRange

    /// How well the best caller matched the call last sent.
    private(set) var bestConfidence = 1
    private(set) var bestCall = ""

    /// In Hz.
    var rit = 0
    private var ritPhase = 0.0
    private var filter: BoxcarFilter
    private var modulator: Modulator
    private var agc = AGC()

    private var contactsSinceID = 0
    private var quietCQs = 0
    private var drainUntil: Int?

    private static let noise = 6000.0

    init(settings: RunnerSettings, exchange: SentExchange, data: ContestData, random: RandomSource) throws {
        kind = settings.contest
        let settings = settings.applied
        self.settings = settings
        mode = settings.runMode
        log = ContestLog(hasMultipliers: kind.hasMultipliers)
        self.random = random
        self.data = data
        book = try data.callers(for: kind, me: settings.call, random: random)
        keyer = Keyer(farnsworth: kind == .sst)
        switch settings.serialNumbers {
        case .start: serialRange = SerialRange(text: "1-176")!
        case .middle: serialRange = SerialRange(text: "50-500")!
        case .end: serialRange = SerialRange(text: "500-5000")!
        case .custom: serialRange = settings.customSerials
        }
        serials = SerialNumberGenerator(range: serialRange, usesLogs: (kind == .cqWpx || kind == .hst) && [.middle, .end].contains(settings.serialNumbers))
        filter = Self.filter(bandwidth: settings.bandwidth)
        modulator = Modulator(pitch: settings.pitch)

        me = MyStation(contest: self)
        me.myCall = settings.call
        me.setSpeed(settings.wpm)
        me.exchange1 = exchange.first
        me.exchange2 = exchange.second
        me.format = kind.sent(by: settings.call, data.countries)
        me.rst = exchange.rst
        me.nr = exchange.serial ?? ([.middle, .end].contains(settings.serialNumbers) ? 1 + serials.next(random) / 10 * 10 : 1)
    }

    private static func filter(bandwidth: Int) -> BoxcarFilter {
        BoxcarFilter(points: pascalRound(0.7 * Double(Audio.sampleRate) / Double(bandwidth)),
                     gainDB: 10 * log10(500 / Double(bandwidth)))
    }

    /// Takes the settings that can change during a run.
    func update(_ new: RunnerSettings) {
        var new = new
        new.contest = settings.contest
        new.runMode = mode
        new.call = settings.call
        new.duration = settings.duration
        new.competitionDuration = settings.competitionDuration
        new.serialNumbers = settings.serialNumbers
        new.customSerials = settings.customSerials
        new = new.applied
        if new.bandwidth != settings.bandwidth { filter = Self.filter(bandwidth: new.bandwidth) }
        if new.pitch != settings.pitch { modulator = Modulator(pitch: new.pitch) }
        settings = new
        me.setSpeed(settings.wpm)
    }

    var seconds: Double { Audio.seconds(blocks: block) }
    var minutes: Double { seconds / 60 }
    private var timeIsUp: Bool { seconds >= Double(settings.duration * 60) }

    // MARK: Callers

    private var callers: [DxStation] { stations.compactMap { $0 as? DxStation } }
    var callerCount: Int { callers.lazy.filter { $0.op.state != .done }.count }

    func pickStation() -> StationEntry {
        for _ in 0..<1000 {
            let index = random.below(book.count)
            if used.contains(index) { continue }
            guard let entry = data.prepare(book[index], for: kind, me: settings.call, random: random) else { continue }
            if settings.isHST { used.insert(index) }
            return entry
        }
        return StationEntry(call: "P29SX", exchange1: "ALEX", exchange2: "1")
    }
    var stationCount: Int { book.count }

    func setExchange(of station: DxStation, from entry: StationEntry) {
        station.format = kind.received(from: station.myCall, by: settings.call, data.countries)
        station.exchange1 = entry.exchange1
        station.exchange2 = entry.exchange2
        switch kind {
        case .cqWpx, .hst: station.nr = settings.serialNumbers == .start ? station.op.serialNumber() : serials.next(random)
        case .arrl10: station.nr = serials.next(random)
        case .cqWw:
            // Somebody always sends zone 5 as T5.
            if entry.exchange2.count == 1, random.chance(0.05) { station.exchange2 = "0" + entry.exchange2 }
        case .sweepstakes:
            station.nr = serials.next(random)
            let pick = random.unit()
            let precedence = pick < 0.43 ? "A" : pick < 0.62 ? "B" : pick < 0.90 ? "U" : ["Q", "M", "S"][random.below(3)]
            station.exchange1 = " " + precedence
            station.exchange2 = "\(entry.exchange1) \(entry.exchange2)"
        default: break
        }
    }

    @discardableResult
    private func addCaller() -> DxStation {
        var station = DxStation(contest: self)
        // Never two with the same call.
        for _ in 0..<9 where stations.contains(where: { $0.myCall == station.myCall }) {
            station = DxStation(contest: self)
        }
        stations.append(station)
        return station
    }

    func remove(_ station: Station) { stations.removeAll { $0 === station } }

    private func findBestMatch(_ call: String) {
        bestConfidence = 1
        bestCall = ""
        for caller in callers.reversed() {
            _ = caller.op.match(call)
            if caller.op.confidence > bestConfidence {
                bestConfidence = caller.op.confidence
                bestCall = caller.myCall
            }
        }
    }

    /// NIL sends a caller away: the one being worked, or else the loudest.
    private func dropCaller() -> (call: String, wasInQso: Bool)? {
        func loudest(_ test: (DxStation) -> Bool) -> DxStation? {
            callers.filter(test).max { $0.amplitude < $1.amplitude }
        }
        let working = loudest { [.needNr, .needCall, .needCallNr, .needEnd].contains($0.op.state) }
        guard let caller = working ?? loudest({ $0.state == .sending })
            ?? loudest({ [.needQso, .needPreviousEnd].contains($0.op.state) }) else { return nil }
        remove(caller)
        return (caller.myCall, working != nil)
    }

    // MARK: The operator

    func meStartedSending() {
        for station in stations.reversed() { station.process(.meStarted) }
    }

    func meFinishedSending() {
        let sent = me.messages
        if sent.contains(.cq) || (sent.contains(.tu) && contactsSinceID >= settings.stationIDRate) {
            contactsSinceID = 0
        }

        // Stations that heard me may call.
        if mode != .single, !settings.isHST, !timeIsUp,
           sent.contains(.cq) || (!log.contacts.isEmpty && (sent.contains(.tu) || sent.contains(.myCall))) {
            var waiting = callerCount
            // The one just worked is about to go.
            if !sent.contains(.cq), waiting > 0 { waiting -= 1 }
            let new = random.poisson(mean: Double(settings.activity) / 2) - waiting
            if new > 0 {
                for _ in 0..<new { addCaller() }
            } else {
                // Never more than two calls in a row without anybody.
                quietCQs += 1
                if quietCQs > 2 {
                    addCaller()
                    quietCQs = 0
                }
            }
        }

        if sent.contains(.hisCall) { findBestMatch(me.hisCall) }

        let dropsCaller = settings.nilRemovesCaller && sent.contains(.nilMessage)
        if dropsCaller {
            if let (call, wasInQso) = dropCaller(), wasInQso || mode == .single { notice = "Skipped \(call)" }
            me.messages = [.garbage]
        }
        for station in stations.reversed() { station.process(.meFinished) }
        if dropsCaller { me.messages = sent }
    }

    // MARK: Messages

    func send(_ message: Message, from station: Station) {
        station.send(text: text(for: message, from: station))
    }

    private func text(for message: Message, from station: Station) -> String {
        switch kind {
        case .fieldDay:
            switch message {
            case .cq: return "CQ FD <my>"
            case .longCQ: return "CQ CQ FD <my> <my> FD"
            case .nrQuestion where station !== me: return ["NR?", "NR?", "SECT?", "CLASS?", "CL?"][Int(station.habit * 5)]
            default: break
            }
        case .sweepstakes:
            switch message {
            case .cq: return "CQ SS <my>"
            case .longCQ: return "CQ CQ SS <my> <my> SS"
            default: break
            }
        case .cwt:
            switch message {
            case .cq: return "CQ CWT <my>"
            case .longCQ: return "CQ CQ CWT <my> <my>"
            case .rNr: return random.chance(0.9) ? "<#>" : "R <#>"
            case .rNr2: return random.chance(0.9) ? "<#> <#>" : "R <#> <#>"
            default: break
            }
        case .sst:
            switch message {
            case .cq: return "CQ SST <my>"
            case .longCQ: return "CQ CQ SST <my> <my>"
            case .tu: return "TU <my>"
            case .nrQuestion where station !== me: return ["NR?", "NR?", "NAME?", "ST?"][Int(station.habit * 4)]
            case .rNr: return sstPreamble(for: station) + "<#>"
            case .rNr2: return sstPreamble(for: station) + "<#> <#>"
            default: break
            }
        default: break
        }

        switch message {
        case .none, .garbage: return ""
        case .cq: return "CQ <my> TEST"
        case .nr: return "<#>"
        case .tu:
            let identifies = mode != .single && !settings.isHST && settings.stationIDRate > 0 && contactsSinceID >= settings.stationIDRate - 1
            return identifies ? "TU <my>" : "TU"
        case .myCall: return "<my>"
        case .hisCall: return "<his>"
        case .b4: return "QSO B4"
        case .questionMark: return "?"
        case .nilMessage: return "NIL"
        case .rNr: return "R <#>"
        case .rNr2: return "R <#> <#>"
        case .deMyCall1: return "DE <my>"
        case .deMyCall2: return "DE <my> <my>"
        case .deMyCallNr1: return "DE <my> <#>"
        case .deMyCallNr2: return "DE <my> <my> <#>"
        case .myCall2: return "<my> <my>"
        case .myCallNr1: return "<my> <#>"
        case .myCallNr2: return "<my> <my> <#>"
        case .nrQuestion: return "NR?"
        case .longCQ: return "CQ CQ TEST <my> <my> TEST"
        case .qrl: return "QRL?"
        case .qrl2: return "QRL?   QRL?"
        case .qsy: return "<his>  QSY QSY"
        case .again: return "AGN"
        }
    }

    /// In the SST people sometimes say hello.
    private func sstPreamble(for station: Station) -> String {
        var text = random.chance(0.1) ? "R " : ""
        if random.chance(0.2) {
            if station.greeting == nil {
                let word = ["GM", "GM", "GM", "GA", "GA", "GA", "GE", "GE", "GE", ""][random.below(10)]
                station.greeting = word.isEmpty ? "" : "\(word) \(me.exchange1) "
            }
            text += station.greeting!
        }
        return text
    }

    // MARK: Log

    func save(call: String, exchange1: String, exchange2: String) {
        settlePending()
        var first = exchange1, second = exchange2
        let format = kind.received(from: call, by: settings.call, data.countries)
        if format.first == .report { first = String(Int(first) ?? 0) }
        switch format.second {
        case .serial: second = String(ExchangeFormat.figures(second))
        case .nothing where second.isEmpty: second = "DX"
        default: break
        }
        let value = kind.value(call: call, exchange2: second, me: settings.call, mySecond: me.exchange2, data.countries)
        var contact = Contact(id: log.contacts.count + 1, time: seconds, call: call,
                              exchange1: first.isEmpty ? "?" : first, exchange2: second.isEmpty ? "?" : second,
                              points: value.points, multipliers: value.multipliers, isDupe: log.contains(call))
        contact.speed = callers.last { $0.op.match(call) != .no }?.speedText ?? ""
        log.contacts.append(contact)
        checkLastContact()
        if [.serial, .checkAndSection].contains(me.format.second) { me.nr += 1 }
        contactsSinceID += 1
    }

    /// What the call history has for a Sweepstakes station. One time in ten, each half is wrong.
    func checkAndSection(for call: String) -> String? {
        guard kind == .sweepstakes, let entry = data.entry(for: call, in: kind), var check = Int(entry.exchange1) else { return nil }
        var section = entry.exchange2
        if random.chance(0.1) { check = (check + (random.chance(0.5) ? 1 : 99)) % 100 }
        if random.chance(0.1) { section = Section.neighbour(of: section, random) }
        return String(format: "%02d ", check) + section
    }

    /// When a caller has what they need, the last contact can be compared with what they sent.
    private func checkLastContact() {
        guard let last = log.contacts.last else { return }
        for caller in callers.reversed() where caller.op.state == .done && caller.op.match(last.call) != .no {
            log.contacts[log.contacts.count - 1].truth = caller.sentTruth
            log.contacts[log.contacts.count - 1].isPending = false
            remove(caller)
            me.hisCall = ""
            return
        }
    }

    /// The operator has finished with the last contact: either the other station has it by now, or not.
    private func settlePending() {
        guard let last = log.contacts.last, last.isPending else { return }
        log.contacts[log.contacts.count - 1].isPending = false
    }

    /// Something about the station, without giving away what they send.
    func stationInfo(_ call: String) -> String {
        let country = data.countries.country(of: call)
        let place = country.map { "\($0.continent)/\($0.name)" } ?? ""
        switch kind {
        case .cqWpx: return place.isEmpty ? "" : "\(call) - \(place)"
        case .cwt:
            guard let entry = data.entry(for: call, in: kind) else { return "" }
            let isMember = entry.exchange2.allSatisfy(\.isASCIIDigit)
            let isNorthAmerican = ["United States of America", "Canada"].contains(country?.name)
            let note = entry.note.isEmpty || (!isMember && isNorthAmerican) ? place : entry.note
            return note.isEmpty ? "" : "\(call) - \(note)"
        case .cqWw, .arrlDx, .arrl10, .fieldDay:
            guard let entry = data.entry(for: call, in: kind) else { return "" }
            let showsPlace = switch kind {
            case .arrlDx: me.format.second == .state
            case .arrl10: entry.note.isEmpty
            case .fieldDay: entry.exchange2 == "DX"
            default: true
            }
            return ([call, entry.note] + (showsPlace ? [place] : [])).filter { !$0.isEmpty }.joined(separator: " - ")
        case .iaru:
            let note = data.entry(for: call, in: kind)?.note ?? ""
            return note.isEmpty && place.isEmpty ? "" : [call, note, place].filter { !$0.isEmpty }.joined(separator: " - ")
        case .sst, .naqp, .sweepstakes, .allJa, .acag, .hst:
            // It would give away the exchange, or there is nothing to say.
            return ""
        }
    }

    // MARK: Sound

    /// The next 512 samples, from -1 to 1. Everything in the simulation happens here, a block at a time.
    func nextBlock() -> [Float] {
        block += 1
        let count = Audio.blockSize
        var re = (0..<count).map { _ in 3 * Self.noise * (random.unit() - 0.5) }
        var im = (0..<count).map { _ in 3 * Self.noise * (random.unit() - 0.5) }

        if settings.qrn {
            for i in 0..<count where random.chance(0.01) { re[i] = 60 * Self.noise * (random.unit() - 0.5) }
            if random.chance(0.01) { stations.append(QrnStation(contest: self)) }
        }
        if settings.qrm && random.chance(0.0002) { stations.append(QrmStation(contest: self)) }

        let ritStep = 2 * .pi * Double(rit) / Double(Audio.sampleRate)
        for station in stations where station.state == .sending {
            let samples = station.nextBlock()
            for i in samples.indices {
                let phase = station.nextPhase() - ritPhase - Double(i) * ritStep
                let sample = Double(samples[i])
                re[i] += sample * cos(phase)
                im[i] -= sample * sin(phase)
            }
        }
        ritPhase = (ritPhase + Double(count) * ritStep).truncatingRemainder(dividingBy: 2 * .pi)

        if me.state == .sending { mixSidetone(&re, &im) }

        var result = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let (a, b) = filter.filter(re: re[i], im: im[i])
            result[i] = Float(max(-1, min(1, agc.process(modulator.modulate(re: a, im: b)) / Audio.fullScale)))
        }

        me.tick()
        for station in stations.reversed() { station.tick() }
        checkLastContact()
        if me.state != .sending { settlePending() }

        if mode == .single, !timeIsUp, callerCount == 0 {
            // No CQ needed: somebody is always about to call.
            me.messages = [.cq]
            addCaller().process(.meFinished)
        } else if settings.isHST, !timeIsUp {
            // In the HST there are always as many callers.
            while callerCount < settings.activity {
                me.messages = [.cq]
                addCaller().process(.meFinished)
            }
        }
        if timeIsUp && !isWaitingForLastContact() { isFinished = true }
        return result
    }

    private func mixSidetone(_ re: inout [Double], _ im: inout [Double]) {
        let samples = me.nextBlock()
        let level = 1 + settings.monitorLevel / 60
        var gain = pow(10, (level - 1) * 3)
        // Down to nothing over the last 3 dB.
        if level < 0.05 { gain *= level * 20 }
        var receiver = 1.0
        for i in samples.indices {
            let sample = gain * Double(samples[i])
            if settings.qsk {
                let ducked = 1 - sample / me.amplitude
                receiver = receiver > ducked ? ducked : receiver * 0.997 + 0.003
                re[i] = sample + receiver * re[i]
                im[i] = sample + receiver * im[i]
            } else {
                re[i] = sample
                im[i] = sample
            }
        }
    }

    /// At the end, a contact whose TU is being sent has 15 seconds to finish.
    private func isWaitingForLastContact() -> Bool {
        guard let last = log.contacts.last, last.truth == nil, me.messages.contains(.tu), me.state == .sending,
              callers.contains(where: { $0.op.match(last.call) != .no }) else { return false }
        if drainUntil == nil { drainUntil = block + Audio.blocks(seconds: 15) }
        return block <= drainUntil!
    }
}
