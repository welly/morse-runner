import Foundation
import Testing
@testable import RunnerCore

let testData = ContestData(folder: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/Data").standardizedFileURL)

private let data = testData

private func settings(_ contest: ContestKind, _ mode: RunMode = .single) -> RunnerSettings {
    var settings = RunnerSettings()
    settings.contest = contest
    settings.runMode = mode
    settings.wpm = 30
    return settings
}

private func run(_ session: Session, blocks: Int) { for _ in 0..<blocks { _ = session.nextBlock() } }

private func finishSending(_ session: Session) {
    var count = 0
    repeat { run(session, blocks: 1); count += 1 } while count < 2000 && session.withContest { $0.me.state == .sending } == true
}

struct SoundTests {
    @Test func parisTakesOneMinuteAtItsSpeed() {
        // "PARIS " is 48 units here; the same word five times shows the length without the padding.
        for wpm in [15, 25, 40] {
            let one = Keyer(farnsworth: false).envelope("PARIS", speed: wpm, characterSpeed: wpm).count
            let more = Keyer(farnsworth: false).envelope(Array(repeating: "PARIS", count: 21).joined(separator: " "), speed: wpm, characterSpeed: wpm).count
            let word = Double(more - one) / 20 / Double(Audio.sampleRate)
            #expect(abs(word - 60 / Double(wpm)) < 0.01 * 60 / Double(wpm) + 0.005)
        }
    }

    @Test func farnsworthStretchesOnlyTheGaps() {
        let keyer = Keyer(farnsworth: true)
        func keyDown(_ speed: Int) -> Float { keyer.envelope("CQ SST", speed: speed, characterSpeed: 25).reduce(0, +) }
        #expect(abs(keyDown(15) - keyDown(25)) < 1)
        let one = keyer.envelope("PARIS", speed: 15, characterSpeed: 25).count
        let more = keyer.envelope(Array(repeating: "PARIS", count: 21).joined(separator: " "), speed: 15, characterSpeed: 25).count
        #expect(abs(Double(more - one) / 20 / Double(Audio.sampleRate) - 4) < 0.1)
    }

    @Test(arguments: [1, 5, 25, 60, 100, 160]) func keyingStaysInRange(_ wpm: Int) {
        let samples = Keyer(farnsworth: false).envelope("<<<5NN>>> /?=.,", speed: wpm, characterSpeed: wpm)
        #expect(samples.count % Audio.blockSize == 0)
        #expect(samples.allSatisfy { $0 >= 0 && $0 <= 1.001 })
        #expect(samples.contains { $0 > 0.9 })
    }

    @Test func fasterReportIsShorter() {
        let keyer = Keyer(farnsworth: false)
        let plain = keyer.envelope("5NN 5NN 5NN 5NN", speed: 25, characterSpeed: 25)
        let quick = keyer.envelope("<<<<<<<<5NN 5NN 5NN 5NN>>>>>>>>", speed: 25, characterSpeed: 25)
        #expect(quick.count < plain.count)
    }

    @Test func sidetoneIsAtTheChosenPitch() throws {
        for pitch in [400, 600, 900] {
            var chosen = settings(.cqWpx, .pileUp)
            chosen.pitch = pitch
            let session = Session(data: data)
            try session.start(chosen, seed: 1)
            session.press(.cq)
            let samples = (0..<20).flatMap { _ in session.nextBlock()! }
            func power(_ hz: Double) -> Double {
                var re = 0.0, im = 0.0
                for (i, sample) in samples.enumerated() {
                    let angle = 2 * .pi * hz * Double(i) / Double(Audio.sampleRate)
                    re += Double(sample) * cos(angle)
                    im += Double(sample) * sin(angle)
                }
                return re * re + im * im
            }
            let loudest = stride(from: 200.0, through: 1200, by: 5).max { power($0) < power($1) }!
            #expect(abs(loudest - Double(pitch)) <= 30)
        }
    }

    @Test func bandNoiseIsAudibleButNotLoud() throws {
        let session = Session(data: data)
        try session.start(settings(.cqWpx, .pileUp), seed: 1)
        run(session, blocks: 10)
        let samples = (0..<40).flatMap { _ in session.nextBlock()! }
        let level = sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
        #expect((0.02...0.35).contains(level))
        #expect(samples.allSatisfy { abs($0) <= 1 })
    }
}

struct DataTests {
    @Test func listsLoad() throws {
        #expect(try data.stations(for: .cqWpx).count > 40_000)
        #expect(try data.stations(for: .cwt).count > 6_000)
        #expect(try data.stations(for: .sst).count > 10_000)
        #expect(data.countries.count > 330)
        #expect(try data.stations(for: .cqWw).count > 7_000)
        #expect(try data.stations(for: .arrlDx).count > 7_000)
        // As the original's own test of its reader, with the header taken off.
        #expect(try data.stations(for: .arrl10).count > 6_300)
        #expect(try data.stations(for: .fieldDay).count > 2_000)
        #expect(try data.stations(for: .sweepstakes).count > 2_000)
        #expect(try data.stations(for: .naqp).count > 3_500)
        #expect(try data.stations(for: .iaru).count > 3_000)
        #expect(try data.stations(for: .allJa).count > 500)
        #expect(try data.stations(for: .acag).count > 500)
    }

    @Test(arguments: [("G3AJM", "England"), ("F6/W7SST", "France"), ("RC2FX", "Kaliningrad"), ("KG4AB", "Guantanamo Bay"),
                      ("KG4ABC", "United States of America"), ("4U1WB", "United States of America"), ("JA1ABC", "Japan")])
    func countries(_ call: String, _ name: String) {
        #expect(data.countries.country(of: call)?.name == name)
    }

    @Test(arguments: [("G3AJM", true), ("4X1MK", true), ("F6/W7SST", true), ("G3", false), ("ABCDE", false), ("123", false), ("", false)])
    func validCalls(_ call: String, _ isValid: Bool) { #expect(Callsign.isValid(call) == isValid) }

    @Test func bothSidesOfTheARRLDX() throws {
        let random = RandomSource(seed: 1)
        for (me, isLocal) in [("W1AW", true), ("VE3AA", true), ("G3AJM", false), ("KH6AA", false)] {
            let callers = try data.callers(for: .arrlDx, me: me, random: random)
            #expect(callers.count > 1_000)
            for _ in 0..<200 {
                guard let caller = data.prepare(callers[random.below(callers.count)], for: .arrlDx, me: me, random: random) else { continue }
                #expect(data.countries.country(of: caller.call)?.isUSAOrCanada == !isLocal, "\(caller.call) called \(me)")
                #expect(!caller.exchange2.isEmpty)
            }
        }
    }

    @Test func tenMetreStationsSendWhatTheyShould() throws {
        let random = RandomSource(seed: 2)
        let callers = try data.callers(for: .arrl10, me: "G3AJM", random: random)
        #expect(callers.first { $0.call == "4A2DX" }?.exchange2 == "AGS")
        var kinds = Set<ExchangeFormat.Second>()
        for _ in 0..<2_000 {
            guard let caller = data.prepare(callers[random.below(callers.count)], for: .arrl10, me: "G3AJM", random: random) else { continue }
            let format = ContestKind.arrl10.received(from: caller.call, by: "G3AJM", data.countries)
            kinds.insert(format.second)
            #expect((format.second == .serial) == caller.exchange2.isEmpty, "\(caller)")
        }
        #expect(kinds == [.serial, .stateOrMexico, .region])
    }

    @Test func aFieldDayClubIsOnceOnly() throws {
        let callers = try data.callers(for: .fieldDay, me: "W1AW", random: RandomSource(seed: 1))
        let clubs = callers.map(\.note).filter { !$0.isEmpty }
        #expect(Set(clubs).count == clubs.count)
        #expect(callers.count > 1_000)
    }

    @Test func serialNumbersFitTheirRange() {
        let random = RandomSource(seed: 3)
        for (text, usesLogs, range) in [("50-500", true, 50...499), ("500-5000", true, 500...4999), ("01-99", false, 1...99)] {
            let generator = SerialNumberGenerator(range: SerialRange(text: text)!, usesLogs: usesLogs)
            let numbers = (0..<20_000).map { _ in generator.next(random) }
            #expect(numbers.allSatisfy(range.contains))
        }
        #expect(SerialRange(text: "9-1") == nil)
        #expect(SerialRange(text: "x") == nil)
    }

    @Test func oldSettingsKeepNewDefaults() {
        let saved = Data(#"{"wpm": 33, "call": "K1ABC"}"#.utf8)
        let decoded = RunnerSettings.decode(saved)
        #expect(decoded?.wpm == 33)
        #expect(decoded?.call == "K1ABC")
        #expect(decoded?.ritStep == 50)
    }
}

struct SessionTests {
    private func tidy(_ text: String, _ field: EntryField, _ contest: ContestKind, call: String = "", me: String = "G3AJM") -> String {
        let session = Session(data: data)
        var chosen = settings(contest)
        chosen.call = me
        session.update(chosen)
        session.edit(.call, call)
        return session.filtered(text, for: field)
    }

    @Test func entryIsTidied() {
        #expect(tidy("g3ajm/p !", .call, .cwt) == "G3AJM/P")
        #expect(tidy("5nn", .exchange1, .cqWpx) == "599")
        #expect(tidy("t1n", .exchange2, .cqWpx) == "019")
        #expect(tidy("d4vid", .exchange1, .sst) == "DVID")
        #expect(tidy("ma", .exchange2, .sst) == "MA")
        #expect(tidy("a4", .exchange2, .cqWw) == "14")
        #expect(tidy("kw", .exchange2, .arrlDx, me: "W1AW") == "KW")
        #expect(tidy("on5", .exchange2, .arrlDx) == "ON")
        #expect(tidy("t23", .exchange2, .arrl10, call: "F5ABC") == "023")
        #expect(tidy("tx", .exchange2, .arrl10, call: "W1AW") == "TX")
        #expect(tidy("3a", .exchange1, .fieldDay) == "3A")
        #expect(tidy("1002h", .exchange2, .acag) == "1002H")
        #expect(tidy("123 a w1aw 72ct", .exchange2, .sweepstakes) == "123 A W1AW 72CT")
    }

    @Test func badSettingsAreRefused() {
        let session = Session(data: data)
        var bad = settings(.cwt)
        bad.exchange = "DAVID"
        #expect(session.problem(with: bad) != nil)
        bad.exchange = "david 123"
        #expect(session.problem(with: bad) == nil)
        bad.call = ""
        #expect(session.problem(with: bad) != nil)
        // The usual exchange is right wherever the operator is.
        for kind in ContestKind.allCases {
            for call in ["G3AJM", "W1AW", "VE3AA", "JA1ABC", "KH6AA", "VK3AA", "ZL9A"] {
                var usual = settings(kind)
                usual.call = call
                #expect(session.problem(with: usual) == nil, "\(kind) \(call)")
            }
        }
    }

    @Test(arguments: [(ContestKind.cqWw, "G3AJM", "5NN 14"), (.cqWw, "W1AW", "5NN 3"), (.iaru, "G3AJM", "5NN 27"), (.arrlDx, "G3AJM", "5NN 100"),
                      (.arrlDx, "W1AW", "5NN ON"), (.arrl10, "G3AJM", "5NN #"), (.arrl10, "W1AW", "5NN OR"), (.naqp, "G3AJM", "ALEX")])
    func theUsualExchange(_ kind: ContestKind, _ call: String, _ expected: String) {
        var chosen = settings(kind)
        chosen.call = call
        #expect(Session(data: data).exchange(chosen) == expected)
    }

    /// One contact with nothing but the Enter key, as in the manual.
    @Test(arguments: ContestKind.allCases, ["G3AJM", "W1AW"]) func enterWorksAContact(_ kind: ContestKind, _ me: String) throws {
        let session = Session(data: data)
        var chosen = settings(kind)
        chosen.call = me
        chosen.fillsCheckAndSection = false
        try session.start(chosen, seed: 5)
        run(session, blocks: 2)
        let caller = try #require(session.withContest { $0.stations.first as? DxStation } ?? nil)
        run(session, blocks: 120)
        session.edit(.call, caller.myCall)
        session.press(.enter)
        finishSending(session)
        // The cursor has moved to where the exchange goes, past the signal report.
        #expect(session.entry.focus == (kind.sendsName || kind == .fieldDay ? .exchange1 : .exchange2))
        for _ in 0..<40 where caller.op.state != .needEnd {
            run(session, blocks: 20)
            if session.withContest({ $0.me.state != .sending && caller.state != .sending }) == true,
               caller.op.state != .needEnd { session.press(.callAndExchange); finishSending(session) }
        }
        #expect(caller.op.state == .needEnd)
        let sent = caller.sentTruth
        if kind.hasOneField {
            session.edit(.exchange2, session.filtered("\(sent.exchange1) \(sent.exchange2)", for: .exchange2))
        } else {
            for (field, text) in [(EntryField.exchange1, sent.exchange1), (.exchange2, sent.format.second == .nothing ? "" : sent.exchange2)] {
                #expect(session.filtered(text, for: field) == text)
                session.edit(field, text)
            }
        }
        session.press(.enter)
        #expect(session.entry == Entry())
        #expect(session.snapshot.log.contacts.first?.isPending == true)
        finishSending(session)
        run(session, blocks: 5)
        let contact = try #require(session.snapshot.log.contacts.first)
        #expect(contact.isGood)
        #expect(contact.corrections == "")
        #expect(contact.points > 0 || kind == .cqWw)
        #expect(session.snapshot.log.verified == session.snapshot.log.raw)
    }

    @Test func mistakesAreCorrected() throws {
        let session = Session(data: data)
        try session.start(settings(.cqWpx), seed: 5)
        session.edit(.call, "G3XYZ")
        session.press(.save)
        run(session, blocks: 2)
        let contact = try #require(session.snapshot.log.contacts.first)
        #expect(contact.isNotInLog)
        #expect(contact.corrections == "NIL")
        #expect(session.snapshot.log.raw.total == 1)
        #expect(session.snapshot.log.verified.total == 0)
    }

    @Test func aCallCanBeCorrectedWhileItIsSent() throws {
        let session = Session(data: data)
        try session.start(settings(.cqWpx, .pileUp), seed: 5)
        session.edit(.call, "G3XYZ")
        session.press(.hisCall)
        run(session, blocks: 5)
        session.edit(.call, "G3XYA")
        #expect(session.withContest { $0.me.hisCall } == "G3XYA")
        // Too late for the first letter.
        run(session, blocks: 10)
        session.edit(.call, "M3XYA")
        #expect(session.withContest { $0.me.hisCall } == "G3XYA")
    }

    @Test func escapeStopsSending() throws {
        let session = Session(data: data)
        try session.start(settings(.cwt, .pileUp), seed: 5)
        session.press(.cq)
        run(session, blocks: 3)
        #expect(session.withContest { $0.me.state } == .sending)
        session.press(.abort)
        #expect(session.withContest { $0.me.state } == .listening)
    }

    @Test func ritIsLimited() throws {
        let session = Session(data: data)
        try session.start(settings(.cqWpx, .pileUp), seed: 1)
        for _ in 0..<30 { session.changeRIT(by: 1) }
        #expect(session.snapshot.rit == 500)
        session.changeRIT(by: 0)
        #expect(session.snapshot.rit == 0)
    }

    @Test func recordingIsAWavFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let session = Session(data: data)
        try session.start(settings(.cqWpx), recordingTo: url, seed: 1)
        run(session, blocks: 10)
        session.stop()
        #expect(session.nextBlock() == nil)
        #expect(try Data(contentsOf: url).count == 44 + 10 * 1024)
    }

    /// What each contact is worth.
    @Test(arguments: [
        (ContestKind.cqWw, "G3AJM", "F5ABC", "14", 1, ["Zone 14", "France"]), (.cqWw, "G3AJM", "M0ABC", "14", 0, ["Zone 14", "England"]),
        (.cqWw, "G3AJM", "KH6AA", "31", 3, ["Zone 31", "United States of America"]), (.cqWw, "W1AW", "VE3AA", "04", 2, ["Zone 4", "Canada"]),
        (.cqWw, "G3AJM", "F5ABC/MM", "14", 0, ["Zone 14"]),
        (.arrlDx, "G3AJM", "W1AW", "CT", 3, ["CT"]), (.arrlDx, "W1AW", "G3AJM", "KW", 3, ["England"]),
        (.arrl10, "G3AJM", "W1AW", "CT", 4, ["CT"]), (.arrl10, "G3AJM", "F5ABC", "12", 4, ["France"]),
        (.arrl10, "G3AJM", "K1AA/MM", "2", 4, ["Region 2"]),
        (.fieldDay, "W1AW", "K1ABC", "CT", 2, ["All"]), (.sweepstakes, "W1AW", "K1ABC", "72 CT", 2, ["CT"]),
        (.naqp, "G3AJM", "W1AW", "CT", 1, ["CT"]), (.naqp, "W1AW", "G3AJM", "DX", 1, []),
        (.iaru, "G3AJM", "F5ABC", "27", 1, ["27"]), (.iaru, "G3AJM", "DL1ABC", "28", 3, ["28"]), (.iaru, "G3AJM", "W1AW", "8", 5, ["8"]),
        (.iaru, "G3AJM", "GB2HQ", "RSGB", 1, ["RSGB"]), (.allJa, "G3AJM", "JA1ABC", "10H", 1, ["10"]), (.acag, "G3AJM", "JA1ABC", "1002M", 1, ["1002"]),
    ]) func contactsAreScored(_ kind: ContestKind, _ me: String, _ call: String, _ exchange: String, _ points: Int, _ multipliers: [String]) {
        let value = kind.value(call: call, exchange2: exchange, me: me, mySecond: "27", data.countries)
        #expect(value.points == points)
        #expect(value.multipliers == multipliers)
    }

    @Test func hstCallsAreScoredByLength() {
        // P is 11 units, A 5, R 7, I 3, S 5, and there are 4 gaps of 3; less than PARIS's 50 by the word space of 7.
        #expect(Keyer.length("PARIS") == 43)
        #expect(Keyer.length("E") == 1)
    }

    @Test func zonesAndPowerMayBeCut() {
        let zone = ExchangeFormat(first: .report, second: .cqZone), power = ExchangeFormat(first: .report, second: .power)
        #expect(zone.sameSecond("05", "5") && zone.sameSecond("A4", "14") && !zone.sameSecond("4", "14"))
        #expect(power.sameSecond("1TT", "100") && power.sameSecond("KW", "KW") && !power.sameSecond("K", "KW"))
    }

    @Test func aCallInTheSweepstakesExchangeCorrectsIt() throws {
        let session = Session(data: data)
        var chosen = settings(.sweepstakes, .pileUp)
        chosen.fillsCheckAndSection = false
        try session.start(chosen, seed: 5)
        session.edit(.call, "W1AX")
        session.press(.enter)
        finishSending(session)
        #expect(session.withContest { $0.me.hisCall } == "W1AX")
        session.edit(.exchange2, "123 A 72")
        #expect(session.snapshot.exchangeSummary == "123A W1AX 72")
        // Not finished, so it asks again.
        session.press(.enter)
        #expect(session.snapshot.message == "Missing or invalid section")
        #expect(session.snapshot.log.contacts.isEmpty)
        finishSending(session)
        session.edit(.exchange2, "123 A 72 CT W1AW")
        #expect(session.snapshot.exchangeSummary == "123A W1AW 72 CT")
        session.press(.enter)
        #expect(session.withContest { $0.me.hisCall } == "W1AW")
        let contact = try #require(session.snapshot.log.contacts.first)
        #expect((contact.call, contact.exchange1, contact.exchange2) == ("W1AW", "123 A", "72 CT"))
    }

    @Test func dxCountsAsItsCountryInTheSST() throws {
        let session = Session(data: data)
        try session.start(settings(.sst), seed: 1)
        for (call, state) in [("G3AJM", "DX"), ("M0ABC", "DX"), ("F5ABC", "DX"), ("K1ABC", "MA"), ("W1AW", "MA")] {
            session.edit(.call, call)
            session.edit(.exchange2, state)
            session.press(.save)
        }
        #expect(session.snapshot.log.raw.multipliers == 3)
    }
}

struct ContestTests {
    /// Whole contests, worked by the automatic operator.
    @Test(arguments: ContestKind.allCases, [("G3AJM", RunMode.pileUp), ("G3AJM", .single), ("W1AW", .pileUp)])
    func contestsRunToTheEnd(_ kind: ContestKind, _ run: (call: String, mode: RunMode)) throws {
        // The others are the same from both sides.
        if run.call == "W1AW", ![.arrlDx, .arrl10, .naqp, .cqWw].contains(kind) { return }
        var chosen = settings(kind, run.mode)
        chosen.call = run.call
        chosen.duration = 4
        chosen.faster5NN = true
        chosen.callersSlowDown = true
        chosen.nilRemovesCaller = true
        let session = Session(data: data)
        let robot = AutomaticOperator(session: session)
        try session.start(chosen, seed: 11)
        while session.nextBlock() != nil { robot.tick() }
        let result = session.snapshot
        #expect(result.completedRuns == 1)
        #expect((240...256).contains(result.seconds))
        #expect(result.log.contacts.count >= 8)
        // Only the last can be cut off by the end.
        #expect(result.log.contacts.filter { !$0.isGood && !$0.isDupe }.count <= 1)
    }

    @Test func aCompetitionHasEverythingOn() throws {
        var chosen = settings(.cqWpx, .competition)
        chosen.competitionDuration = 3
        chosen.serialNumbers = .middle
        let session = Session(data: data)
        let robot = AutomaticOperator(session: session, mistakes: 0.5)
        try session.start(chosen, seed: 4)
        #expect(session.withContest { $0.settings.lids && $0.settings.qrm && $0.settings.flutter } == true)
        while session.nextBlock() != nil { robot.tick() }
        let log = session.snapshot.log
        #expect(log.contacts.count >= 5)
        #expect(log.verified.points < log.raw.points)
    }

    @Test func theHSTHasItsOwnRules() throws {
        var chosen = settings(.hst, .competition)
        chosen.competitionDuration = 5
        chosen.qrm = true
        chosen.lids = true
        chosen.activity = 9
        chosen.serialNumbers = .end
        chosen.exchange = "5NN 77"
        let session = Session(data: data)
        let robot = AutomaticOperator(session: session)
        try session.start(chosen, seed: 4)
        #expect(session.withContest { !$0.settings.qrm && !$0.settings.lids && $0.me.nr == 1 && $0.settings.duration == 5 } == true)
        run(session, blocks: 3)
        #expect(session.withContest { $0.callerCount } == 4)
        #expect(session.withContest { contest in contest.stations.allSatisfy { ($0 as? DxStation)?.wpm == 30 } } == true)
        while session.nextBlock() != nil { robot.tick() }
        let log = session.snapshot.log
        #expect(log.contacts.count >= 5)
        #expect(log.verified.total == log.contacts.filter(\.isGood).reduce(0) { $0 + Keyer.length($1.call) })
        #expect(Set(log.contacts.map(\.call)).count == log.contacts.count)
    }

    @Test func theSameSeedGivesTheSameContest() throws {
        func play() throws -> ContestLog {
            var chosen = settings(.cwt, .pileUp)
            chosen.duration = 1
            let session = Session(data: data)
            let robot = AutomaticOperator(session: session)
            try session.start(chosen, seed: 9)
            while session.nextBlock() != nil { robot.tick() }
            return session.snapshot.log
        }
        #expect(try play() == play())
    }
}
