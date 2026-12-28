// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Util/CallsignUtils.pas, DXCC.pas.
import Foundation

public enum Callsign {
    /// A letter just before a digit, and a letter somewhere after it: G3AJM, but not G3 or 3A5.
    public static func isValid(_ call: String) -> Bool {
        let bytes = Array(call.utf8)
        func isLetter(_ b: UInt8) -> Bool { b >= 65 && b <= 90 }
        func isDigit(_ b: UInt8) -> Bool { b >= 48 && b <= 57 }
        for i in bytes.indices.dropFirst() where isDigit(bytes[i]) && isLetter(bytes[i - 1]) {
            var j = i + 1
            while j < bytes.count, isLetter(bytes[j]) || isDigit(bytes[j]) {
                if isLetter(bytes[j]) { return true }
                j += 1
            }
        }
        return false
    }

    /// The part of a call that says where it is, without /P and the like: "F6/W7SST" gives "F6".
    static func locationPart(_ call: String) -> (part: String, digit: Character?) {
        var call = call
        // In this order, as the original does.
        for suffix in ["/QRP", "/MM", "/M", "/P"] where call.hasSuffix(suffix) {
            call.removeLast(suffix.count)
            break
        }
        call = call.replacingOccurrences(of: "//", with: "/")
        guard call.count >= 2 else { return ("", nil) }
        guard let slash = call.firstIndex(of: "/") else { return (call, nil) }

        let before = String(call[..<slash]), after = String(call[call.index(after: slash)...])
        var part: String
        var digit: Character?
        if before.isEmpty {
            part = after
        } else if after.isEmpty {
            part = before
        } else if before.count == 1, before.first!.isASCIIDigit {
            (part, digit) = (after, before.first)
        } else if after.count == 1, after.first!.isASCIIDigit {
            (part, digit) = (before, after.first)
        } else {
            part = before.count <= after.count ? before : after
        }
        if part.contains("/") { part = "" }
        return (part, digit)
    }

    /// The WPX prefix: "G3AJM" gives "G3", "DL/G3AJM" gives "DL0".
    public static func wpxPrefix(_ call: String) -> String {
        let (part, digit) = locationPart(call)
        guard !part.isEmpty else { return "" }
        var result = Array(part)
        while result.count > 2, !result.last!.isASCIIDigit { result.removeLast() }
        if !result.last!.isASCIIDigit { result.append("0") }
        if let digit { result[result.count - 1] = digit }
        return String(result.prefix(5))
    }
}

/// Which country a call is in.
public final class CountryList {
    public struct Country: Equatable, Sendable {
        public let name: String
        public let continent: String
        /// The first, where a country has several.
        let ituZone: Int?
        let cqZone: Int?
        /// The usual prefix, where there is only one.
        let prefix: String?
    }

    private struct Rule {
        let expression: NSRegularExpression
        let country: Country
    }
    /// Later lines win, so they are kept in reverse.
    private let rules: [Rule]
    /// The rules are slow to try, and the same calls come up again and again.
    private var known: [String: Country?] = [:]
    private let lock = NSLock()

    init(text: String) {
        rules = text.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
            guard !line.hasPrefix("#"), fields.count == 7, !fields[1].hasPrefix("!ignore"),
                  let expression = try? NSRegularExpression(pattern: "^(\(fields[1]))") else { return nil }
            func zone(_ text: String) -> Int? { Int(text.prefix(while: \.isASCIIDigit)) }
            let isPlain = fields[1].allSatisfy { $0.isASCIILetter || $0.isASCIIDigit }
            return Rule(expression: expression, country: Country(
                name: fields[2], continent: fields[3], ituZone: zone(fields[4]), cqZone: zone(fields[5]),
                prefix: isPlain ? fields[1] : nil))
        }.reversed()
    }

    public var count: Int { rules.count }

    public func country(of call: String) -> Country? {
        lock.lock()
        defer { lock.unlock() }
        if let country = known[call] { return country }
        let country = lookUp(call)
        known[call] = .some(country)
        return country
    }

    private func lookUp(_ call: String) -> Country? {
        var prefix = Callsign.locationPart(call).part
        // KG4 with two letters is Guantanamo Bay; with one or three, the USA.
        if prefix.hasPrefix("KG4"), !prefix.hasPrefix("KG44"), [4, 6].contains(prefix.count) { prefix = "K" }
        // Antarctica
        if prefix == "CE9" || prefix == "KC4"
            || (prefix.count == 6 && (prefix.hasPrefix("KC4AA") || prefix.hasPrefix("KC4US"))) { prefix = "CE9KC4" }
        // In Washington DC, though it looks like the United Nations.
        if prefix == "4U1WB" { prefix = "W0" }
        guard !prefix.isEmpty else { return nil }
        let range = NSRange(prefix.startIndex..., in: prefix)
        return rules.first { $0.expression.firstMatch(in: prefix, range: range) != nil }?.country
    }
}
