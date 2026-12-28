// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import RunnerCore
import SwiftUI

/// What is changed less often than the settings beside the log.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var customRange = ""

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Callers' speed") {
                Stepper("Up to \(model.settings.slowerBy) WPM slower than you", value: $model.settings.slowerBy, in: 0...20)
                Stepper("Up to \(model.settings.fasterBy) WPM faster than you", value: $model.settings.fasterBy, in: 0...20)
                Stepper("Letters at \(model.settings.farnsworthCharacterSpeed) WPM in the SST",
                        value: $model.settings.farnsworthCharacterSpeed, in: RunnerSettings.speeds)
                Text("When you run slower than this in the SST, only the gaps are longer (Farnsworth spacing).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Callers' habits") {
                Toggle("Slow down after you get their call wrong a few times", isOn: $model.settings.callersSlowDown)
                Toggle("Stay longer when you are having trouble", isOn: $model.settings.callersStay)
                Toggle("Leave at once when you send NIL", isOn: $model.settings.nilRemovesCaller)
                Toggle("Send 5NN faster than the rest", isOn: $model.settings.faster5NN)
            }
            Section {
                Picker("Numbers are from", selection: $model.settings.serialNumbers) {
                    Text("the start of the contest").tag(SerialNumbers.start)
                    Text("the middle (50–500)").tag(SerialNumbers.middle)
                    Text("the end (500–5000)").tag(SerialNumbers.end)
                    Text("a range of your own").tag(SerialNumbers.custom)
                }
                if model.settings.serialNumbers == .custom {
                    TextField("Range", text: $customRange, prompt: Text("01-99"))
                        .onChange(of: customRange) { _, text in
                            if let range = SerialRange(text: text) { model.settings.customSerials = range }
                        }
                    if SerialRange(text: customRange) == nil {
                        Text("Type two numbers of up to four figures, such as 01-99.").font(.caption).foregroundStyle(.red)
                    }
                }
            } header: {
                Text("Serial numbers")
            } footer: {
                Text("For the WPX, HST, ARRL 10 Metre and Sweepstakes. A change is used from the next run.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Operating") {
                Toggle("Fill in the check and section in the Sweepstakes, half the time", isOn: $model.settings.fillsCheckAndSection)
                    .help("From the call history, as a logging program would. Listen: one in ten is out of date.")
                Picker("Send your call", selection: $model.settings.stationIDRate) {
                    Text("only in a CQ").tag(0)
                    Text("after every contact").tag(1)
                    ForEach(2...6, id: \.self) { Text("every \($0) contacts").tag($0) }
                }
                Picker("RIT step", selection: $model.settings.ritStep) {
                    ForEach([10, 20, 25, 50, 100], id: \.self) { Text("\($0) Hz").tag($0) }
                }
                Picker("Speed step", selection: $model.settings.speedStep) {
                    ForEach(1...5, id: \.self) { Text("\($0) WPM").tag($0) }
                }
            }
            Section("Recording") {
                Toggle("Record each run", isOn: $model.settings.recordAudio)
                LabeledContent("Folder") {
                    Text(model.recordingFolder.path(percentEncoded: false)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button("Choose…", action: chooseFolder)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { customRange = model.settings.customSerials.text }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url { model.settings.recordingFolder = url.path(percentEncoded: false) }
    }
}
