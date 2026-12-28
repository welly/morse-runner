// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Util/ArrlSections.pas, Util/Lexer.pas, Util/SSExchParser.pas.
import Foundation

/// ARRL and RAC sections.
enum Section {
    /// In call areas, so that neighbours in the list are easily confused.
    static let all = """
        CO IA KS MN MO ND NE SD CT EMA ME NH RI VT WMA ENY NLI NNJ NNY SNJ WNY DE EPA MDC WPA \
        AL GA KY NC NFL SC SFL TN VA WCF PR VI AR LA MS NM NTX OK STX WTX EB LAX ORG SB SCV SDG SF SJV SV PAC \
        AK AZ EWA ID MT NV OR UT WWA WY MI OH WV IL IN WI AB BC GH MB NB NL NS ONE ONN ONS PE QC SK TER
        """.split(separator: " ").map(String.init)
    static let set = Set(all)

    private static let states: [String: String] = {
        var result: [String: String] = [:]
        for (state, sections) in ["MA": "EMA WMA", "NY": "ENY NLI NNY WNY", "NJ": "NNJ SNJ", "PA": "EPA WPA", "FL": "NFL SFL WCF",
                                  "TX": "NTX STX WTX", "WA": "EWA WWA", "CA": "EB LAX ORG SB SCV SDG SF SJV SV", "MD": "MDC",
                                  "ON": "GH ONE ONN ONS"] {
            for section in sections.split(separator: " ") { result[String(section)] = state }
        }
        return result
    }()

    /// The state or province a section is in. MDC is shared between Maryland and DC, in turn.
    static func state(_ section: String, call: String, mdcCount: inout Int) -> String {
        switch section {
        case "MDC":
            mdcCount += 1
            return mdcCount % 2 == 1 ? "MD" : "DC"
        case "NL": return Callsign.wpxPrefix(call) == "VO2" ? "LB" : "NF"
        case "TER": return ["VY0": "NU", "VY1": "YT"][Callsign.wpxPrefix(call)] ?? "NT"
        default: return states[section] ?? section
        }
    }

    static func neighbour(of section: String, _ random: RandomSource) -> String {
        guard let index = all.firstIndex(of: section) else { return section }
        if index == all.count - 1 || (index > 0 && random.chance(0.5)) { return all[index - 1] }
        return all[index + 1]
    }
}

/// A Sweepstakes exchange as it is typed: number, precedence, check and section in any order, with later ones
/// correcting those before. It may hold a corrected call too.
struct SweepstakesExchange: Equatable {
    private enum Kind { case digit, twoDigits, digits, letters, call, precedence, section }
    private struct Token { var kind: Kind; var value: String }

    private(set) var number: Int?
    private(set) var precedence: String?
    private(set) var check: String?
    private(set) var section: String?
    private(set) var call: String?
    private(set) var problem: String?

    private static let rules: [(Kind, NSRegularExpression)] = [
        (.call, #"(?<=\b)([A-Z\d]{2,}/)?([A-Z]{1,2}|\d[A-Z]|[A-Z]\d|\d[A-Z]{2})([0-9])([A-Z\d]*[A-Z])(/[A-Z\d]+)?(/[A-Z\d]+)?\b"#),
        (.digits, #"\d\d\d+"#), (.twoDigits, #"\d\d"#), (.digit, #"\d"#), (.letters, "[A-Z]+"),
    ].map { ($0, try! NSRegularExpression(pattern: $1)) }

    private static func tokens(_ text: String) -> [Token]? {
        let source = text as NSString
        var tokens: [Token] = []
        var position = 0
        while position < source.length {
            if source.substring(with: NSRange(location: position, length: 1)) == " " { position += 1; continue }
            let rest = NSRange(location: position, length: source.length - position)
            // So that a call must begin a word.
            let found = rules.lazy.compactMap { kind, rule in
                rule.firstMatch(in: text, options: [.anchored, .withTransparentBounds], range: rest).map { (kind, $0.range) }
            }.first
            guard let (kind, range) = found else { return nil }
            var token = Token(kind: kind, value: source.substring(with: range))
            if kind == .letters {
                if token.value.count == 1, "QABUMS".contains(token.value) { token.kind = .precedence }
                else if Section.set.contains(token.value) { token.kind = .section }
            } else if kind == .digit, token.value == "0" {
                token = Token(kind: .twoDigits, value: "00")
            }
            tokens.append(token)
            position = NSMaxRange(range)
        }
        return tokens
    }

    init(_ text: String) {
        guard let all = Self.tokens(text) else { problem = "Invalid exchange"; return }
        call = all.last { $0.kind == .call }?.value
        let tokens = all.filter { $0.kind != .call }

        // Token values. A number is free to become the check until something shows that it isn't.
        var number: String?, check: String?
        var numberIsBound = false
        var canRotate = false
        var lastPair: String?
        var unbound: [String] = []
        var skip = false
        for (i, token) in tokens.enumerated() {
            if skip { skip = false; continue }
            let next = i + 1 < tokens.count ? tokens[i + 1] : nil
            let isLetters = next.map { [.letters, .section, .precedence].contains($0.kind) } ?? false
            let sectionFollows = isLetters && (2...3).contains(next!.value.count)
            let precedenceFollows = isLetters && next!.value.count == 1

            switch token.kind {
            case .digit, .digits:
                let value = (Int(token.value) ?? 10_001) > 10_000 ? "10000" : token.value
                if sectionFollows {
                    if Int(value)! < 100 {
                        check = value
                        canRotate = false
                        lastPair = nil
                        numberIsBound = true
                        unbound.append(value)
                        if next!.kind == .section { section = next!.value }
                    }
                    skip = true
                } else {
                    number = value
                    numberIsBound = true
                    unbound.append(value)
                    if precedenceFollows {
                        if next!.kind == .precedence { precedence = next!.value }
                        skip = true
                    }
                }
            case .twoDigits:
                lastPair = token.value
                if precedenceFollows {
                    number = token.value
                    lastPair = nil
                    canRotate = false
                    numberIsBound = true
                    if next!.kind == .precedence {
                        precedence = next!.value
                        skip = true
                    }
                } else {
                    // The first of two pairs is the number.
                    if check != nil, !numberIsBound, canRotate { number = check }
                    check = token.value
                    canRotate = !sectionFollows
                    if sectionFollows {
                        if next!.kind == .section { section = next!.value }
                        skip = true
                    }
                }
            case .letters where token.value.count == 2:
                // Perhaps the start of a call.
                if number != nil, let pair = lastPair {
                    check = pair
                    canRotate = true
                } else if let last = unbound.popLast() {
                    check = last
                    canRotate = true
                    if let previous = unbound.last { number = previous }
                }
            case .precedence:
                precedence = token.value
                if number != nil { numberIsBound = true }
            case .section: section = token.value
            case .letters, .call: break
            }
        }
        self.number = number.flatMap { Int($0) }
        self.check = check.flatMap { Int($0) }.map { String(format: "%02d", $0) }
        problem = self.number == nil ? "Missing or invalid number" : precedence == nil ? "Missing or invalid precedence"
            : self.check == nil ? "Missing or invalid check" : section == nil ? "Missing or invalid section" : nil
    }

    /// "123A W1AW 72 CT", so far as it has been typed.
    func summary(call typed: String) -> String {
        guard number != nil || precedence != nil || check != nil || section != nil || call != nil else { return "" }
        return ["\(number ?? 0)\(precedence ?? "")", call ?? typed, check ?? "", section ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
}
