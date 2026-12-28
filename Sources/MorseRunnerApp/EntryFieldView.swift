// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import RunnerCore
import SwiftUI

/// One of the three fields a contact is typed into. AppKit's, because the simulator moves the cursor
/// and chooses what is selected, as the original does.
struct EntryFieldView: NSViewRepresentable {
    let field: EntryField
    let contest: ContestKind
    let label: String
    @Environment(AppModel.self) private var model

    func makeNSView(context: Context) -> NSTextField {
        let view = SelectingTextField()
        view.font = .monospacedSystemFont(ofSize: 20, weight: .medium)
        view.bezelStyle = .roundedBezel
        view.isAutomaticTextCompletionEnabled = false
        view.lineBreakMode = .byClipping
        view.cell?.isScrollable = true
        view.delegate = context.coordinator
        view.stringValue = model.session.entry[field]
        view.onFocus = { [model, field] in model.select(field) }
        model.register(view, for: field)
        if field == .call { DispatchQueue.main.async { view.window?.makeFirstResponder(view) } }
        return view
    }

    func updateNSView(_ view: NSTextField, context: Context) {
        context.coordinator.parent = self
        view.setAccessibilityLabel(label)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: EntryFieldView
        init(parent: EntryFieldView) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextField else { return }
            let text = view.stringValue
            let tidy = Session.filtered(text, for: parent.field, in: parent.contest)
            if tidy != text {
                let caret = view.currentEditor()?.selectedRange.location ?? 0
                let before = (text as NSString).substring(to: min(caret, (text as NSString).length))
                view.stringValue = tidy
                let position = min(Session.filtered(before, for: parent.field, in: parent.contest).count, tidy.count)
                view.currentEditor()?.selectedRange = NSRange(location: position, length: 0)
            }
            parent.model.edited(parent.field, tidy)
        }
    }
}

final class SelectingTextField: NSTextField {
    var onFocus: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        // A click puts the cursor where it was clicked.
        if accepted, NSApp.currentEvent?.type != .leftMouseDown {
            DispatchQueue.main.async { [weak self] in self?.onFocus?() }
        }
        return accepted
    }
}
