// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import AppKit
import Observation
import RunnerCore

/// A finished competition, in the WPX or the HST.
struct ScoreRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    /// The first version kept only the WPX.
    var contest: ContestKind?
    let date: Date
    let call: String
    let minutes: Int
    let contacts: Int
    let points: Int
    let multipliers: Int
    /// Contacts without a mistake.
    var correct: Int?
    var isHST: Bool { contest == .hst }
    var score: Int { isHST ? points : points * multipliers }
}

@MainActor @Observable
final class AppModel {
    var settings: RunnerSettings {
        didSet {
            guard settings != oldValue else { return }
            save()
            session.update(settings)
        }
    }

    // What the run looks like. Kept apart, so that the clock doesn't redraw the log.
    private(set) var isRunning = false
    private(set) var shownContest = ContestKind.cqWpx
    private(set) var clock = 0
    private(set) var callers = 0
    private(set) var rate = 0
    private(set) var rit = 0
    private(set) var log = ContestLog()
    private(set) var duration = 30
    private(set) var stationInfo = ""
    private(set) var exchangeSummary = ""
    private(set) var message = ""
    private(set) var messageIsError = false

    private(set) var scores: [ScoreRecord] = []
    /// The competition just finished, shown with the best scores.
    var latestScore: ScoreRecord?
    var showsScores = false

    @ObservationIgnored let session: Session
    @ObservationIgnored private var sound: SoundOutput!
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var fields: [EntryField: NSTextField] = [:]
    @ObservationIgnored private var entryRevision = 0
    @ObservationIgnored private var completedRuns = 0

    private static let settingsKey = "settings", scoresKey = "scores"

    init() {
        let defaults = UserDefaults.standard
        let saved = defaults.data(forKey: Self.settingsKey).flatMap(RunnerSettings.decode) ?? RunnerSettings()
        settings = saved
        scores = defaults.data(forKey: Self.scoresKey).flatMap { try? JSONDecoder().decode([ScoreRecord].self, from: $0) } ?? []
        session = Session(data: ContestData(folder: Self.dataFolder))
        session.update(saved)
        shownContest = saved.contest
        duration = saved.duration
        sound = SoundOutput(session: session) { [weak self] problem in
            Task { @MainActor in
                self?.stop()
                self?.message = problem
                self?.messageIsError = true
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handle(event) } ? nil : event
        }
    }

    /// In the app; or in the source folder, for `swift run`.
    private static var dataFolder: URL {
        if let folder = Bundle.main.resourceURL?.appendingPathComponent("Data"),
           FileManager.default.fileExists(atPath: folder.path) { return folder }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/Data").standardizedFileURL
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: Self.settingsKey) }
    }

    // MARK: Running

    /// The contest of the contacts in the log; or, when it is empty, the one chosen.
    var logContest: ContestKind { log.contacts.isEmpty ? settings.contest : shownContest }

    /// What will be sent in this contest. Changing it back to the usual exchange lets it follow the callsign again.
    var exchange: String {
        get { session.exchange(settings) }
        set { settings.exchange = newValue == session.defaultExchange(settings) ? nil : newValue }
    }

    func toggleRun() { isRunning ? stop() : start() }

    func start() {
        // Finish typing in the settings first.
        fields[.call]?.window?.makeFirstResponder(nil)
        settings.call = settings.call.trimmingCharacters(in: .whitespaces)
        if settings.runMode == .competition && !settings.contest.hasCompetition { settings.runMode = .pileUp }
        do {
            try session.start(settings, recordingTo: settings.recordAudio ? newRecording() : nil)
        } catch {
            message = error.localizedDescription
            messageIsError = true
            return
        }
        shownContest = settings.contest
        refresh()
        sound.start()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer?.invalidate()
        self.timer = timer
    }

    func stop() {
        session.stop()
        sound.stop()
        refresh()
    }

    var recordingFolder: URL {
        settings.recordingFolder.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("Morse Runner Recordings")
    }

    private func newRecording() -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HHmmss'Z'"
        return recordingFolder.appendingPathComponent("\(settings.contest.name) \(formatter.string(from: Date())).wav")
    }

    func openRecordingFolder() {
        try? FileManager.default.createDirectory(at: recordingFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(recordingFolder)
    }

    /// Brings what is shown up to date with the session.
    private func refresh() {
        let new = session.snapshot
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        set(\.isRunning, new.isRunning)
        set(\.clock, Int(new.seconds))
        set(\.callers, new.callers)
        set(\.rate, new.rate)
        set(\.rit, new.rit)
        set(\.log, new.log)
        set(\.duration, new.duration)
        set(\.stationInfo, new.stationInfo)
        set(\.exchangeSummary, new.exchangeSummary)
        set(\.message, new.message)
        set(\.messageIsError, new.messageIsError)
        if new.entryRevision != entryRevision {
            entryRevision = new.entryRevision
            showEntry()
        }
        if !new.isRunning {
            timer?.invalidate()
            timer = nil
        }
        if new.completedRuns != completedRuns {
            completedRuns = new.completedRuns
            if new.mode == .competition { record(new) }
        }
    }

    private func record(_ result: Snapshot) {
        let score = ScoreRecord(contest: result.contest, date: Date(), call: settings.call, minutes: result.duration,
                                contacts: result.log.contacts.count, points: result.log.verified.points,
                                multipliers: result.log.verified.multipliers,
                                correct: result.log.contacts.lazy.filter(\.isGood).count)
        if score.contacts > 0 { scores.append(score) }
        scores.sort { $0.score > $1.score }
        if let data = try? JSONEncoder().encode(scores) { UserDefaults.standard.set(data, forKey: Self.scoresKey) }
        latestScore = score
        showsScores = true
    }

    // MARK: Entry fields

    func register(_ view: NSTextField, for field: EntryField) { fields[field] = view }

    func edited(_ field: EntryField, _ text: String) {
        session.edit(field, text)
        let summary = session.snapshot.exchangeSummary
        if summary != exchangeSummary { exchangeSummary = summary }
    }

    /// Where the cursor is, if it is in one of the entry fields.
    private var focusedField: EntryField? {
        guard let editor = fields[.call]?.window?.firstResponder as? NSTextView, editor.isFieldEditor else { return nil }
        return fields.first { $0.value === editor.delegate }?.key
    }

    /// The session has changed the fields, or moved the cursor.
    private func showEntry() {
        let entry = session.entry
        for (field, view) in fields where view.stringValue != entry[field] { view.stringValue = entry[field] }
        guard let focus = entry.focus, let view = fields[focus], let window = view.window else { return }
        if focusedField != focus { window.makeFirstResponder(view) }
        select(focus)
    }

    /// Selects what is likely to be typed over: the "?", or the middle figure of the report.
    func select(_ field: EntryField) {
        guard let editor = fields[field]?.currentEditor() else { return }
        let text = editor.string as NSString
        switch field {
        case .call:
            let unknown = text.range(of: "?")
            editor.selectedRange = unknown.location == NSNotFound ? NSRange(location: text.length, length: 0) : unknown
        case .exchange1 where settings.contest.sendsReport && text.length == 3:
            editor.selectedRange = NSRange(location: 1, length: 1)
        case .exchange2 where settings.contest.hasOneField:
            // It is added to, not typed over.
            editor.selectedRange = NSRange(location: text.length, length: 0)
        default:
            editor.selectedRange = NSRange(location: 0, length: text.length)
        }
    }

    // MARK: Keys

    func press(_ key: MessageKey) {
        session.press(key)
        refresh()
    }

    func press(_ action: OperatorAction) {
        session.focus(focusedField)
        session.press(action)
        refresh()
    }

    func changeRIT(by direction: Int) {
        session.changeRIT(by: direction)
        refresh()
    }

    func changeSpeed(by direction: Int) {
        let range = RunnerSettings.speeds
        settings.wpm = min(range.upperBound, max(range.lowerBound, settings.wpm + direction * settings.speedStep))
    }

    func changeBandwidth(by direction: Int) {
        let choices = RunnerSettings.bandwidths
        let index = (choices.firstIndex(of: settings.bandwidth) ?? 0) + direction
        if choices.indices.contains(index) { settings.bandwidth = choices[index] }
    }

    /// Morse Runner's keys. True if the key was one of them.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window = fields[.call]?.window, event.window === window, window.attachedSheet == nil else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        // ⌘ shortcuts belong to the menus.
        guard !modifiers.contains(.command) else { return false }
        let isModified = !modifiers.isDisjoint(with: [.control, .option])

        // These work wherever the cursor is.
        switch event.keyCode {
        case 122, 120, 99, 118, 96, 97, 98, 100:
            guard modifiers.isEmpty else { return false }
            let index = [122, 120, 99, 118, 96, 97, 98, 100].firstIndex(of: event.keyCode)!
            if !event.isARepeat { press(MessageKey(rawValue: index + 1)!) }
            return true
        case 111: // F12
            if !event.isARepeat { press(.nrQuestion) }
            return true
        case 103: press(.wipe); return true // F11
        case 101 where isModified: changeSpeed(by: -1); return true // F9
        case 109 where isModified: changeSpeed(by: 1); return true // F10
        case 116: changeSpeed(by: 1); return true // Page Up
        case 121: changeSpeed(by: -1); return true // Page Down
        default: break
        }

        let focus = focusedField
        // Typing in the settings.
        if focus == nil, window.firstResponder is NSTextView { return false }

        switch event.keyCode {
        case 36, 76: // Return, Enter
            if !event.isARepeat { press(modifiers.isEmpty ? .enter : .save) }
            return true
        case 53: press(.abort); return true // Esc
        case 114: press(.callAndExchange); return true // Insert, on a PC keyboard
        case 126, 125: // Up, Down
            let direction = event.keyCode == 126 ? 1 : -1
            if modifiers.contains(.option) { changeBandwidth(by: direction) } else { changeRIT(by: direction) }
            return true
        case 13 where isModified: press(.wipe); return true // W
        case 49 where focus != nil:
            // The parts of a Sweepstakes exchange have spaces between them.
            if focus == .exchange2 && settings.contest.hasOneField { return false }
            press(.space)
            return true
        default: break
        }

        guard focus != nil, !isModified, !event.isARepeat else { return false }
        switch event.characters {
        case ";": press(.callAndExchange)
        case ".", "+", "[", ",": press(.thanksAndSave)
        default: return false
        }
        return true
    }
}
