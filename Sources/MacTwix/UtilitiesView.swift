import ServiceManagement
import SwiftUI
import Trackpad

@MainActor @Observable
final class UtilitiesModel {
    var section = SettingsSection(rawValue: UserDefaults.standard.string(forKey: "settingsTab") ?? "") ?? .media {
        didSet {
            guard section != oldValue else { return }
            tools.finishCleaning()
            clicks = 0
            UserDefaults.standard.set(section.rawValue, forKey: "settingsTab")
        }
    }
    var exceptionList: ExceptionList?
    let tools = Tools()
    let updater = Updater()
    var clicks = 0
    var loginStatus = SMAppService.Status.notRegistered
    var mediaEnabled = false
    var mediaActive = false
    var mediaReady = false
    var middleEnabled = false
    var trusted = false
    var trackpadState = TrackpadMonitor.State.off
    var player: Player?
    var loginEnabled: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }
    var mediaNeedsAccess: Bool { mediaEnabled && !mediaActive }
    var trackpadNeedsAccess: Bool { middleEnabled && (!trusted || trackpadState == .noAccess) }
    var needsAccess: Bool { mediaNeedsAccess || trackpadNeedsAccess || tools.needsAccess }
}

struct SettingsGroup: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.background.opacity(0.53), in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.06)) }
    }
}

struct UtilitiesView: View {
    let model: UtilitiesModel
    let toggleMedia: () -> Void
    let toggleMiddle: () -> Void
    let toggleLogin: () -> Void
    let choose: () -> Void
    let openPlayer: () -> Void
    let about: () -> Void
    let access: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(model: model)
            if let list = model.exceptionList, model.section == .windows {
                QuitExceptions(autoQuit: tools.autoQuit, list: list) { model.exceptionList = nil }
            } else { detail }
        }
        .frame(height: 438)
        .modifier(WindowSurface(width: 644))
        .onChange(of: model.section) { model.exceptionList = nil }
        .onChange(of: model.middleEnabled) { model.clicks = 0 }
    }

    private var tools: Tools { model.tools }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.section.title)
                    .font(.system(size: 24, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(model.section.summary)
                    .font(.body).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
            }
            .padding(.bottom, 10)
            VStack(spacing: 0) {
                switch model.section {
                case .general:
                    setting("power", .blue, tr("Launch at login"), tr("Start quietly in the menu bar."),
                            model.loginEnabled, toggleLogin)
                    Divider()
                    permission
                    Divider()
                    updates
                case .media:
                    setting("playpause.fill", .indigo, tr("Play/Pause key"), tr("Open the player when the key is free."),
                            model.mediaEnabled, toggleMedia)
                    Divider()
                    player
                case .trackpad:
                    setting("computermouse.fill", .teal, tr("Middle click"), tr("Press with three fingers until it clicks."),
                            model.middleEnabled, toggleMiddle)
                    Divider()
                    clickTest
                case .mouse:
                    tool(.wheel, "arrow.up.arrow.down", .blue, "Reverse wheel", "Invert horizontal and vertical scrolling.")
                    Divider()
                    tool(.linear, "cursorarrow.motionlines", .teal, "Disable acceleration", "Keep pointer speed consistent.")
                case .keyboard:
                    cleaning
                case .layout:
                    tool(.layout, "globe", .indigo, "Correct word or selection", "Russian (Apple) ↔ English (US)")
                    Divider()
                    shortcut("R")
                case .clipboard:
                    tool(.paste, "clipboard", .orange, "Paste plain text", "Remove fonts, colors and styles.")
                    Divider()
                    shortcut("V")
                case .links:
                    tool(.links, "link", .green, "Clean copied links", "Remove UTM tags and click IDs.")
                    Divider()
                    example("site.ru/page?id=8&utm_source=ad", "site.ru/page?id=8")
                case .windows:
                    tool(.dock, "dock.rectangle", .blue, "Minimize from Dock", "Click the active app’s icon again.")
                    Divider()
                    tool(.dockGap, "rectangle.bottomthird.inset.filled", .indigo, "Fix Dock gap", "Reclaim space left by a hidden Dock.")
                    Divider()
                    VStack(alignment: .leading, spacing: -10) {
                        tool(.autoQuit, "xmark.app.fill", .orange, "Quit after last window", "Quit apps when their last window closes.")
                        Button { model.exceptionList = ExceptionList() } label: {
                            HStack(spacing: 5) {
                                Text(tr("Exceptions"))
                                if !tools.autoQuit.exceptions.isEmpty {
                                    Text("(\(tools.autoQuit.exceptions.count))")
                                }
                                Image(systemName: "chevron.right").font(.caption)
                            }
                        }
                        .buttonStyle(.link)
                        .padding(.leading, 44)
                        .padding(.bottom, 14)
                    }
                }
            }
            .padding(.horizontal, 16)
            .modifier(SettingsGroup())
            Group {
                if let message = issue { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                else if model.section.requiresAccess && !model.trusted {
                    Button(tr("Set up Accessibility…"), action: access).buttonStyle(.glassProminent)
                } else { footer }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        }
        .padding(.horizontal, 24)
        .padding(.top, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var issue: String? {
        switch model.section {
        case .keyboard where tools.cleaningFailed: tr("Cannot pause input. Close secure fields and try again.")
        case .windows where tools.failed.contains(.dockGap): tr("Dock controls are unavailable on this Mac.")
        case .mouse where tools.failed.contains(.linear): tr("Could not change acceleration. Check your mouse settings.")
        case .mouse where tools.failed.contains(.wheel), .windows where tools.failed.contains(.dock):
            tr("Input monitoring is unavailable. Try again.")
        case .layout where tools.failed.contains(.layout), .clipboard where tools.failed.contains(.paste):
            tr("Shortcut unavailable. Check other apps for conflicts.")
        default: nil
        }
    }

    private func tool(_ feature: Feature, _ symbol: String, _ tint: Color, _ title: String, _ help: String) -> some View {
        setting(symbol, tint, tr(title), tr(help), tools.enabled.contains(feature)) {
            tools.toggle(feature)
        }
    }

    private func shortcut(_ key: String) -> some View {
        HStack {
            Text(tr("Shortcut")).fontWeight(.medium)
            Spacer()
            ForEach(["⌃", "⌘", key], id: \.self) { part in
                Text(part).font(.system(size: 15, weight: .medium))
                    .frame(width: 30, height: 28)
                    .background(.primary.opacity(0.065), in: .rect(cornerRadius: 7))
            }
        }.frame(height: 74)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Shortcut"))
            .accessibilityValue("Control Command " + key)
    }

    private func example(_ input: String, _ output: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(input).foregroundStyle(.secondary)
            Label(output, systemImage: "arrow.turn.down.right").foregroundStyle(.primary)
        }
        .font(.system(.callout, design: .monospaced))
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
    }

    @ViewBuilder private var cleaning: some View {
        let active = tools.remaining > 0
        HStack(spacing: 12) {
            icon(active ? "lock.fill" : "keyboard", active ? .orange : .blue)
            label(active ? tr("Keys paused") : tr("Cleaning mode"),
                  active ? String(format: tr("%d seconds left"), tools.remaining) : tr("Pause typing for 30 seconds."))
            Button(active ? tr("Unlock") : tr("Start")) { tools.clean() }
                .buttonStyle(.glassProminent).disabled(!model.trusted)
        }.frame(height: 74)
        Divider()
        Group {
            if active {
                ProgressView(value: Double(tools.remaining), total: 30).tint(.orange)
            } else {
                Label(tr("The mouse and trackpad stay available."), systemImage: "cursorarrow")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
    }

    private func icon(_ symbol: String, _ tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.white).frame(width: 32, height: 32)
            .background(tint.gradient, in: .rect(cornerRadius: 9))
            .accessibilityHidden(true)
    }

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func setting(_ symbol: String, _ tint: Color, _ title: String, _ detail: String,
                         _ enabled: Bool, _ toggle: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            icon(symbol, enabled ? tint : .gray)
            label(title, detail)
            Toggle(title, isOn: Binding(get: { enabled }, set: { if $0 != enabled { toggle() } }))
                .labelsHidden().toggleStyle(.switch)
        }.frame(height: 74)
    }

    private var updates: some View {
        let updater = model.updater
        return HStack(spacing: 12) {
            icon("arrow.triangle.2.circlepath", .indigo)
            label(tr("Updates"), updater.status)
            if updater.busy {
                ProgressView().controlSize(.small)
            } else if updater.release != nil {
                Button(tr("Update"), action: updater.perform).buttonStyle(.glassProminent)
            } else {
                Button(tr("Check"), action: updater.perform).buttonStyle(.link)
            }
        }.frame(height: 74)
    }

    private var permission: some View {
        HStack(spacing: 12) {
            icon("accessibility", .blue)
            label(tr("Accessibility"), tr("For keys, gestures and windows."))
            if model.trusted && !model.needsAccess {
                Label(tr("Granted"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary, .green).fixedSize()
            } else {
                Button(tr("Set up…"), action: access).buttonStyle(.glassProminent)
            }
        }.frame(height: 74)
    }

    private var player: some View {
        HStack(spacing: 12) {
            if let player = model.player {
                Image(nsImage: player.icon).resizable().frame(width: 32, height: 32)
                label(player.name, tr("Current player")).help(player.name)
                HStack(spacing: 8) {
                    Button(tr("Change…"), action: choose)
                    Button(action: openPlayer) {
                        Image(systemName: "arrow.up.forward").frame(width: 14)
                    }
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(String(format: tr("Open “%@”"), player.name))
                    .help(String(format: tr("Open “%@”"), player.name))
                }
                .buttonStyle(.glass)
                .fixedSize()
            } else {
                icon("music.note", .gray)
                Text(tr("No player selected")).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Choose…"), action: choose).buttonStyle(.glassProminent)
            }
        }.frame(height: 74)
    }

    private var clickTest: some View {
        Group {
            if model.trackpadState == .active {
                HStack(spacing: 8) {
                    if model.clicks == 0 {
                        Image(systemName: "hand.tap")
                        Text(tr("Test middle click here"))
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                        Text(tr("Middle click detected"))
                        Text("×\(model.clicks)").monospacedDigit()
                    }
                }
                .font(.headline)
                .foregroundStyle(model.clicks == 0 ? Color.accentColor : .green)
                .frame(maxWidth: .infinity).frame(height: 46)
                .background((model.clicks == 0 ? Color.accentColor : .green).opacity(0.1),
                            in: .rect(cornerRadius: 12))
                .overlay { ClickTarget { model.clicks += 1 } }
            } else {
                Text(trackpadMessage).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }.frame(height: 74)
    }

    private var trackpadMessage: String {
        switch model.trackpadState {
        case .unavailable: tr("Three-finger click is unavailable on this Mac.")
        case .noDevice: tr("No compatible trackpad found.")
        default: model.middleEnabled ? tr("Accessibility access required.") : tr("Turn on middle click to test it here.")
        }
    }

    @ViewBuilder private var footer: some View {
        switch model.section {
        case .mouse:
            hint(tr("Continuous scrolling and trackpad gestures are unchanged."))
        case .keyboard:
            hint(tr("Switching apps or closing this window unlocks the keyboard. Power and system keys may still work."))
        case .layout:
            hint(tr("Place the cursor in Ghbdtn and press the shortcut to get Привет. Select text to correct several words."))
        case .clipboard:
            hint(tr("MacTwix restores the original formatting on the clipboard after pasting."))
        case .links:
            hint(tr("Checks new copies locally. Skips signed links it recognizes, files and rich text."))
        case .windows:
            EmptyView()
        case .general:
            if model.loginStatus == .requiresApproval {
                Button(tr("Approve in Login Items…"), action: SMAppService.openSystemSettingsLoginItems)
                    .buttonStyle(.link)
            } else {
                Button(tr("About MacTwix"), action: about)
                    .buttonStyle(.link).font(.callout)
            }
        case .media where model.mediaNeedsAccess, .trackpad where model.trackpadNeedsAccess:
            Button(tr("Set up Accessibility…"), action: access).buttonStyle(.glassProminent)
        case .media:
            if !model.mediaEnabled { hint(tr("Play/Pause is handled by macOS.")) }
            else if !model.mediaReady { hint(tr("Waiting for Now Playing")) }
            else { hint(tr("Start playback in the player, then use Play/Pause.")) }
        case .trackpad:
            if model.trackpadState == .active { hint(tr("Middle-click a link to open it in a new tab.")) }
            else if model.trackpadState == .noDevice { hint(tr("After connecting a trackpad, turn this feature off and on.")) }
        }
    }

    private func hint(_ message: String) -> some View {
        Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

// Check the button delivered by AppKit, independently of the remapping code.
private struct ClickTarget: NSViewRepresentable {
    let onMiddleClick: () -> Void

    final class Target: NSView {
        var onMiddleClick: (() -> Void)?
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func otherMouseDown(with event: NSEvent) {
            if event.buttonNumber == 2 { onMiddleClick?() }
        }
    }

    func makeNSView(context: Context) -> Target { Target() }
    func updateNSView(_ view: Target, context: Context) { view.onMiddleClick = onMiddleClick }
}
