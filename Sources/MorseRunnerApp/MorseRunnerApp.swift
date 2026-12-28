// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import AppKit
import RunnerCore
import SwiftUI

@main
struct MorseRunnerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Morse Runner", id: "main") {
            MainView()
                .environment(model)
                .frame(minWidth: 800, minHeight: 480)
        }
        .defaultSize(width: 960, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Run") {
                Button(model.isRunning ? "Stop" : "Run") { model.toggleRun() }
                    .keyboardShortcut("r", modifiers: .command)
                Divider()
                Button("Faster") { model.changeSpeed(by: 1) }.keyboardShortcut("]", modifiers: .command)
                Button("Slower") { model.changeSpeed(by: -1) }.keyboardShortcut("[", modifiers: .command)
                Button("Reset RIT") { model.changeRIT(by: 0) }.keyboardShortcut("0", modifiers: .command)
                Divider()
                Button("Best Scores…") { model.showsScores = true }
                Button("Open Recordings Folder") { model.openRecordingFolder() }
            }
            CommandMenu("Send") {
                ForEach(1...8, id: \.self) { number in
                    let key = MessageKey(rawValue: number)!
                    Button(key.title) { model.press(key) }
                        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
                }
                Button("NR?") { model.press(MessageKey.nrQuestion) }.keyboardShortcut("9", modifiers: .command)
                Divider()
                Button("Stop Sending") { model.press(OperatorAction.abort) }
                Button("Clear the Fields") { model.press(OperatorAction.wipe) }
            }
            CommandGroup(replacing: .help) { HelpButton() }
        }

        Settings {
            SettingsView()
                .environment(model)
                .frame(width: 480, height: 640)
        }

        Window("Morse Runner Keys", id: "keys") { KeysView() }
            .windowResizability(.contentSize)
    }
}

private struct HelpButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("Morse Runner Keys") { openWindow(id: "keys") } }
}

private struct KeysView: View {
    private let keys: [(String, String)] = [
        ("Enter", "Send whatever the contact needs next"),
        ("F1 to F8, or ⌘1 to ⌘8", "CQ, exchange, TU, my call, their call, B4, ?, NIL"),
        ("F12, or ⌘9", "NR?"),
        (";", "Their call and the exchange"),
        (".  ,  +  [", "TU, and save the contact"),
        ("Shift, Control or Option + Enter", "Save without sending"),
        ("Space", "Next field, passing over the RST"),
        ("Tab", "Next field"),
        ("Esc", "Stop sending"),
        ("F11, Control-W or Option-W", "Clear the fields"),
        ("Up, Down", "RIT"),
        ("Option + Up, Down", "Bandwidth"),
        ("Page Up, Page Down, or ⌘] ⌘[", "Speed"),
        ("⌘R", "Run, or stop"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 22, verticalSpacing: 7) {
                ForEach(keys, id: \.0) { key, use in
                    GridRow {
                        Text(key).fontWeight(.medium)
                        Text(use).foregroundStyle(.secondary)
                    }
                }
            }
            Text("If F1 to F8 change the brightness or volume, hold down fn as well, or use ⌘1 to ⌘8.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 520, alignment: .leading)
    }
}

/// Lets the app run from `swift run` without a bundle, and quit when its window closes.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
