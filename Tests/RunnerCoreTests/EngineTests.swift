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
    }

    @Test(arguments: [("G3AJM", "England"), ("F6/W7SST", "France"), ("RC2FX", "Kaliningrad"), ("KG4AB", "Guantanamo Bay"),
                      ("KG4ABC", "United States of America"), ("4U1WB", "United States of America"), ("JA1ABC", "Japan")])
    func countries(_ call: String, _ name: String) {
        #expect(data.countries.country(of: call)?.name == name)
    }

    @Test(arguments: [("G3AJM", true), ("4X1MK", true), ("F6/W7SST", true), ("G3", false), ("ABCDE", false), ("123", false), ("", false)])
    func validCalls(_ call: String, _ isValid: Bool) { #expect(Callsign.isValid(call) == isValid) }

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
    @Test func entryIsTidied() {
        #expect(Session.filtered("g3ajm/p !", for: .call, in: .cwt) == "G3AJM/P")
        #expect(Session.filtered("5nn", for: .exchange1, in: .cqWpx) == "599")
        #expect(Session.filtered("t1n", for: .exchange2, in: .cqWpx) == "019")
        #expect(Session.filtered("d4vid", for: .exchange1, in: .sst) == "DVID")
        #expect(Session.filtered("ma", for: .exchange2, in: .sst) == "MA")
    }

    @Test func badSettingsAreRefused() {
        var bad = settings(.cwt)
        bad.exchange = "DAVID"
        #expect(Session.problem(with: bad) != nil)
        bad.exchange = "david 123"
        #expect(Session.problem(with: bad) == nil)
        bad.call = ""
        #expect(Session.problem(with: bad) != nil)
        #expect(Session.problem(with: settings(.cqWpx)) == nil)
    }

    /// One contact with nothing but the Enter key, as in the manual.
    @Test(arguments: ContestKind.allCases) func enterWorksAContact(_ kind: ContestKind) throws {
        let session = Session(data: data)
        try session.start(settings(kind), seed: 5)
        run(session, blocks: 2)
        let caller = try #require(session.withContest { $0.stations.first as? DxStation } ?? nil)
        run(session, blocks: 120)
        session.edit(.call, caller.myCall)
        session.press(.enter)
        finishSending(session)
        // The cursor has moved to where the exchange goes, past the signal report.
        #expect(session.entry.focus == (kind.sendsName ? .exchange1 : .exchange2))
        for _ in 0..<40 where caller.op.state != .needEnd {
            run(session, blocks: 20)
            if session.withContest({ $0.me.state != .sending && caller.state != .sending }) == true,
               caller.op.state != .needEnd { session.press(.callAndExchange); finishSending(session) }
        }
        #expect(caller.op.state == .needEnd)
        session.edit(.exchange1, kind.sendsName ? caller.exchange1 : String(caller.rst))
        session.edit(.exchange2, kind.sendsName ? caller.exchange2 : String(caller.nr))
        session.press(.enter)
        #expect(session.entry == Entry())
        #expect(session.snapshot.log.contacts.first?.isPending == true)
        finishSending(session)
        run(session, blocks: 5)
        let contact = try #require(session.snapshot.log.contacts.first)
        #expect(contact.isGood)
        #expect(contact.corrections == "")
        #expect(session.snapshot.log.verified.total == 1)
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
    @Test(arguments: ContestKind.allCases, [RunMode.pileUp, .single]) func contestsRunToTheEnd(_ kind: ContestKind, _ mode: RunMode) throws {
        var chosen = settings(kind, mode)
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
