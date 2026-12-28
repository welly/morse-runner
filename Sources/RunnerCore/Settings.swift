// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Ini.pas, ExchFields.pas.
import Foundation

public enum ContestKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case cqWpx, cqWw, cwt, sst, arrlDx, arrl10, fieldDay, sweepstakes, naqp, iaru, allJa, acag, hst

    public var id: Self { self }

    public var name: String {
        switch self {
        case .cqWpx: "CQ WPX"
        case .cqWw: "CQ WW"
        case .cwt: "CWops CWT"
        case .sst: "K1USN SST"
        case .arrlDx: "ARRL DX"
        case .arrl10: "ARRL 10 Metre"
        case .fieldDay: "ARRL Field Day"
        case .sweepstakes: "ARRL Sweepstakes"
        case .naqp: "NCJ NAQP"
        case .iaru: "IARU HF"
        case .allJa: "JARL ALL JA"
        case .acag: "JARL ACAG"
        case .hst: "HST"
        }
    }

    var sendsName: Bool { [.cwt, .sst, .naqp].contains(self) }
    /// Starts with a signal report, which is nearly always 599.
    public var sendsReport: Bool { !sendsName && self != .fieldDay && self != .sweepstakes }
    /// Has a fixed kind of run, whose score is kept.
    public var hasCompetition: Bool { self == .cqWpx || self == .hst }
    /// The whole exchange is typed into one field, in any order.
    public var hasOneField: Bool { self == .sweepstakes }
    /// Its score is only a total.
    public var hasMultipliers: Bool { self != .hst }

    public var exchange1Title: String {
        switch self {
        case .cwt, .sst, .naqp: "Name"
        case .fieldDay: "Class"
        case .sweepstakes: "Nr Prec"
        default: "RST"
        }
    }

    public func exchange2Title(sendsPower: Bool) -> String {
        switch self {
        case .cqWpx, .hst: "Nr."
        case .cwt, .arrl10: "Exch"
        case .sst: "State/Prov/DX"
        case .cqWw: "CQ Zone"
        case .arrlDx: sendsPower ? "Power" : "State/Prov"
        case .fieldDay: "Section"
        case .sweepstakes: "Nr Prec CK Sect"
        case .naqp: "State"
        case .iaru: "Zone/Soc"
        case .allJa, .acag: "Number"
        }
    }
}

public enum RunMode: String, CaseIterable, Codable, Sendable {
    case pileUp, single, competition

    public func name(in contest: ContestKind) -> String {
        switch self {
        case .pileUp: "Pile-Up"
        case .single: "Single Calls"
        case .competition: contest == .hst ? "HST Competition" : "WPX Competition"
        }
    }
}

public enum SerialNumbers: String, CaseIterable, Codable, Sendable {
    case start, middle, end, custom
}

public struct RunnerSettings: Codable, Equatable, Sendable {
    public static let speeds = 10...100
    public static let pitches = Array(stride(from: 300, through: 900, by: 50))
    public static let bandwidths = Array(stride(from: 100, through: 600, by: 50))
    public static let ritLimit = 500

    public var contest = ContestKind.cqWpx
    public var runMode = RunMode.pileUp
    public var call = "G3AJM"
    /// By contest (raw value), as text: "5NN #".
    public var exchanges: [String: String] = [:]

    public var wpm = 25
    public var pitch = 600
    public var bandwidth = 500
    public var qsk = false
    /// Your own sidetone, in dB from -60 (silent) to 0.
    public var monitorLevel = 0.0

    public var qrn = false
    public var qrm = false
    public var qsb = false
    public var flutter = false
    public var lids = false
    /// How many stations answer a CQ, on average.
    public var activity = 2
    /// Minutes.
    public var duration = 30
    public var competitionDuration = 60

    /// How much slower and faster than you callers may send, in WPM.
    public var slowerBy = 0
    public var fasterBy = 0
    public var serialNumbers = SerialNumbers.start
    public var customSerials = SerialRange(text: "01-99")!
    public var faster5NN = false
    public var nilRemovesCaller = false
    public var callersSlowDown = false
    public var callersStay = false

    /// Character speed in the SST, when the overall speed is slower.
    public var farnsworthCharacterSpeed = 25
    /// In the Sweepstakes, half the time, the check and section come from the call history, as they would in a
    /// logging program. They are sometimes out of date.
    public var fillsCheckAndSection = true
    /// Sign after this many contacts without a CQ; 0 for never.
    public var stationIDRate = 3
    public var ritStep = 50
    public var speedStep = 2
    public var recordAudio = false
    public var recordingFolder: String?

    public init() {}

    /// What the operator chose to send in this contest, if they have.
    public var exchange: String? {
        get { exchanges[contest.rawValue] }
        set { exchanges[contest.rawValue] = newValue }
    }

    public var isHST: Bool { contest == .hst && runMode == .competition }

    /// As they are used: a competition has its own conditions and length.
    public var applied: RunnerSettings {
        var settings = self
        if !contest.hasCompetition && runMode == .competition { settings.runMode = .pileUp }
        guard settings.runMode == .competition else { return settings }
        // The WPX has everything switched on, and the HST nothing.
        let isWPX = contest == .cqWpx
        settings.qrn = isWPX
        settings.qrm = isWPX
        settings.qsb = isWPX
        settings.flutter = isWPX
        settings.lids = isWPX
        settings.duration = competitionDuration
        if !isWPX {
            settings.activity = 4
            settings.bandwidth = 600
            settings.serialNumbers = .start
            settings.exchange = nil
        }
        return settings
    }

    /// Settings saved by an older version may lack newer ones: those keep their defaults.
    public static func decode(_ data: Data) -> RunnerSettings? {
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaults = try? JSONEncoder().encode(RunnerSettings()),
              var merged = try? JSONSerialization.jsonObject(with: defaults) as? [String: Any] else { return nil }
        merged.merge(saved) { $1 }
        guard let data = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
        return try? JSONDecoder().decode(RunnerSettings.self, from: data)
    }
}

/// A range of serial numbers typed as "01-99": leading zeros are sometimes sent.
public struct SerialRange: Codable, Equatable, Sendable {
    public let text: String
    let low: Int
    let high: Int
    let digits: Int

    public init?(text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ (1...4).contains($0.count) && $0.allSatisfy(\.isASCIIDigit) }),
              let low = Int(parts[0]), let high = Int(parts[1]), low > 0, low <= high else { return nil }
        self.text = text
        self.low = low
        self.high = high
        digits = parts[0].count
    }
}

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
    var isASCIILetter: Bool { ("A"..."Z").contains(self) }
}

/// The operator's own exchange, checked and taken apart.
struct SentExchange: Equatable {
    var first: String
    var second: String
    /// The number to start from, or nil for "#".
    var serial: Int?

    init(first: String, second: String, serial: Int?) {
        self.first = first
        self.second = second
        self.serial = serial
    }

    init?(_ text: String, format: ExchangeFormat) {
        let text = text.uppercased().trimmingCharacters(in: .whitespaces)
        if format.second == .checkAndSection {
            guard Self.matches(text, "([0-9]{1,4}|#)? *[QABUMS] +[0-9]{2} *[A-Z]{2,3}"),
                  let letter = text.firstIndex(where: \.isASCIILetter) else { return nil }
            let number = text[..<letter]
            let rest = text[text.index(after: letter)...].filter { $0 != " " }
            serial = Int(number.filter(\.isASCIIDigit))
            // "123A" is sent without a space, "123 A" with one.
            first = (number.isEmpty || number.hasSuffix(" ") ? " " : "") + String(text[letter])
            second = rest.prefix(2) + " " + rest.dropFirst(2)
            return
        }

        let parts = text.split(separator: " ").map(String.init)
        guard (1...2).contains(parts.count) else { return nil }
        first = parts[0]
        second = parts.count > 1 ? parts[1] : ""
        let firstRule = switch format.first {
        case .report: "[1-5E][1-9N][1-9N]"
        case .name: "[A-Z]+"
        case .fieldDayClass: "[1-9][0-9]*[A-F]"
        case .numberAndPrecedence: ""
        }
        let secondRule = switch format.second {
        case .serial: "[0-9OTN]{1,5}|#"
        case .member, .stateOrDX, .zoneOrSociety: "[0-9A-Z]+"
        case .section, .stateOrMexico: "[A-Z]{2,3}"
        case .state: "[A-Z]{2}"
        case .power: "[0-9AOTN]+|KW?"
        case .cqZone: "[0-9OANT]{1,2}"
        case .prefecture, .city: "[0-9AOTN]+[LMHP]"
        case .place: "[0-9A-Z/]+"
        case .nothing: "[0-9A-Z/]*"
        case .region: "[123]"
        case .checkAndSection: ""
        }
        guard Self.matches(first, firstRule), Self.matches(second, secondRule) else { return nil }
        if format.second == .serial { serial = Int(ExchangeFormat.uncut(second)) }
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: "^(\(pattern))$", options: .regularExpression) != nil
    }

    var rst: Int { Int(first.replacingOccurrences(of: "E", with: "5").replacingOccurrences(of: "N", with: "9")) ?? 599 }
}
