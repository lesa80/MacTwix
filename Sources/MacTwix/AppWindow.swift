import SwiftUI

class AppWindow: NSWindow {
    var onKey: ((UInt16) -> Void)?

    init(title: String) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 432, height: 300),
                   styleMask: [.titled, .closable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        self.title = title
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    func displayContent(_ view: some View) {
        let host = NSHostingView(rootView: view)
        contentView = host
        setContentSize(host.fittingSize)
        center()
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    override func resignKey() {
        super.resignKey()
        // Wait until AppKit has handed focus to the picker or a sheet.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isVisible, !self.isKeyWindow,
                  self.attachedSheet == nil, NSApp.modalWindow == nil else { return }
            if self is SettingsWindow, let next = NSApp.keyWindow as? AppWindow, next !== self { return }
            self.close()
        }
    }

    // Ask only for an explicit quit, so logout and shutdown can proceed unattended.
    func confirmQuit() {
        guard attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = tr("Quit MacTwix?")
        alert.informativeText = tr("Your utilities will stop until you reopen MacTwix.")
        alert.addButton(withTitle: tr("Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: tr("Quit")).keyEquivalent = ""
        alert.beginSheetModal(for: self) { response in
            if response == .alertSecondButtonReturn {
                NSApp.terminate(nil)
            }
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, attachedSheet == nil {
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if modifiers == .command {
                // Command can switch the active layout to Latin (e.g. Й → Q).
                switch event.characters?.lowercased() {
                case "q": confirmQuit(); return
                case "w": performClose(nil); return
                default: break
                }
            }
            if modifiers.isEmpty && event.keyCode == 53 {
                performClose(nil)
                return
            }
            if modifiers.isEmpty, let onKey, [125, 126, 36, 76].contains(event.keyCode) {
                onKey(event.keyCode)
                return
            }
        }
        super.sendEvent(event)
    }
}

final class SettingsWindow: AppWindow {
    private let model: UtilitiesModel

    init(view: UtilitiesView) {
        model = view.model
        super.init(title: "MacTwix")
        titleVisibility = .hidden
        displayContent(view)
    }

    override func present() {
        model.demoStart = Date()
        model.presented = true
        super.present()
    }

    override func close() {
        model.presented = false
        model.tools.finishCleaning()
        super.close()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, attachedSheet == nil,
           event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
           let key = event.charactersIgnoringModifiers,
           let section = SettingsSection.allCases.first(where: { $0.shortcut == key }) {
            model.section = section
            return
        }
        super.sendEvent(event)
    }
}
