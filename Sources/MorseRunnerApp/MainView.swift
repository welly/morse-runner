// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import Charts
import RunnerCore
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                LogTable()
                Divider()
                EntryPanel()
            }
            .frame(minWidth: 520)
            Divider()
            SidePanel().frame(width: 268)
        }
        .sheet(isPresented: $model.showsScores) { ScoresView() }
    }
}

// MARK: Log

private struct LogTable: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let contest = model.shownContest
        ScrollViewReader { proxy in
            Table(model.log.contacts) {
                TableColumn("Time") { Text(clockText(Int($0.time))).foregroundStyle(.secondary) }
                    .width(min: 62, ideal: 66, max: 80)
                TableColumn("Call") { mark($0.call, $0.callIsWrong || $0.isNotInLog) }
                    .width(min: 90, ideal: 110)
                TableColumn(contest.exchange1Title) { mark($0.exchange1, $0.exchange1IsWrong) }
                    .width(min: 44, ideal: contest == .cqWpx ? 50 : 90)
                TableColumn(contest == .sst ? "State" : contest.exchange2Title) { mark($0.exchange2, $0.exchange2IsWrong) }
                    .width(min: 50, ideal: 70)
                TableColumn("Corrections") { Text($0.corrections).foregroundStyle(.red) }
                    .width(min: 90, ideal: 130)
                TableColumn("WPM") { Text($0.speed).foregroundStyle(.secondary) }
                    .width(min: 40, ideal: 50, max: 70)
            }
            .monospaced()
            .overlay {
                if model.log.contacts.isEmpty {
                    ContentUnavailableView(
                        model.isRunning ? "No contacts yet" : "Ready for \(model.settings.contest.name)",
                        systemImage: "antenna.radiowaves.left.and.right",
                        description: Text(emptyText))
                }
            }
            .onChange(of: model.log.contacts.count) { _, count in
                if count > 0 { proxy.scrollTo(count, anchor: .bottom) }
            }
        }
    }

    private var emptyText: String {
        if !model.isRunning { return "Press Run, then Enter to call CQ." }
        return model.settings.runMode == .single ? "Type the call you hear, then press Enter."
            : "Press Enter to call CQ. Type a call you hear, then press Enter again."
    }

    private func mark(_ text: String, _ isWrong: Bool) -> some View {
        Text(text).foregroundStyle(isWrong ? Color.red : .primary)
    }
}

func clockText(_ seconds: Int) -> String {
    String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
}

// MARK: Entry

private struct EntryPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // The fields follow the contest chosen, even between runs.
        let contest = model.isRunning ? model.shownContest : model.settings.contest
        VStack(spacing: 12) {
            HStack(alignment: .bottom, spacing: 10) {
                field(.call, "Call", contest).frame(minWidth: 170)
                field(.exchange1, contest.exchange1Title, contest)
                    .frame(width: contest == .cqWpx ? 74 : 150)
                field(.exchange2, contest.exchange2Title, contest).frame(width: 120)
            }
            HStack(spacing: 6) {
                ForEach(1...8, id: \.self) { number in
                    let key = MessageKey(rawValue: number)!
                    Button { model.press(key) } label: {
                        VStack(spacing: 1) {
                            Text("F\(number)").font(.caption2).foregroundStyle(.secondary)
                            Text(key.title).font(.callout)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                    }
                    .focusable(false)
                    .help("F\(number) or ⌘\(number)")
                    .accessibilityLabel("Send \(key.title)")
                }
            }
            .disabled(!model.isRunning)
            HStack(spacing: 10) {
                RITBar(rit: model.rit, bandwidth: model.settings.bandwidth)
                    .onTapGesture { model.changeRIT(by: 0) }
                    .frame(width: 190, height: 18)
                Text("RIT \(model.rit > 0 ? "+" : "")\(model.rit) Hz")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 84, alignment: .leading)
                Spacer(minLength: 0)
                Text(status).font(.callout).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(model.messageIsError ? Color.red : .secondary)
                    .help(status)
            }
        }
        .padding(14)
        .background(.bar)
    }

    private var status: String { model.message.isEmpty ? model.stationInfo : model.message }

    private func field(_ field: EntryField, _ title: String, _ contest: ContestKind) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            EntryFieldView(field: field, contest: contest, label: title).frame(height: 32)
        }
    }
}

/// Where the receiver is tuned, and how much it hears.
private struct RITBar: View {
    let rit: Int
    let bandwidth: Int

    var body: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / CGFloat(2 * RunnerSettings.ritLimit + 600)
            ZStack {
                Capsule().fill(.quaternary)
                Rectangle().fill(.secondary).frame(width: 1)
                Capsule().fill(.tint.opacity(0.55))
                    .frame(width: CGFloat(bandwidth) * scale)
                    .offset(x: CGFloat(rit) * scale)
            }
        }
        .help("Up and Down change the RIT; click to reset it")
        .accessibilityElement()
        .accessibilityLabel("RIT")
        .accessibilityValue("\(rit) hertz")
    }
}

// MARK: Settings at the side

private struct SidePanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let isCompetition = model.settings.runMode == .competition
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 8) {
                    HStack {
                        Text(clockText(model.clock)).font(.system(.title, design: .monospaced)).fontWeight(.medium)
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("\(model.rate) QSO/h")
                            Text(model.callers == 1 ? "1 caller" : "\(model.callers) callers")
                                .opacity(model.isRunning && !isCompetition ? 1 : 0)
                        }
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Button { model.toggleRun() } label: {
                        Label(model.isRunning ? "Stop" : "Run", systemImage: model.isRunning ? "stop.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .tint(model.isRunning ? .red : .accentColor)
                    .focusable(false)
                }

                Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 7) {
                    row("Contest") {
                        Picker("Contest", selection: contest) { ForEach(ContestKind.allCases) { Text($0.name).tag($0) } }
                    }
                    row("Mode") {
                        Picker("Mode", selection: $model.settings.runMode) {
                            ForEach(RunMode.allCases, id: \.self) { mode in
                                if mode != .competition || model.settings.contest == .cqWpx { Text(mode.name).tag(mode) }
                            }
                        }
                    }
                    row("My call") { capitals("Callsign", $model.settings.call) }
                    row("Exchange") {
                        capitals("Exchange", $model.settings.exchange)
                            .help("Your \(model.settings.contest.exchangeHelp)")
                    }
                    row("Minutes") {
                        number(isCompetition ? $model.settings.competitionDuration : $model.settings.duration, 1...240, step: 5)
                    }
                }
                .disabled(model.isRunning)

                section("Station") {
                    Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 7) {
                        row("Speed") { number($model.settings.wpm, RunnerSettings.speeds, step: 1, unit: "WPM") }
                        row("Pitch") { choice("Pitch", $model.settings.pitch, RunnerSettings.pitches) }
                        row("Bandwidth") { choice("Bandwidth", $model.settings.bandwidth, RunnerSettings.bandwidths) }
                        row("Sidetone") {
                            Slider(value: $model.settings.monitorLevel, in: -60...0) { Text("Sidetone") }.labelsHidden()
                        }
                    }
                    Toggle("QSK", isOn: $model.settings.qsk).help("Hear the band between your own dits and dahs")
                }

                section("Band") {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                        GridRow {
                            condition("QRN", $model.settings.qrn, "Static crashes")
                            condition("QRM", $model.settings.qrm, "Other stations on your frequency")
                            condition("QSB", $model.settings.qsb, "Fading")
                        }
                        GridRow {
                            condition("Flutter", $model.settings.flutter, "Auroral flutter on some callers")
                            condition("LIDs", $model.settings.lids, "Callers who make mistakes")
                        }
                    }
                    .disabled(isCompetition)
                    Grid(alignment: .leadingFirstTextBaseline) {
                        row("Activity") { number($model.settings.activity, 1...9, step: 1) }
                            .help("How many stations answer a CQ, on average")
                    }
                    .disabled(model.settings.runMode == .single)
                }

                section("Score") {
                    ScoreGrid()
                    RateChart(bins: model.log.histogram(minutes: model.duration))
                }
            }
            .controlSize(.small)
            .padding(14)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// Only the WPX has a competition.
    private var contest: Binding<ContestKind> {
        Binding {
            model.settings.contest
        } set: { new in
            var settings = model.settings
            settings.contest = new
            if new != .cqWpx && settings.runMode == .competition { settings.runMode = .pileUp }
            model.settings = settings
            model.press(.wipe)
        }
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text(title).font(.headline)
            content()
        }
    }

    private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary).gridColumnAlignment(.leading)
            content().labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func capitals(_ title: String, _ value: Binding<String>) -> some View {
        TextField(title, text: Binding { value.wrappedValue } set: { value.wrappedValue = $0.uppercased() })
            .textFieldStyle(.roundedBorder).monospaced().autocorrectionDisabled()
    }

    private func number(_ value: Binding<Int>, _ range: ClosedRange<Int>, step: Int, unit: String = "") -> some View {
        let limited = Binding { value.wrappedValue } set: { value.wrappedValue = min(range.upperBound, max(range.lowerBound, $0)) }
        return HStack(spacing: 4) {
            TextField("", value: limited, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 48)
            Stepper("", value: limited, in: range, step: step)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func choice(_ title: String, _ value: Binding<Int>, _ choices: [Int]) -> some View {
        Picker(title, selection: value) { ForEach(choices, id: \.self) { Text("\($0) Hz").tag($0) } }
    }

    private func condition(_ title: String, _ value: Binding<Bool>, _ help: String) -> some View {
        // A competition has them all.
        let isOn = Binding { value.wrappedValue || model.settings.runMode == .competition } set: { value.wrappedValue = $0 }
        return Toggle(title, isOn: isOn).help(help)
    }
}

private struct ScoreGrid: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let raw = model.log.raw, verified = model.log.verified
        Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 3) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                Text("Raw")
                Text("Verified")
            }
            .font(.caption).foregroundStyle(.secondary)
            line("Points", raw.points, verified.points)
            line("Multipliers", raw.multipliers, verified.multipliers)
            line("Score", raw.total, verified.total).fontWeight(.semibold)
        }
        .monospacedDigit()
    }

    private func line(_ title: String, _ raw: Int, _ verified: Int) -> some View {
        GridRow {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(raw.formatted())
            Text(verified.formatted())
        }
    }
}

/// Contacts in each five minutes.
private struct RateChart: View {
    let bins: [Int]

    var body: some View {
        Chart(Array(bins.enumerated()), id: \.offset) { index, count in
            RectangleMark(xStart: .value("From", Double(index) * 5 + 0.4), xEnd: .value("To", Double(index) * 5 + 4.6),
                          yStart: .value("None", 0), yEnd: .value("Contacts", count))
        }
        .chartXScale(domain: 0...max(5, bins.count * 5))
        .chartYScale(domain: 0...max(5, bins.max() ?? 0))
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 2)) }
        .frame(height: 74)
        .accessibilityLabel("Contacts in each five minutes")
    }
}

// MARK: Scores

struct ScoresView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let score = model.latestScore {
                Text("\(score.score.formatted()) points").font(.largeTitle).fontWeight(.semibold)
                Text("\(score.contacts) contacts in \(score.minutes) min: \(score.points) correct, \(score.multipliers) prefixes.")
                    .foregroundStyle(.secondary)
            }
            Text("Best WPX competition scores").font(.headline)
            if model.scores.isEmpty {
                Text("Finish a WPX Competition and its score will be kept here.").foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 5) {
                    ForEach(model.scores.prefix(10)) { score in
                        GridRow {
                            Text(score.score.formatted()).gridColumnAlignment(.trailing)
                            Text(score.call)
                            Text("\(score.minutes) min").gridColumnAlignment(.trailing)
                            Text(score.date.formatted(Date.ISO8601FormatStyle().year().month().day()))
                        }
                        .fontWeight(score.id == model.latestScore?.id ? .bold : .regular)
                    }
                }
                .monospacedDigit()
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onDisappear { model.latestScore = nil }
    }
}
