// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): CallLst.pas, CWOPS.pas, CWSST.pas, CqWpx.pas, SerNRGen.pas,
// CqWW.pas, ArrlDx.pas, ArrlFd.pas, ArrlSS.pas, NaQp.pas, IaruHf.pas, ALLJA.pas, ACAG.pas, Arrl10m.Reader.pas.
import Foundation

/// Somebody who might call, and what they send.
struct StationEntry: Equatable {
    var call: String
    var exchange1 = ""
    var exchange2 = ""
    /// Where they are, or something else about them.
    var note = ""
}

/// The lists of stations and countries, read once, when first needed.
public final class ContestData {
    public enum Problem: LocalizedError {
        case missing(String), empty(String)
        public var errorDescription: String? {
            switch self {
            case .missing(let file): "The data file \(file) could not be read."
            case .empty(let file): "The data file \(file) has no stations in it."
            }
        }
    }

    public let folder: URL
    private var lists: [ContestKind: [StationEntry]] = [:]
    private var indexes: [ContestKind: [String: Int]] = [:]
    public private(set) lazy var countries = CountryList(text: (try? read("DXCC.LIST")) ?? "")

    public init(folder: URL) { self.folder = folder }

    private func read(_ file: String) throws -> String {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(file)) else { throw Problem.missing(file) }
        return String(decoding: data, as: UTF8.self)
    }

    /// Everybody in a contest's list. In some, not all of them call: see `callers`.
    func stations(for contest: ContestKind) throws -> [StationEntry] {
        if let list = lists[contest] { return list }
        let file = Self.file(for: contest)
        let list: [StationEntry]
        switch contest {
        case .cqWpx, .hst:
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(file)) else { throw Problem.missing(file) }
            list = Self.masterCalls(data).map { StationEntry(call: $0) }
        case .cwt, .sst: list = Self.callHistory(try read(file))
        case .arrl10: list = Self.tenMetreScores(try read(file), corrections: try read("Arrl10m-corrections.txt"))
        default: list = Self.callHistory(try read(file), for: contest)
        }
        guard !list.isEmpty else { throw Problem.empty(file) }
        lists[contest] = list
        if contest != .cqWpx && contest != .hst {
            indexes[contest] = Dictionary(list.enumerated().map { ($1.call, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return list
    }

    private static func file(for contest: ContestKind) -> String {
        switch contest {
        case .cqWpx, .hst: "MASTER.DTA"
        case .cwt: "CWOPS.LIST"
        case .sst: "K1USNSST.txt"
        case .cqWw: "CQWWCW.txt"
        case .arrlDx: "ARRLDXCW_USDX.txt"
        case .arrl10: "arrl-10-2025.tsv"
        case .fieldDay: "FDGOTA.txt"
        case .sweepstakes: "SSCW.txt"
        case .naqp: "NAQPCW.txt"
        case .iaru: "IARU_HF.txt"
        case .allJa: "JARL_ALLJA.TXT"
        case .acag: "JARL_ACAG.TXT"
        }
    }

    /// Who may call in one run.
    func callers(for contest: ContestKind, me: String, random: RandomSource) throws -> [StationEntry] {
        let list = try stations(for: contest)
        let result: [StationEntry]
        switch contest {
        case .arrlDx:
            // The USA and Canada send their state (the first field here), and the rest their power (the second).
            let isLocal = countries.country(of: me)?.isUSAOrCanada ?? false
            result = list.filter { !(isLocal ? $0.exchange2 : $0.exchange1).isEmpty }.map {
                StationEntry(call: $0.call, exchange2: isLocal ? $0.exchange2 : $0.exchange1, note: $0.note)
            }
        case .fieldDay: result = Self.fieldDayStations(list, random)
        case .sweepstakes:
            // Those whose year isn't known.
            result = list.map { entry in
                guard entry.exchange1.isEmpty else { return entry }
                var entry = entry
                entry.exchange1 = String(format: "%02d", random.below(100))
                return entry
            }
        default: result = list
        }
        guard !result.isEmpty else { throw Problem.empty(Self.file(for: contest)) }
        return result
    }

    /// Somebody about to call, with what they send made complete; or nil if they can't take part. Finding a country
    /// is slow, so this waits until they are chosen.
    func prepare(_ entry: StationEntry, for contest: ContestKind, me: String, random: RandomSource) -> StationEntry? {
        var entry = entry
        switch contest {
        case .arrlDx, .iaru:
            if countries.country(of: entry.call) == nil { return nil }
        case .naqp:
            guard let country = countries.country(of: entry.call) else { return nil }
            if country.isNorthAmerican {
                if entry.exchange2.isEmpty {
                    guard let prefix = country.prefix else { return nil }
                    entry.exchange2 = prefix
                }
            } else if !(countries.country(of: me)?.isNorthAmerican ?? false) {
                // The rest of the world works only North America.
                return nil
            }
        case .arrl10:
            guard let country = countries.country(of: entry.call) else { return nil }
            if !entry.call.contains("/"), entry.call.count <= 9, random.chance(0.005) {
                return StationEntry(call: entry.call + "/MM", exchange2: String(1 + random.below(3)))
            }
            if entry.call == "4U1WB" { entry.exchange2 = "DC" }
            if country.name == "Alaska" { entry.exchange2 = "AK" }
            if country.name == "Hawaii" { entry.exchange2 = "HI" }
            if country.sendsStateOnTenMetres && entry.exchange2.isEmpty { return nil }
        default: break
        }
        return entry
    }

    func entry(for call: String, in contest: ContestKind) -> StationEntry? {
        indexes[contest]?[call].flatMap { lists[contest]?[$0] }
    }

    /// Super Check Partial's file: an index of 37 × 37 + 1 numbers, then calls ended by zeros, in several places each.
    static func masterCalls(_ data: Data) -> [String] {
        let indexBytes = (37 * 37 + 1) * 4
        guard data.count > indexBytes else { return [] }
        func number(at offset: Int) -> Int {
            (0..<4).reduce(0) { $0 | Int(data[data.startIndex + offset + $1]) << (8 * $1) }
        }
        guard number(at: 0) == indexBytes, number(at: indexBytes - 4) == data.count else { return [] }
        var seen = Set<String>()
        for piece in data.dropFirst(indexBytes).split(separator: 0) {
            let call = String(decoding: piece, as: UTF8.self)
            if !call.hasPrefix("VER2"), Callsign.isValid(call), Keyer.canSend(call) { seen.insert(call) }
        }
        return seen.sorted()
    }

    /// The rows of a file with named columns, as N1MM's call history files have.
    private static func rows(_ text: String, separator: Character = ",", columns: [String] = [],
                             _ make: (_ field: (String) -> String) -> StationEntry?) -> [StationEntry] {
        func numbered(_ names: [String]) -> [String: Int] {
            Dictionary(names.enumerated().map { ($1.trimmingCharacters(in: .whitespaces).lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        }
        var columns = numbered(columns)
        var seen = Set<String>()
        var result: [StationEntry] = []
        for line in text.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let fields = line.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
            if fields[0].hasPrefix("!!Order!!") { columns = numbered(Array(fields.dropFirst())); continue }
            if fields[0] == "cabrillo_id" { columns = numbered(fields); continue }
            let entry = make { name in
                guard let index = columns[name], index < fields.count else { return "" }
                return fields[index].trimmingCharacters(in: .whitespaces)
            }
            guard var entry else { continue }
            entry.call = entry.call.uppercased()
            entry.exchange1 = entry.exchange1.uppercased()
            entry.exchange2 = entry.exchange2.uppercased()
            guard Callsign.isValid(entry.call), entry.call.count <= 12, Keyer.canSend(entry.call + entry.exchange1 + entry.exchange2),
                  seen.insert(entry.call).inserted else { continue }
            result.append(entry)
        }
        return result
    }

    private static func callHistory(_ text: String, for contest: ContestKind) -> [StationEntry] {
        rows(text, columns: contest == .allJa || contest == .acag ? ["call", "exch1", "usertext"] : []) { field in
            var entry = StationEntry(call: field("call"), note: field("usertext"))
            switch contest {
            case .cqWw:
                entry.exchange2 = field("cqzone")
                guard Int(entry.exchange2) != nil else { return nil }
            case .arrlDx:
                (entry.exchange1, entry.exchange2) = (field("state"), field("power"))
                guard entry.exchange1.count <= 6, entry.exchange2.count <= 4 else { return nil }
            case .fieldDay:
                (entry.exchange1, entry.exchange2) = (field("exch1"), field("sect"))
                guard Int(entry.exchange1.dropLast()) != nil, entry.exchange1.count <= 3, (2...3).contains(entry.exchange2.count) else { return nil }
            case .sweepstakes:
                entry.exchange2 = field("sect")
                guard Section.set.contains(entry.exchange2.uppercased()) else { return nil }
                if let check = Int(field("ck")), (0...99).contains(check) { entry.exchange1 = String(format: "%02d", check) }
            case .naqp:
                (entry.exchange1, entry.exchange2) = (field("name"), field("state"))
                guard (2...10).contains(entry.exchange1.count), entry.exchange1.uppercased().allSatisfy(\.isASCIILetter),
                      entry.exchange2.count <= 6 else { return nil }
            case .iaru:
                entry.exchange2 = field("sect")
                guard !entry.exchange2.isEmpty else { return nil }
            case .allJa, .acag:
                entry.exchange2 = field("exch1")
                guard entry.exchange2.uppercased().range(of: "^[0-9]+[LMHP]$", options: .regularExpression) != nil else { return nil }
            case .cqWpx, .hst, .cwt, .sst, .arrl10: return nil
            }
            return entry
        }
    }

    /// The ARRL's table of scores gives sections, but states are sent.
    private static func tenMetreScores(_ text: String, corrections: String) -> [StationEntry] {
        let states = Dictionary(rows(corrections) { StationEntry(call: $0("call"), exchange2: $0("state")) }.map { ($0.call, $0.exchange2) },
                                uniquingKeysWith: { $1 })
        var mdcCount = 0
        return rows(text, separator: "\t") { field in
            let call = field("call").uppercased(), section = field("section").uppercased()
            let state = ["MDC", "NL", "TER"].contains(section) ? states[call] : nil
            return StationEntry(call: call, exchange2: state ?? Section.state(section, call: call, mdcCount: &mdcCount), note: field("club"))
        }
    }

    /// Since 2020 many club members have been on from home as well. One station is taken from each club, the one with
    /// the most transmitters, and a quarter of those at home.
    private static func fieldDayStations(_ list: [StationEntry], _ random: RandomSource) -> [StationEntry] {
        func transmitters(_ entry: StationEntry) -> Int { Int(entry.exchange1.dropLast()) ?? 0 }
        var result: [StationEntry] = []
        var clubs: [String: StationEntry] = [:]
        var members: [String: [StationEntry]] = [:]
        for entry in list {
            if "BDE".contains(entry.exchange1.last!) {
                if !entry.note.isEmpty { members[entry.note, default: []].append(entry) }
                else if random.chance(0.25) { result.append(entry) }
            } else if entry.note.isEmpty {
                result.append(entry)
            } else if transmitters(entry) > clubs[entry.note].map(transmitters) ?? -1 {
                clubs[entry.note] = entry
            }
        }
        result += clubs.values
        for club in members.keys.sorted() where clubs[club] == nil {
            let most = members[club]!.map(transmitters).max()!
            let choices = members[club]!.filter { transmitters($0) == most }
            let choice = choices[random.below(choices.count)]
            if choice.exchange1.hasSuffix("B") || random.chance(0.25) { result.append(choice) }
        }
        return result.sorted { $0.call < $1.call }
    }

    /// N1MM's call history files: Call, Name, Exchange, Notes.
    static func callHistory(_ text: String) -> [StationEntry] {
        text.split(whereSeparator: \.isNewline).compactMap { line -> StationEntry? in
            guard !line.hasPrefix("#"), !line.hasPrefix("!!Order!!") else { return nil }
            let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 3 else { return nil }
            let call = fields[0].uppercased(), name = fields[1].uppercased(), exchange = fields[2].uppercased()
            guard !call.isEmpty, (1...10).contains(name.count), (1...5).contains(exchange.count),
                  Keyer.canSend(call + name + exchange) else { return nil }
            return StationEntry(call: call, exchange1: name, exchange2: exchange,
                                note: fields.count > 3 ? fields[3].trimmingCharacters(in: .whitespaces) : "")
        }
    }
}

/// Serial numbers as they were part-way through a real CQ WPX.
struct SerialNumberGenerator {
    /// Logs sent in for 2023, by the highest number the operator reached (from F6FVY): start of range, logs.
    private static let logs: [(start: Int, count: Int)] = [
        (0, 344), (10, 188), (20, 178), (30, 164), (40, 156), (50, 179), (60, 149), (70, 126), (80, 118), (90, 124),
        (100, 957), (200, 628), (300, 368), (400, 257), (500, 239), (600, 150), (700, 129), (800, 100), (900, 65),
        (1000, 79), (1100, 59), (1200, 47), (1300, 44), (1400, 26), (1500, 28), (1600, 36), (1700, 23), (1800, 25),
        (1900, 23), (2000, 17), (2100, 24), (2200, 16), (2300, 15), (2400, 7), (2500, 11), (2600, 6), (2700, 11),
        (2800, 4), (2900, 5), (3000, 6), (3100, 1), (3200, 4), (3300, 6), (3400, 3), (3500, 1), (3600, 2), (3700, 3),
        (3800, 0), (3900, 1), (4000, 2), (4100, 0), (4200, 0), (4300, 0), (4400, 0), (4500, 0), (4600, 1), (4700, 0),
        (4800, 0), (4900, 0), (5000, 0),
    ]

    private var bins: [(start: Int, width: Int, count: Int)]

    init(range: SerialRange, usesLogs: Bool) {
        if usesLogs {
            bins = zip(Self.logs, Self.logs.dropFirst())
                .filter { $0.0.start >= range.low && $0.0.start < range.high }
                .map { ($0.0.start, $0.1.start - $0.0.start, $0.0.count) }
        } else {
            bins = [(range.low, range.high - range.low + 1, 1)]
        }
    }

    func next(_ random: RandomSource) -> Int {
        var pick = random.below(bins.reduce(0) { $0 + $1.count })
        for bin in bins {
            if pick < bin.count { return bin.start + random.below(bin.width) }
            pick -= bin.count
        }
        return bins[0].start
    }
}
