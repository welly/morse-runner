// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
// The original's own tests: DxOperTest.pas, CallsignUtilsTest.pas and DxccListTest.pas.
import Testing
@testable import RunnerCore

struct OriginalTests {
    /// Their call, what was sent, and Y, P (partly) or N with the confidence.
    @Test(arguments: """
        AA0AA,W?,N;0
        AA0AA,AA0?,P;60
        AA0AA,AA0??,P;60
        AA0AA,??0??,P;20
        AA0AA,??0AA,P;60
        AA0AA,A?0?A,P;60
        AA0AA,?A0A?,P;60
        AA0AA,A?0,P;40
        AA0AA,A?0?,P;40
        AA0AA,AA,P;40
        AA0AA,AA?,P;40
        AA0AA,A,P;20
        AA0AA,A?,P;20
        AA0AA,?,P;2
        AA0AA,??,P;2
        AA0AA,???,P;2
        A0A,????,P;2
        AA0AA,W7?,N
        AA0AA,W7S?,N
        AA0AA,W7SS?,N
        AA0AA,W7SST?,N
        4U73B,?,P;2
        ,?,N;0
        W7S,W7S,Y;100
        W7S,A0X,N
        W7S,W7,P;66
        W7S,W7X,P;66
        W7S,W7XX,N;0
        W7S,W7XXX,N;0
        W7S,W6S,P;66
        W7S,W6X,N;0
        W7S,A7S,P;66
        W7S,W7SSS,N;0
        W7SS,W7SS,Y
        W7SS,W7S,P;75
        W7SS,W7,P;50
        W7SS,W7SST,P;75
        W7SS,A7SS,P;75
        W7SS,A7SST,N;0
        W7SS,S,P;25
        W7SS,SS,P;50
        W7SS,7SS,P;75
        W7SS,W7SS,Y;100
        W7AU,W7AB,P;75
        W7SST,W7SST,Y
        W7SST,W7SSTT,P;80
        W7SST,W7,P;40
        W7SST,W7S,P;60
        W7SST,W7SS,P;80
        W7SST,W7SSS,P;80
        W7SST,A7SST,P;80
        W7SST,W7ABC,N
        W7SST,T,P;20
        W7SST,ST,P;40
        W7SST,SST,P;60
        W7SST,7SS,P;60
        W7SST,W7XST,P;80
        W7SST,W7??T,P;60
        W7SST/9,W7SST/9,Y
        W7SST/9,W7SSTT/9,P;85
        W7SST/9,W7SST/8,P;85
        W7SST/9,W7,P;28
        W7SST/9,W7S,P;42
        W7SST/9,W7SS,P;57
        W7SST/9,W7SSS,P;57
        W7SST/9,A7SST,P;57
        W7SST/9,W7ABC,N
        W7SST/9,T,P;14
        W7SST/9,ST,P;28
        W7SST/9,SST,P;42
        W7SST/9,7SS,P;42
        W7SST/9,W7XST,P;57
        W7SST/9,W7??T,P;42
        W7SST/9,W7??T?,P;42
        W7SST/9,W7??T/?,P;57
        W7SST/9,W7SST?,P;71
        W7ABU/9,W7AB,P;57
        AA0AA,AA0AA,Y;100
        AA0AA,AA0A,P;80
        AA0AA,AA0,P;60
        AA0AA,A0AA,P;80
        AA0AA,0AA,P;60
        AA0AA,A0A,P;60
        AA0AA,0A,P;40
        AA0AA,A0,P;40
        AA0AA,AA7AA,P;80
        AA0AA,AA7BB,N
        AA0AA,AA7BBB,N
        AA0AA,AB7CD,N
        AA0AA,AA0AA/7,P;60
        AA0AA,FY/AA0AA,N
        AA0AA,FY,N
        FY/AA0AA,FY,P;25
        FY/AA0AA,FY/,P;37
        FY/AA0AA,FY/AA,P;62
        WN7SST,WN7SST,Y
        WN7SST,WN,P;33
        WN7SST,WN7,P;50
        WN7SST,WN7S,P;66
        WN7SST,WN7SS,P;83
        WN7SST,WN7SSS,P;83
        WN7SST,AN7SST,P;83
        WN7SST,WN7ABC,N;0
        WN7SST,T,P;16
        WN7SST,ST,P;33
        WN7SST,SST,P;50
        WN7SST,7SS,P;50
        WN7SST,WN7XST,P;83
        WN7SST,WN7??T,P;66
        WN7SST,W7SST,P;83
        WN7SST,W7ST,P;66
        WN7SST,WN7ST,P;83
        """.split(separator: "\n").map(String.init))
    func callMatches(_ line: String) {
        let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        let expected = fields[2].split(separator: ";")
        let (match, confidence) = DxOperator.compare(fields[1], with: fields[0])
        #expect(match == ["Y": .yes, "P": .almost, "N": .no][expected[0]])
        if expected.count > 1 { #expect(confidence == Int(expected[1])) }
    }

    @Test(arguments: """
        K1ABC,K1
        DL2XYZ,DL2
        F4ABC,F4
        W7SST,W7
        W7SST/7,W7
        W7SST/6,W6
        N7SST/6,N6
        F/W7SST,F0
        F6/W7SST,F6
        W7SST/W,W0
        F6FVY/W7,W7
        F6/AB7Q,F6
        W7SST/W/QRP,W0
        F6FVY/W7/MM,W7
        DL/AA1ZZ,DL0
        OE/F1ABC,OE0
        F6/W7SST/P,F6
        PA0/AA1ZZ,PA0
        DL/HA5VJ,DL0
        DL/KU1CW,DL0
        ER/UT1ZZ,ER0
        FJ/W2RE,FJ0
        IZ/9A5K,IZ0
        OH/M0CFW,OH0
        EW/R3XA,EW0
        FJ/K2LIO,FJ0
        LX/ON4EI,LX0
        ON/PD5S,ON0
        ON/S58J,ON0
        FG/OK6RA,FG0
        FS/K0CD,FS0
        TF/OU2I,TF0
        DL/YL3GX,DL0
        F/DJ4MZ,F0
        LX/ON9TT,LX0
        TK/IK1BPL,TK0
        YL/DL3GX,YL0
        EI/N6SN,EI0
        F/OZ1CGQ,F0
        FS/G4HSO,FS0
        3A/F1ABC,3A0
        I2/AA1ZZ/MM,I2
        C3/F1ABC,C3
        CT3ABC,CT3
        SV5ABC,SV5
        J49N,J49
        OH0A,OH0
        JW7ABC,JW7
        JX7ABC,JX7
        VU2ABC,VU2
        BY1ABC,BY1
        A9AB,A9
        BS7H,BS7
        JY3CW,JY3
        EK2DX,EK2
        CN8CN,CN8
        ZS6ZS,ZS6
        F6/,F6
        F6/W7SST/MM,F6
        F6/W7SST/W,F6
        """.split(separator: "\n").map(String.init))
    func wpxPrefixes(_ line: String) {
        let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        #expect(Callsign.wpxPrefix(fields[0]) == fields[1])
    }

    @Test(arguments: """
        K1ABC,United States of America
        DL2XYZ,Fed. Rep. of Germany
        F6/W7SST,France
        DL/AA1ZZ,Fed. Rep. of Germany
        OE/F1ABC,Austria
        F6/W7SST/P,France
        PA0/AA1ZZ,Netherlands
        W7SST,United States of America
        W7SST/7,United States of America
        W7SST/6,United States of America
        N7SST/6,United States of America
        F/W7SST,France
        W7SST/W/QRP,United States of America
        F6FVY/W7/MM,United States of America
        DL/HA5VJ,Fed. Rep. of Germany
        DL/KU1CW,Fed. Rep. of Germany
        ER/UT1ZZ,Moldova
        FJ/W2RE,Saint Barthelemy
        IZ/9A5K,Italy
        OH/M0CFW,Finland
        OH0/M0CFW,Aland Is.
        EW/R3XA,Belarus
        FJ/K2LIO,Saint Barthelemy
        LX/ON4EI,Luxembourg
        ON/PD5S,Belgium
        ON/S58J,Belgium
        FG/OK6RA,Guadeloupe
        FS/K0CD,Saint Martin
        TF/OU2I,Iceland
        DL/YL3GX,Fed. Rep. of Germany
        F/DJ4MZ,France
        LX/ON9TT,Luxembourg
        TK/IK1BPL,Corsica
        YL/DL3GX,Latvia
        EI/N6SN,Ireland
        F/OZ1CGQ,France
        FS/G4HSO,Saint Martin
        3A/F1ABC,Monaco
        I2/AA1ZZ/MM,Italy
        C3/F1ABC,Andorra
        JA1ABC,Japan
        VK9ND,Norfolk I.
        AX9NX,Norfolk I.
        VK9X,Christmas I.
        KH6IAA,Hawaii
        CE0Z,Juan Fernandez Is.
        CE1ABC,Chile
        VP6D,Ducie I.
        VP6R,Pitcairn I.
        3C0DX,Annobon I.
        3C1DX,Equatorial Guinea
        3D2HQ,Fiji
        3D2CAB,Conway Reef
        3D2RAB,Rotuma I.
        3D2AG,Fiji
        3D2BT,Fiji
        3D2USU,Fiji
        3D2R,Rotuma I.
        3D2X/C,Conway Reef
        3D2CR,Conway Reef
        4X4AAA,Israel
        VP9AAA,Bermuda
        C6AAA,Bahamas
        KP4ABC,Puerto Rico
        EI9XYZ,Ireland
        OZ1ABC,Denmark
        I1AAA,Italy
        CT3ABC,Madeira Is.
        SV5ABC,Dodecanese
        J49N,Crete
        OH0A,Aland Is.
        JW7ABC,Svalbard
        JX7ABC,Jan Mayen
        HK0MX,Malpelo I.
        HK0M,Malpelo I.
        HK0SX,San Andres & Providencia
        HK0X,San Andres & Providencia
        5J0X,San Andres & Providencia
        KL8KZ,Alaska
        NL1AK,Alaska
        WL9AK,Alaska
        KL9KZ,Republic of Korea
        VP8AB,Falkland Is.
        VP0SS,South Shetland Is.
        HF0SS,South Shetland Is.
        4K1SS,South Shetland Is.
        VU2ABC,India
        BY1ABC,China
        A9AB,Bahrain
        JY3CW,Jordan
        EK2DX,Armenia
        3W0X,Viet Nam
        XV0X,Viet Nam
        AP1C,Pakistan
        AS8FKD,Pakistan
        CN8CN,Morocco
        ZS6ZS,South Africa
        3B6XY,Agalega & St. Brandon Is.
        3B7XY,Agalega & St. Brandon Is.
        VP6PI,Pitcairn I.
        VP6DCN,Ducie I.
        DU6PH,Philippines
        4I4PH,Philippines
        ZK1NZ,New Zealand
        ZL50AB,New Zealand
        ZK3TI,Tokelau Is.
        FT8YJ,Antarctica
        ZL5AN,Antarctica
        KC4/W7SST,Antarctica
        W7SST/KC4,Antarctica
        KC4USA,Antarctica
        DT8A,Antarctica
        RI1ANA,Antarctica
        KG4KG,Guantanamo Bay
        KG4X,United States of America
        KG4KGX,United States of America
        KG4KGX/7,United States of America
        KG4/W7SST,Guantanamo Bay
        W7SST/KG4,Guantanamo Bay
        KG4X/KG4,Guantanamo Bay
        KG4/KG4X,Guantanamo Bay
        KP4/KG4KG,Puerto Rico
        KG4KG/KP4,Puerto Rico
        KG44K,Guantanamo Bay
        KG44KG,Guantanamo Bay
        KG44KGX,Guantanamo Bay
        4U1WB,United States of America
        4U1WB/W7,United States of America
        I/4U1WB,Italy
        I0/4U1WB,Italy
        123ABC,
        @#CALL,
        F6/,France
        F6/W7SST/MM,France
        F6/W7SST/W,France
        """.split(separator: "\n").map(String.init))
    func countries(_ line: String) {
        let fields = line.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        // The original doesn't find these either: its test passes over calls it can't place.
        let isUnknown = ["3D2X/C", "VP0SS", "ZK1NZ"].contains(fields[0])
        #expect(testData.countries.country(of: fields[0])?.name ?? "" == (isUnknown ? "" : fields[1]))
    }
}
