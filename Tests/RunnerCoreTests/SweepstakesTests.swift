// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// The original's own tests: SSExchParserTest.pas, MySSExchTest.pas and Test.ArrlSections.pas.
import Testing
@testable import RunnerCore

struct SweepstakesTests {
    /// What was typed, and number.precedence.check.section, perhaps with the call and what is wrong.
    @Test(arguments: """
        1,1...-Missing/Invalid Precedence
        12,0..12.-Missing/Invalid Serial Number
        123,123...-Missing/Invalid Precedence
        1234,1234...-Missing/Invalid Precedence
        11 22,11..22.
        11 22 33,22..33.
        11 22 33 44,33..44.
        1,1...-Missing/Invalid Precedence
        1 2,2...
        1 2 3,3...
        1 2 3 4,4...
        0 01,0..01.
        01 0,1..00.
        0 01 02,1..02.
        01 0 02,0..02.
        01 02 0,2..00.
        0 01 02 03,2..03.
        01 0 02 03,2..03.
        01 02 0 03,0..03.
        01 02 03 0,3..00.
        9999 A 72 OR,9999.A.72.OR
        10000 A 72 OR,10000.A.72.OR
        10001 A 72 OR,10000.A.72.OR
        99999 A 72 OR,10000.A.72.OR
        999999 A 72 OR,10000.A.72.OR
        1 A,1.A..
        12 A,12.A..
        123 A,123.A..
        1234 A,1234.A..
        1 X,1...
        12 X,12...
        123 X,123...
        1234 X,1234...
        1 A 123 B,123.B..
        1 A 123 B M,123.M..
        1 A B,1.B..
        1 A B U M S,1.S..
        12 OR,0..12.OR
        12 34 OR,12..34.OR
        12 34 OR 56,12..56.OR
        12 34 OR 56 78,56..78.OR
        12 OR 34,0..34.OR
        12 OR 34 56,34..56.OR
        1 2 3 ID 4,4..03.ID
        1 2 3 ID 4 OR,2..04.OR
        1 2 3 ID 4 OR WWA,2..04.WWA
        1 2 3 ID 4 X,4..03.ID
        1 2 3 ID 4 XX,2..04.ID
        1 2 3 ID 4 XX OR WWA,2..04.WWA
        1 2 3 ID 4 XYZ,2..04.ID
        1 2 3 ID 4 WXYZ,4..03.ID
        11 22 33 ID 44,22..44.ID
        11 22 33 ID 44 55,44..55.ID
        11 22 33 ID 44 55 66,55..66.ID
        11 12 13 XX,12..13.
        11 12 13 XYZ,12..13.
        11 12 13 XX OR,12..13.OR
        11 22 33 ID 44 X,44..33.ID
        11 22 33 ID 44 XX,22..44.ID
        11 22 33 ID 44 XYZ,22..44.ID
        11 22 33 ID 44 WXYZ,22..44.ID
        11 22 33 ID 44 O,44..33.ID
        11 22 33 ID 44 OR,22..44.OR
        11 12 13 XX,12..13.
        11 12 13 XX YY,12..13.
        11 12 13 XX YY WWA,12..13.WWA
        11 7 13 XX YY WWA,7..13.WWA
        7 11 8 XX YY WWA,7..08.WWA
        12 A 34 OR,12.A.34.OR
        1 22 3 ID,1..03.ID
        1 22 3 ID 4,4..03.ID
        1 A 22 3 ID 4,4.A.03.ID
        1 ID 22 3 A 4,4.A.22.ID
        1 A 22 4 ID 3 4,4.A.04.ID
        1 A 22 ID 3 4,4.A.22.ID
        1 A 22 123 ID 4,4.A.22.
        22 ID 1 A,1.A.22.ID
        123 11 A ID,11.A..ID
        72 OR 73 56 A,56.A.73.OR
        72 OR 73 74 56 A,56.A.74.OR
        72 OR 73 A 72 73 A,73.A.72.OR
        72OR  73 A 72 73A,73.A.72.OR
        72 OR 73 A 72 73,73.A.73.OR
        72OR 73A 72 73,73.A.73.OR
        72 OR 73 A 72 73 74,73.A.74.OR
        72 OR 73 72 A 74 75,72.A.75.OR
        72OR  73 72A  74 75,72.A.75.OR
        1 2 OR 10 11 A,11.A.10.OR
        1 2 OR 10 3 11 A,11.A.10.OR
        1 2OR  10 3 11A,11.A.10.OR
        XX YY ZZ 1,1...
        XX YY ZZ 1 XX,0..01.
        XX YY ZZ 1 XX YY,0..01.
        XX YY ZZ 1 XX YY B,0.B.01.
        XX YY ZZ 1 XX YY ID,0..01.ID
        XX YY ZZ 1 XX ID B,0.B.01.ID
        XX YY ZZ 1 XX B,0.B.01.
        XX YY ZZ 1 XX B ID,0.B.01.ID
        10A20OR,10.A.20.OR
        20OR10A,10.A.20.OR
        20OR 10A,10.A.20.OR
        10 20OR 30A,30.A.20.OR
        20OR 10 30A,30.A.10.OR
        20OR10A W1AW,10.A.20.OR.W1AW
        10A20OR W1AW,10.A.20.OR.W1AW
        W1AW 20OR10A,10.A.20.OR.W1AW
        W1AW 10A20OR,10.A.20.OR.W1AW
        W1AW10A20OR,0....W1AW10A20OR
        10A20ORW1AW,10.A.01.
        86 TN,0..86.TN
        86 TN WM,0..86.
        86 TN WM 6,6..86.TN-Missing/Invalid Precedence
        86 TN WM 66,0..66.TN-Missing/Invalid Serial Number
        86 TN WM 66 B,66.B.86.TN
        86 TN WM4Q 66 B,66.B.86.TN.WM4Q
        98,0..98.
        98 WNY,0..98.WNY
        98 WNY 1,1..98.WNY
        98 WNY 11,0..11.WNY
        98 WNY 11 A,11.A.98.WNY
        98 WNY N2DC 11 A,11.A.98.WNY.N2DC
        98 WNY N2DC 11A,11.A.98.WNY.N2DC
        98 WNY 11A N2DC,11.A.98.WNY.N2DC
        98 11A WNY N2DC,11.A.98.WNY.N2DC
        11A 98 WNY N2DC,11.A.98.WNY.N2DC
        98 WNY 11A N2DC,11.A.98.WNY.N2DC
        98 WNY N2DC 11A,11.A.98.WNY.N2DC
        98 N2DC WNY 11A,11.A.98.WNY.N2DC
        N2DC 98 WNY 11A,11.A.98.WNY.N2DC
        123 124 11 A UT,11.A..UT
        123 124 11 A UT 0,11.A.00.UT
        123 124 11 A UT 125,125.A..UT
        1 111 OR,1...
        12 111 OR,0..12.
        12 111 OR UT,0..12.UT
        12 111 OR UT 13,12..13.UT
        12 111 OR UT 13,12..13.UT
        12        UT 13,0..13.UT
        12 111 OR UT,0..12.UT
        12 A OR 133,133.A..OR
        12 A OR 13,12.A.13.OR
        12 OR 13,0..13.OR
        11 12 ORR 133,133..12.
        11 12 UT 13,11..13.UT
        11 12 XYZ 13,11..13.
        11 12 XYZZ 123,123..12.
        11 12,11..12.
        11 12 A,12.A.11.
        11 12 A 1,1.A.11.
        11 12 A 13,12.A.13.
        11 12 A 134,134.A.11.
        11 12 A 1345,1345.A.11.
        11 12,11..12.
        11 12 OR,11..12.OR
        11 12 OR 1,1..12.OR
        11 12 OR 13,11..13.OR
        11 12 OR 134,134..12.OR
        11 12 OR 13 14,13..14.OR
        11 12 OR 13 14 15,14..15.OR
        1 2 OR,1..02.OR
        1 OR 2,2..01.OR
        ,0...-Missing/Invalid Serial Number
        1,1...-Missing/Invalid Precedence
        2 4,4...
        2 0,2..00.
        2 00,2..00.
        2 000,0...
        56 A 0,56.A.00.
        11 12 ID 134 14,134..14.ID
        11 12 ID 134 14 A,14.A.12.ID
        11 12 ID 134 14 Z,14..12.ID
        11 A 12 Z,12.A..
        11 12 Z,12..11.
        11 12 ZZ,11..12.
        11 12 ZZZ,11..12.
        11 12 ZZZZ,11..12.
        0ID,0..00.ID
        0 ID,0..00.ID
        01 02,1..02.
        01 02 A,2.A.01.
        01 02 A 03,2.A.03.
        01 02 A 3,3.A.01.
        01 02 A 57 3,3.A.57.
        01 02 A 003,3.A.01.
        01 02 A 000,0.A.01.
        01,0..01.-Missing/Invalid Serial Number
        01 02,1..02.
        01 02 A,2.A.01.
        01 02 A 5,5.A.01.
        01 02 A 57,2.A.57.
        01 02 A 57 7,7.A.57.
        01 02 A 57 72,2.A.72.
        01 02 A 57 72 8,8.A.72.
        01 02 A 57 72 83,2.A.83.
        1,1...-Missing/Invalid Precedence
        1 2,2...
        1 2 3,3...
        1 2 3 ID,2..03.ID
        1 2 3 ID 4,4..03.ID
        1 2 3 ID 4 X,4..03.ID
        1 2 3 ID 4 XX,2..04.ID
        1 2 3 ID 4 XXX,2..04.ID
        1 2 3 ID 4 XXXX,4..03.ID
        1 2 3 ID 4 WWA,2..04.WWA
        10,0..10.-Missing/Invalid Serial Number
        10 20,10..20.
        10 20 30,20..30.
        10 20 30 X,30..20.
        10 20 30 X 40,30..40.
        10 20 30 X 40 50,30..50.
        10 20 30 X 40 50 A,50.A.40.
        10 20 30 X 40 50 60,30..60.
        10 20 30 X 40 50 60 A,60.A.50.
        11 22 33 ID 44 X,44..33.ID
        11 0 33 ID,0..33.ID
        11 0 33 ID X,0..33.ID
        11 0 33 ID A,0.A.33.ID
        1 111 OR 66,1..66.
        1 111 OR 66 A,66.A..
        10 20 111 OR,10..20.
        10 20 111 OR A,10.A.20.
        10 20 111 222 OR,111..20.
        10 20 111 222 OR ID,111..20.ID
        10 20 111 222 OR A ID,111.A.20.ID
        10 20 111 222 OR ID A,111.A.20.ID
        1 10 2,2..10.
        1 10 2 OR,1..02.OR
        1 10 2 OR 20,1..20.OR
        1 10 2 20,2..20.
        1 10 2 20 3,3..20.
        1 10 2 20 3 30,3..30.
        1 10 2 20 3 OR,2..03.OR
        1 10 2 20 3 OR 30,2..30.OR
        1 10 2 OR 20 3,3..20.OR
        1 10 2 OR 20 3 30,3..30.OR
        1 10 2 20 OR 3 30,3..30.OR
        1 10 2 20 3 OR 30,2..30.OR
        10 1 20 2 OR 30 3,3..30.OR
        OR 1 10 2 20 ID 3 30,3..30.ID
        10 1 20 2 A 30 3,3.A.30.
        OR 1 10 2 20 A 3 30,3.A.30.OR
        1 10 2 20 OR A 3 30,3.A.30.OR
        1 10 2 20 3 OR 30 A,30.A.03.OR
        A,0.A..-Missing/Invalid Serial Number
        A 10,0.A.10.
        A 10 20,10.A.20.
        A 10 B 20,10.B.20.
        A 10 20 B,20.B.10.
        ID,0...ID-Missing/Invalid Serial Number
        ID 10,0..10.ID
        ID 10 20,10..20.ID
        ID 10 A 20,10.A.20.ID
        ID 10 20 A,20.A.10.ID
        ,0...-Missing/Invalid Serial Number
        20 ID 10 A,10.A.20.ID
        20 ID 10 A,10.A.20.ID
        20 ID 10 A,10.A.20.ID
        12 111 OR,0..12.
        W7SST ID 10 A 20,10.A.20.ID.W7SST
        ID W7SST 10 A 20,10.A.20.ID.W7SST
        ID 10 W7SST A 20,10.A.20.ID.W7SST
        ID 10 A W7SST 20,10.A.20.ID.W7SST
        ID 10 A 20 W7SST,10.A.20.ID.W7SST
        W7SST OR 1 10 2 20 ID 3 30,3..30.ID.W7SST
        OR W7SST 1 10 2 20 ID 3 30,3..30.ID.W7SST
        OR 1 W7SST 10 2 20 ID 3 30,3..30.ID.W7SST
        OR 1 10 W7SST 2 20 ID 3 30,3..30.ID.W7SST
        OR 1 10 2 W7SST 20 ID 3 30,3..30.ID.W7SST
        OR 1 10 2 20 W7SST ID 3 30,3..30.ID.W7SST
        OR 1 10 2 20 ID W7SST 3 30,3..30.ID.W7SST
        OR 1 10 2 20 ID 3 W7SST 30,3..30.ID.W7SST
        OR 1 10 2 20 ID 3 30 W7SST,3..30.ID.W7SST
        """.split(separator: "\n").map(String.init))
    func exchanges(_ line: String) {
        let comma = line.lastIndex(of: ",")!
        let expected = line[line.index(after: comma)...]
            .replacingOccurrences(of: "Missing/Invalid Serial Number", with: "Missing or invalid number")
            .replacingOccurrences(of: "Missing/Invalid P", with: "Missing or invalid p")
            .replacingOccurrences(of: "Missing/Invalid C", with: "Missing or invalid c")
            .replacingOccurrences(of: "Missing/Invalid S", with: "Missing or invalid s")
        let exchange = SweepstakesExchange(String(line[..<comma]))
        var result = "\(exchange.number ?? 0).\(exchange.precedence ?? "").\(exchange.check ?? "").\(exchange.section ?? "")"
        if let call = exchange.call { result += "." + call }
        if let problem = exchange.problem {
            #expect("\(result)-\(problem)".contains(expected))
        } else {
            #expect(result == expected)
        }
    }

    private static let sent = ExchangeFormat(first: .numberAndPrecedence, second: .checkAndSection)

    @Test(arguments: ["A 72 OR", "123 A 72 OR", "22A 72OR", "22 A 72OR", "# A 72 OR", "#A 72 OR"])
    func goodExchangesToSend(_ text: String) { #expect(SentExchange(text, format: Self.sent) != nil) }

    @Test(arguments: ["A 72 OR EX", "A B 72 OR", "123 A 72 OR EX", "123 A 72 OR WWA", "123 A 72 OR 56", "123 A B 72 OR", "A B 72 OR", "A B 72 OR ID", "OR", "72 OR", "A", "A OR", "123 A OR", "123 A", "A 72", "123 A 72", "NN A 123 OR", "C 1 OR", "123 C 123 OR", "123 xxA 123 OR", "A 1 OR", "A 1 OR", "A 123 OR", "A 2024 OR", "A 72 OR1", "123 A 72 1OR", "A 72 222", "123 A 72 222", "A 72 XYZZY"])
    func badExchangesToSend(_ text: String) { #expect(SentExchange(text, format: Self.sent) == nil) }

    @Test func theSpaceBeforeThePrecedenceIsKept() {
        #expect(SentExchange("123A 72 OR", format: Self.sent) == SentExchange(first: "A", second: "72 OR", serial: 123))
        #expect(SentExchange("# A 72OR", format: Self.sent) == SentExchange(first: " A", second: "72 OR", serial: nil))
        #expect(SentExchange("A 72 OR", format: Self.sent) == SentExchange(first: " A", second: "72 OR", serial: nil))
    }

    @Test(arguments: [("EMA", "MA"), ("NNY", "NY"), ("SNJ", "NJ"), ("EPA", "PA"), ("WCF", "FL"), ("WTX", "TX"), ("EWA", "WA"),
                      ("SCV", "CA"), ("GH", "ON"), ("CO", "CO"), ("BC", "BC"), ("XYZ", "XYZ"), ("", "")])
    func sectionsHaveStates(_ section: String, _ state: String) {
        var count = 0
        #expect(Section.state(section, call: "W1AW", mdcCount: &count) == state)
        #expect(count == 0)
    }

    @Test func someSectionsAreShared() {
        #expect(Section.all.count == 85)
        var count = 0
        #expect((0..<3).map { _ in Section.state("MDC", call: "W3AA", mdcCount: &count) } == ["MD", "DC", "MD"])
        #expect(["VO1AA", "VO2AA", "VE8AA", "VY0AA", "VY1AA"].map { call in
            Section.state(call.hasPrefix("VO") ? "NL" : "TER", call: call, mdcCount: &count)
        } == ["NF", "LB", "NT", "NU", "YT"])
    }
}
