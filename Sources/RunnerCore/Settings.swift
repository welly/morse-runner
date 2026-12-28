// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Ini.pas, ExchFields.pas.
import Foundation

public enum ContestKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case cqWpx, cwt, sst

    public var id: Self { self }

    public var name: String {
        switch self {
        case .cqWpx: "CQ WPX"
        case .cwt: "CWops CWT"
        case .sst: "K1USN SST"
        }
    }

    /// What the operator sends until they change it.
    public var defaultExchange: String {
        switch self {
        case .cqWpx: "5NN #"
        case .cwt: "DAVID 123"
        case .sst: "BRUCE MA"
        }
    }

    /// What the exchange should look like, for error messages.
    public var exchangeHelp: String {
        switch self {
        case .cqWpx: "RST and serial number, such as 5NN # or 5NN 123"
        case .cwt: "name and CWops number, state or country, such as DAVID 123"
        case .sst: "name and state, province or DX, such as BRUCE MA"
        }
    }

    /// Name first (CWT, SST), or a signal report.
    var sendsName: Bool { self != .cqWpx }
    var sendsSerial: Bool { self == .cqWpx }

    public var exchange1Title: String { sendsName ? "Name" : "RST" }
    public var exchange2Title: String {
        switch self {
        case .cqWpx: "Nr."
        case .cwt: "Exch"
        case .sst: "State/Prov/DX"
        }
    }
}

public enum RunMode: String, CaseIterable, Codable, Sendable {
    case pileUp, single, competition

    public var name: String {
        switch self {
        case .pileUp: "Pile-Up"
        case .single: "Single Calls"
        case .competition: "WPX Competition"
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
    /// Sign after this many contacts without a CQ; 0 for never.
    public var stationIDRate = 3
    public var ritStep = 50
    public var speedStep = 2
    public var recordAudio = false
    public var recordingFolder: String?

    public init() {}

    public var exchange: String {
        get { exchanges[contest.rawValue] ?? contest.defaultExchange }
        set { exchanges[contest.rawValue] = newValue }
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

    init?(_ text: String, contest: ContestKind) {
        let parts = text.uppercased().split(separator: " ").map(String.init)
        guard (1...2).contains(parts.count) else { return nil }
        first = parts[0]
        second = parts.count > 1 ? parts[1] : ""
        if contest.sendsName {
            guard first.allSatisfy(\.isASCIILetter),
                  !second.isEmpty, second.allSatisfy({ $0.isASCIILetter || $0.isASCIIDigit }) else { return nil }
        } else {
            guard Self.matches(first, "[1-5E][1-9N][1-9N]"),
                  Self.matches(second, "[0-9OTN]{1,5}|#") else { return nil }
        }
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: "^(\(pattern))$", options: .regularExpression) != nil
    }

    var rst: Int { Int(first.replacingOccurrences(of: "E", with: "5").replacingOccurrences(of: "N", with: "9")) ?? 599 }

    /// The number to start from, or nil for "#".
    var serial: Int? {
        Int(second.replacingOccurrences(of: "T", with: "0").replacingOccurrences(of: "O", with: "0")
            .replacingOccurrences(of: "N", with: "9"))
    }
}
