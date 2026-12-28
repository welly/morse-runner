// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import RunnerCore

// runnersim [contest] [pileup|single|competition] [minutes] [seed] [file.wav] [call]
// The contest is wpx, or one of the names in ContestKind, such as sweepstakes.
let arguments = Array(CommandLine.arguments.dropFirst())
func argument(_ index: Int, _ standard: String) -> String { arguments.indices.contains(index) ? arguments[index] : standard }
func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

var settings = RunnerSettings()
let name = argument(0, "wpx").lowercased()
guard let contest = name == "wpx" ? .cqWpx : ContestKind.allCases.first(where: { $0.rawValue.lowercased() == name }),
      let mode = ["pileup": RunMode.pileUp, "single": .single, "competition": .competition][argument(1, "pileup")],
      let minutes = Int(argument(2, "5")), minutes > 0, let seed = UInt64(argument(3, "1"))
else { fail("usage: runnersim [\(ContestKind.allCases.map(\.rawValue).joined(separator: "|"))] [pileup|single|competition] [minutes] [seed] [file.wav] [call]") }
settings.contest = contest
settings.call = argument(5, settings.call)
settings.runMode = mode
settings.duration = minutes
settings.competitionDuration = minutes
settings.wpm = contest == .sst ? 20 : 30
settings.qsb = true
settings.qrn = true

let data = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/Data").standardizedFileURL
let session = Session(data: ContestData(folder: data))
let robot = AutomaticOperator(session: session, mistakes: 0.05, seed: seed)
do {
    try session.start(settings, recordingTo: !argument(4, "").isEmpty ? URL(fileURLWithPath: arguments[4]) : nil, seed: seed)
} catch { fail(error.localizedDescription) }

let began = Date()
while session.nextBlock() != nil { robot.tick() }
let result = session.snapshot
for contact in result.log.contacts {
    let time = String(format: "%02d:%02d", Int(contact.time) / 60, Int(contact.time) % 60)
    print([time, contact.call, contact.exchange1, contact.exchange2, contact.speed, contact.corrections].joined(separator: "\t"))
}
print("Raw \(result.log.raw.points) × \(result.log.raw.multipliers) = \(result.log.raw.total)")
print("Verified \(result.log.verified.points) × \(result.log.verified.multipliers) = \(result.log.verified.total)")
print(String(format: "%.0f s of contest in %.1f s", result.seconds, Date().timeIntervalSince(began)))
if !result.message.isEmpty { print(result.message) }
