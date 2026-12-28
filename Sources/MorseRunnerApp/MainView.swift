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
        let contest = model.logContest
        ScrollViewReader { proxy in
            Table(model.log.contacts) {
                TableColumn("Time") { Text(clockText(Int($0.time))).foregroundStyle(.secondary) }
                    .width(min: 62, ideal: 66, max: 80)
                TableColumn("Call") { mark($0.call, $0.callIsWrong || $0.isNotInLog) }
                    .width(min: 90, ideal: 110)
                TableColumn(contest.exchange1Title) { mark($0.exchange1, $0.exchange1IsWrong) }
                    .width(min: 44, ideal: contest.sendsReport ? 50 : contest == .fieldDay ? 60 : 90)
                TableColumn(exchange2Title(contest)) { mark($0.exchange2, $0.exchange2IsWrong) }
                    .width(min: 50, ideal: 70)
                TableColumn("Corrections") { Text($0.corrections).foregroundStyle(.red) }
                    .width(min: 90, ideal: 130)
                TableColumn("Pts") { Text("\($0.points)").foregroundStyle(.secondary) }
                    .width(min: 28, ideal: 32, max: 50)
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

    private func exchange2Title(_ contest: ContestKind) -> String {
        switch contest {
        case .sst: return "State"
        case .sweepstakes: return "CK Sect"
        default:
            var settings = model.settings
            settings.contest = contest
            return model.session.exchange2Title(settings)
        }
    }

    private var emptyText: String {
        // In these the callers come by themselves.
        let needsNoCQ = model.settings.runMode == .single || model.settings.isHST
        if !model.isRunning { return needsNoCQ ? "Press Run, then type the call you hear." : "Press Run, then Enter to call CQ." }
        return needsNoCQ ? "Type the call you hear, then press Enter."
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
        let contest = model.settings.contest
        VStack(spacing: 12) {
            HStack(alignment: .bottom, spacing: 10) {
                field(.call, "Call").frame(minWidth: 170)
                if contest.hasOneField {
                    field(.exchange2, model.session.exchange2Title(model.settings), summary: model.exchangeSummary).frame(width: 300)
                } else {
                    field(.exchange1, contest.exchange1Title)
                        .frame(width: contest.sendsReport || contest == .fieldDay ? 74 : 150)
                    field(.exchange2, model.session.exchange2Title(model.settings)).frame(width: 120)
                }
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
                RITBar(rit: model.rit, bandwidth: model.settings.applied.bandwidth)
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

    private func field(_ field: EntryField, _ title: String, summary: String = "") -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(summary).monospaced().help("The exchange as it will be logged")
            }
            .font(.caption).lineLimit(1)
            EntryFieldView(field: field, label: title).frame(height: 32)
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
                                if mode != .competition || model.settings.contest.hasCompetition {
                                    Text(mode.name(in: model.settings.contest)).tag(mode)
                                }
                            }
                        }
                    }
                    row("My call") { capitals("Callsign", $model.settings.call) }
                    row("Exchange") {
                        capitals("Exchange", $model.exchange)
                            .help("Your \(model.session.exchangeHelp(model.settings))")
                            .disabled(model.settings.isHST)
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
                        row("Bandwidth") {
                            choice("Bandwidth", applied(\.bandwidth), RunnerSettings.bandwidths).disabled(model.settings.isHST)
                        }
                        row("Sidetone") {
                            Slider(value: $model.settings.monitorLevel, in: -60...0) { Text("Sidetone") }.labelsHidden()
                        }
                    }
                    Toggle("QSK", isOn: $model.settings.qsk).help("Hear the band between your own dits and dahs")
                }

                section("Band") {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                        GridRow {
                            condition("QRN", \.qrn, "Static crashes")
                            condition("QRM", \.qrm, "Other stations on your frequency")
                            condition("QSB", \.qsb, "Fading")
                        }
                        GridRow {
                            condition("Flutter", \.flutter, "Auroral flutter on some callers")
                            condition("LIDs", \.lids, "Callers who make mistakes")
                        }
                    }
                    .disabled(isCompetition)
                    Grid(alignment: .leadingFirstTextBaseline) {
                        row("Activity") { number(applied(\.activity), 1...9, step: 1) }
                            .help("How many stations answer a CQ, on average")
                    }
                    .disabled(model.settings.runMode == .single || model.settings.isHST)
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

    /// A competition fixes some of the settings; this shows what is being used.
    private func applied<Value>(_ path: WritableKeyPath<RunnerSettings, Value>) -> Binding<Value> {
        Binding { model.settings.applied[keyPath: path] } set: { model.settings[keyPath: path] = $0 }
    }

    /// Only the WPX and the HST have a competition.
    private var contest: Binding<ContestKind> {
        Binding {
            model.settings.contest
        } set: { new in
            var settings = model.settings
            settings.contest = new
            if !new.hasCompetition && settings.runMode == .competition { settings.runMode = .pileUp }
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

    private func condition(_ title: String, _ path: WritableKeyPath<RunnerSettings, Bool>, _ help: String) -> some View {
        Toggle(title, isOn: applied(path)).help(help)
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
            if model.logContest.hasMultipliers {
                line("Points", raw.points, verified.points)
                line("Multipliers", raw.multipliers, verified.multipliers)
            }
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
        // The one just finished, or the one chosen.
        let isHST = (model.latestScore?.contest ?? model.settings.contest) == .hst
        let name = isHST ? "HST" : "WPX"
        let scores = model.scores.filter { $0.isHST == isHST }
        VStack(alignment: .leading, spacing: 14) {
            if let score = model.latestScore {
                Text("\(score.score.formatted()) points").font(.largeTitle).fontWeight(.semibold)
                Text("\(score.contacts) \(score.contacts == 1 ? "contact" : "contacts") in \(score.minutes) min: \(score.correct ?? score.points) correct\(isHST ? "" : ", \(score.multipliers) prefixes").")
                    .foregroundStyle(.secondary)
            }
            Text("Best \(name) competition scores").font(.headline)
            if scores.isEmpty {
                Text("Finish \(isHST ? "an HST" : "a WPX") Competition and its score will be kept here.").foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 5) {
                    ForEach(scores.prefix(10)) { score in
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
