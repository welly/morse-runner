// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): CallLst.pas, CWOPS.pas, CWSST.pas, CqWpx.pas, SerNRGen.pas.
import Foundation

/// Somebody who might call, and what they send.
struct StationEntry {
    let call: String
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

    func stations(for contest: ContestKind) throws -> [StationEntry] {
        if let list = lists[contest] { return list }
        let file: String
        let list: [StationEntry]
        switch contest {
        case .cqWpx:
            file = "MASTER.DTA"
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(file)) else { throw Problem.missing(file) }
            list = Self.masterCalls(data).map { StationEntry(call: $0) }
        case .cwt:
            file = "CWOPS.LIST"
            list = Self.callHistory(try read(file))
        case .sst:
            file = "K1USNSST.txt"
            list = Self.callHistory(try read(file))
        }
        guard !list.isEmpty else { throw Problem.empty(file) }
        lists[contest] = list
        if contest != .cqWpx {
            indexes[contest] = Dictionary(list.enumerated().map { ($1.call, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return list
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
