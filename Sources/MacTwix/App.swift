import AppKit
import ApplicationServices
import Playback
import ServiceManagement
import SwiftUI
import Trackpad
import UniformTypeIdentifiers

@MainActor
@main
final class App: NSObject, NSApplicationDelegate {
    private let defaults = UserDefaults.standard
    private let keys = MediaKeyMonitor()
    private let trackpad = TrackpadMonitor()
    private let utilities = UtilitiesModel()
    private let panel = AppWindow(title: tr("Choose a player"))
    private lazy var settings = SettingsWindow(view: UtilitiesView(
        model: utilities,
        toggleMedia: { [weak self] in self?.toggleKeys() },
        toggleMiddle: { [weak self] in self?.toggleMiddle() },
        toggleLogin: { [weak self] in self?.toggleLogin() },
        choose: { [weak self] in self?.picker(launch: false) },
        openPlayer: { [weak self] in self?.openPlayer() },
        access: { [weak self] in self?.openAccess() }))
    private var status: NSStatusItem!
    private var permissionCheck: Timer?
    private var terminationSignals: [DispatchSourceSignal] = []
    private var launching = false
    private var choosingFile = false
    private var choosingForLaunch = false
    private var enabled: Bool { !defaults.bool(forKey: "disabled") }

    private var middleEnabled: Bool { !defaults.bool(forKey: "middleClickDisabled") }

    static func main() {
        let application = NSApplication.shared
        let delegate = App()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let option = CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate)
        let choice = utilities.tools.browsers
        DispatchQueue.main.async { choice.route(urls, option: option) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run applicationWillTerminate even if an update interrupts a Dock repair.
        terminationSignals = [SIGTERM, SIGINT].map { number in
            signal(number, { _ in })
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            return source
        }
        NSApp.setActivationPolicy(.accessory)
        panel.level = .floating
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = makeStatusIcon()
        status.button?.toolTip = "MacTwix"
        status.button?.target = self
        status.button?.action = #selector(toggleUtilities)
        status.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        utilities.updater.availabilityChanged = { [weak self] available in
            self?.status.button?.image = makeStatusIcon(updateAvailable: available)
            self?.status.button?.toolTip = available ? tr("MacTwix update available") : "MacTwix"
        }
        utilities.updater.schedule()
        keys.monitor.onAvailabilityChange = { [weak self] ready in
            self?.utilities.mediaReady = ready
        }
        keys.onPress = { [weak self] in self?.mediaKeyPressed() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
            name: NSWorkspace.didWakeNotification, object: nil)
        refresh()
        if utilities.needsAccess && defaults.string(forKey: "setupPath") != Bundle.main.bundlePath {
            defaults.set(Bundle.main.bundlePath, forKey: "setupPath")
            utilities.section = .general
            showUtilities()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refresh()
    }

    func applicationWillResignActive(_ notification: Notification) {
        utilities.tools.finishCleaning()
    }

    func applicationDidResignActive(_ notification: Notification) {
        dismissUtilities()
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionCheck?.invalidate()
        utilities.tools.stop()
        keys.stop()
        trackpad.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel.isVisible { panel.present() } else { showUtilities() }
        return true
    }

    @objc private func wake() {
        utilities.tools.stop()
        keys.stop()
        trackpad.stop()
        refresh()
    }

    private func refresh() {
        let trusted = AXIsProcessTrusted()
        if enabled && trusted {
            if !keys.isActive { keys.stop(); keys.start() }
        } else {
            keys.stop()
        }
        if middleEnabled && trusted { trackpad.start() } else { trackpad.stop() }
        utilities.loginStatus = SMAppService.mainApp.status
        utilities.trusted = trusted
        utilities.tools.configure(trusted: trusted)
        utilities.mediaEnabled = enabled
        utilities.mediaActive = keys.isActive
        utilities.middleEnabled = middleEnabled
        utilities.trackpadState = trackpad.state
        if !utilities.needsAccess {
            permissionCheck?.invalidate()
            permissionCheck = nil
        } else if permissionCheck == nil {
            permissionCheck = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    @objc private func toggleUtilities() {
        if !dismissUtilities() { showUtilities() }
    }

    // Include the player chooser, which can also be opened independently by Play/Pause.
    @discardableResult
    private func dismissUtilities() -> Bool {
        let windows = NSApp.windows.compactMap { $0 as? AppWindow }.filter(\.isVisible)
        for window in windows {
            if let sheet = window.attachedSheet {
                window.endSheet(sheet, returnCode: .cancel)
            }
            window.close()
        }
        return !windows.isEmpty
    }

    private func showUtilities() {
        if choosingFile { panel.present(); return }
        if panel.isVisible { panel.close() }
        refresh()
        utilities.player = Player.saved
        if !settings.isVisible {
            utilities.clicks = 0
            utilities.showBrowsers = false
            utilities.exceptionList = nil
        }
        settings.present()
    }

    private func toggleKeys() {
        defaults.set(enabled, forKey: "disabled")
        refresh()
    }

    private func toggleMiddle() {
        defaults.set(middleEnabled, forKey: "middleClickDisabled")
        refresh()
    }

    private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            } else {
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch { alert(error.localizedDescription) }
        utilities.loginStatus = service.status
    }

    private func openAccess() {
        if !AXIsProcessTrusted() {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func mediaKeyPressed() {
        // The session may have changed since the key was intercepted.
        guard utilities.tools.remaining == 0, enabled, keys.monitor.session == .idle else { return }
        openPlayer()
    }

    private func openPlayer() {
        guard !launching, !choosingFile else { return }
        if let app = Player.saved { launch(app) } else { picker(launch: true) }
    }

    private func picker(launch: Bool) {
        guard !choosingFile, !launching else { return }
        if panel.isVisible && choosingForLaunch == launch {
            panel.present()
            return
        }
        choosingForLaunch = launch
        let current = Player.saved
        let apps = Player.choices(current: current)
        let selection = Selection()
        let select: (Player) -> Void = { [weak self] player in
            self?.panel.close()
            if launch { self?.launch(player) } else { player.save(); self?.utilities.player = player }
        }
        let browse: () -> Void = { [weak self] in self?.browse(select) }
        panel.onKey = { code in
            if code == 125 || code == 126 {
                selection.move(down: code == 125, count: apps.count)
            } else if let index = selection.cursor ?? apps.firstIndex(where: { $0.id == current?.id }) ?? apps.indices.first {
                select(apps[index])
            } else { browse() }
        }
        panel.displayContent(PickerView(players: apps, savedID: current?.id, launch: launch,
                        select: select, browse: browse, selection: selection))
        panel.present()
    }

    private func browse(_ select: @escaping (Player) -> Void) {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.applicationBundle]
        dialog.directoryURL = URL(filePath: "/Applications")
        dialog.prompt = tr("Choose")
        choosingFile = true
        dialog.beginSheetModal(for: panel) { [weak self] response in
            self?.choosingFile = false
            guard response == .OK, let url = dialog.url else { return }
            guard let player = Player(url: url) else {
                self?.alert(tr("Choose an application other than MacTwix."))
                return
            }
            select(player)
        }
    }

    private func launch(_ player: Player) {
        guard !launching else { return }
        launching = true
        panel.close()
        Task {
            do {
                try await player.open()
                player.save()
                utilities.player = player
                launching = false
            } catch {
                launching = false
                alert(error.localizedDescription)
                picker(launch: true)
            }
        }
    }

    private func alert(_ detail: String) {
        let alert = NSAlert()
        alert.messageText = "MacTwix"
        alert.informativeText = detail
        alert.runModal()
    }
}
