// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// Ported from Morse Runner Community Edition (github.com/w7sst/MorseRunner): Ini.pas, ExchFields.pas, Contest.pas, DualExchContest.pas,
// Log.pas, and the unit for each contest.
import Foundation

/// The two halves of an exchange, as one station sends it.
struct ExchangeFormat: Equatable, Sendable {
    enum First: Sendable { case report, name, fieldDayClass, numberAndPrecedence }
    enum Second: Sendable {
        case serial, member, stateOrDX, section, state, power, cqZone, zoneOrSociety, prefecture, city
        /// NAQP: a state, province or country; stations outside North America send only their name.
        case place, nothing
        /// ARRL 10 Metre: a state in the USA, Canada or Mexico, or an ITU region from a ship.
        case stateOrMexico, region
        case checkAndSection
    }
    var first: First
    var second: Second

    /// What was heard may be typed with or without cut numbers and leading zeros.
    func sameSecond(_ a: String, _ b: String) -> Bool {
        switch second {
        case .cqZone: Self.figures(a) == Self.figures(b)
        case .power: Self.uncut(a) == Self.uncut(b)
        default: a == b
        }
    }

    static func uncut(_ text: String) -> String {
        let cuts: [Character: Character] = ["T": "0", "O": "0", "A": "1", "N": "9"]
        return String(text.map { cuts[$0] ?? $0 })
    }
    static func figures(_ text: String) -> Int { Int(uncut(text)) ?? 0 }
}

extension CountryList.Country {
    var isUSAOrCanada: Bool { ["United States of America", "Canada"].contains(name) }
    /// Inside the NAQP.
    var isNorthAmerican: Bool { continent == "NA" || name == "Hawaii" }
    /// Sends a state in the ARRL 10 Metre.
    var sendsStateOnTenMetres: Bool { isUSAOrCanada || ["Mexico", "Alaska", "Hawaii"].contains(name) }
}

extension ContestKind {
    /// What the operator sends.
    func sent(by me: String, _ countries: CountryList) -> ExchangeFormat {
        guard self == .arrlDx else { return received(from: me, by: me, countries) }
        let isLocal = countries.country(of: me)?.isUSAOrCanada ?? false
        return ExchangeFormat(first: .report, second: isLocal ? .state : .power)
    }

    /// What another station sends the operator.
    func received(from call: String, by me: String, _ countries: CountryList) -> ExchangeFormat {
        switch self {
        case .cqWpx, .hst: return ExchangeFormat(first: .report, second: .serial)
        case .cwt: return ExchangeFormat(first: .name, second: .member)
        case .sst: return ExchangeFormat(first: .name, second: .stateOrDX)
        case .cqWw: return ExchangeFormat(first: .report, second: .cqZone)
        case .fieldDay: return ExchangeFormat(first: .fieldDayClass, second: .section)
        case .iaru: return ExchangeFormat(first: .report, second: .zoneOrSociety)
        case .allJa: return ExchangeFormat(first: .report, second: .prefecture)
        case .acag: return ExchangeFormat(first: .report, second: .city)
        case .sweepstakes: return ExchangeFormat(first: .numberAndPrecedence, second: .checkAndSection)
        case .arrlDx:
            // The USA and Canada work the rest of the world.
            let isLocal = countries.country(of: me)?.isUSAOrCanada ?? false
            return ExchangeFormat(first: .report, second: isLocal ? .power : .state)
        case .naqp:
            let isLocal = countries.country(of: call)?.isNorthAmerican ?? false
            return ExchangeFormat(first: .name, second: isLocal ? .place : .nothing)
        case .arrl10:
            if call.hasSuffix("/MM") { return ExchangeFormat(first: .report, second: .region) }
            // Until the call is complete it could be either.
            let isLocal = countries.country(of: call)?.sendsStateOnTenMetres ?? true
            return ExchangeFormat(first: .report, second: isLocal ? .stateOrMexico : .serial)
        }
    }

    /// Something sensible for a station there to send, until they change it.
    func defaultExchange(for call: String, _ countries: CountryList) -> String {
        let country = countries.country(of: call)
        let isLocal = country?.isUSAOrCanada ?? false
        switch self {
        case .cqWpx, .hst: return "5NN #"
        case .cwt: return "DAVID 123"
        case .sst: return isLocal ? "BRUCE MA" : "BRUCE DX"
        case .cqWw: return "5NN \(country?.cqZone ?? 3)"
        case .arrlDx: return isLocal ? "5NN ON" : "5NN 100"
        case .arrl10: return country?.sendsStateOnTenMetres ?? false ? "5NN OR" : "5NN #"
        case .fieldDay: return isLocal ? "3A OR" : "1D DX"
        case .sweepstakes: return "A 72 OR"
        case .naqp: return country?.isNorthAmerican ?? false ? "ALEX ON" : "ALEX"
        case .iaru: return "5NN \(country?.ituZone ?? 6)"
        case .allJa: return "5NN 10H"
        case .acag: return "5NN 1002H"
        }
    }

    /// What the operator should be sending, for error messages.
    func exchangeHelp(_ format: ExchangeFormat) -> String {
        switch format.second {
        case .serial: "RST and serial number, such as 5NN # or 5NN 123"
        case .member: "name and CWops number, state or country, such as DAVID 123"
        case .stateOrDX: "name and state, province or DX, such as BRUCE MA"
        case .section: "class and section, such as 3A OR or 1D DX"
        case .state: "RST and state or province, such as 5NN ON"
        case .power: "RST and power, such as 5NN 100 or 5NN KW"
        case .cqZone: "RST and CQ zone, such as 5NN 14"
        case .zoneOrSociety: "RST and ITU zone or IARU society, such as 5NN 27"
        case .prefecture: "RST, prefecture number and power letter, such as 5NN 10H"
        case .city: "RST, city or district number and power letter, such as 5NN 1002H"
        case .place: "name and state, province or country, such as ALEX ON"
        case .nothing: "name, such as ALEX"
        case .stateOrMexico: "RST and state or province, such as 5NN OR"
        case .region: "RST and ITU region, such as 5NN 2"
        case .checkAndSection: "precedence, check and section, such as A 72 OR or 123 A 72 OR"
        }
    }

    // MARK: Scoring

    /// The points for a contact, and the multipliers it counts towards.
    func value(call: String, exchange2: String, me: String, mySecond: String, _ countries: CountryList) -> (points: Int, multipliers: [String]) {
        let country = countries.country(of: call)
        func some(_ text: String) -> [String] { text.isEmpty ? [] : [text] }
        switch self {
        case .cqWpx: return (1, some(Callsign.wpxPrefix(call)))
        case .hst: return (Keyer.length(call), [])
        case .cwt: return (1, some(call))
        case .sst: return (1, some(exchange2 == "DX" ? country?.name ?? exchange2 : exchange2))
        case .cqWw:
            let zone = exchange2.isEmpty ? [] : ["Zone \(ExchangeFormat.figures(exchange2))"]
            // A ship counts only for its zone.
            guard let country, !call.hasSuffix("/MM") else { return (call.hasSuffix("/MM") ? 0 : 1, zone) }
            let mine = countries.country(of: me)
            let points = country.continent != mine?.continent ? 3 : country == mine ? 0 : country.continent == "NA" ? 2 : 1
            return (points, zone + [["Alaska", "Hawaii"].contains(country.name) ? "United States of America" : country.name])
        case .arrlDx:
            let isLocal = countries.country(of: me)?.isUSAOrCanada ?? false
            return (3, isLocal ? some(country?.name ?? "") : some(exchange2))
        case .arrl10:
            if call.hasSuffix("/MM") { return (4, exchange2.isEmpty ? [] : ["Region \(exchange2)"]) }
            guard let country, !country.sendsStateOnTenMetres else { return (4, some(exchange2)) }
            return (4, [country.name])
        // There are no multipliers.
        case .fieldDay: return (2, ["All"])
        case .sweepstakes: return (2, some(exchange2.split(separator: " ").last.map(String.init) ?? "").filter { $0 != "?" })
        case .naqp: return (1, country?.isNorthAmerican ?? false ? some(exchange2) : [])
        case .iaru:
            let zone = Int(exchange2)
            let multiplier = zone.map(String.init) ?? exchange2
            // Headquarters stations, and your own zone.
            if zone == nil || zone == Int(mySecond) { return (1, some(multiplier)) }
            guard let country else { return (1, some(multiplier)) }
            return (country.continent == countries.country(of: me)?.continent ? 3 : 5, some(multiplier))
        case .allJa, .acag:
            // Without the power letter.
            return (1, some(exchange2.last.map("LMHP".contains) ?? false ? String(exchange2.dropLast()) : exchange2))
        }
    }
}
