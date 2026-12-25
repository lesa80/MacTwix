import SwiftUI

enum SettingsSection: String, CaseIterable {
    case media, trackpad, mouse, keyboard, layout, clipboard, links, windows, general

    var title: String {
        switch self {
        case .media: tr("Media")
        case .trackpad: tr("Trackpad")
        case .mouse: tr("Mouse")
        case .keyboard: tr("Keyboard")
        case .layout: tr("Layout")
        case .clipboard: tr("Clipboard")
        case .links: tr("Links")
        case .windows: tr("Windows")
        case .general: tr("General")
        }
    }

    var symbol: String {
        switch self {
        case .media: "playpause.fill"
        case .trackpad: "hand.tap"
        case .mouse: "computermouse"
        case .keyboard: "keyboard"
        case .layout: "globe"
        case .clipboard: "clipboard"
        case .links: "link"
        case .windows: "macwindow.on.rectangle"
        case .general: "gearshape"
        }
    }

    var tint: Color {
        switch self {
        case .trackpad: .teal
        case .mouse: .blue
        case .keyboard: .orange
        case .layout: .indigo
        case .clipboard: .pink
        case .links: .green
        case .media: .purple
        case .windows: .cyan
        case .general: .gray
        }
    }

    // Keep existing keyboard shortcuts independent of the visual order.
    var shortcut: String {
        switch self {
        case .general: "1"
        case .media: "2"
        case .trackpad: "3"
        case .mouse: "4"
        case .keyboard: "5"
        case .layout: "6"
        case .clipboard: "7"
        case .links: "8"
        case .windows: "9"
        }
    }
}

struct SettingsSidebar: View {
    let model: UtilitiesModel
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 46, height: 46).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("MacTwix").font(.system(size: 17, weight: .semibold, design: .rounded))
                    Text(String(format: tr("Version %@"), version))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 3)
            group(tr("Controls"), [.trackpad, .mouse, .keyboard])
            group(tr("Text"), [.layout, .clipboard, .links])
            group(tr("System"), [.media, .windows])
            Spacer(minLength: 4)
            Divider().padding(.horizontal, 7).padding(.bottom, 2)
            navigationRow(.general)
            Button { (NSApp.keyWindow as? AppWindow)?.confirmQuit() } label: {
                row(tr("Quit"), symbol: "power", selected: false)
            }
            .buttonStyle(SidebarButtonStyle())
            .help(tr("Quit MacTwix") + "  ⌘Q")
            .accessibilityLabel(tr("Quit MacTwix"))
        }
        .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 12)
        .frame(width: 184)
        .background {
            LinearGradient(colors: [.blue.opacity(0.11), .indigo.opacity(0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(.primary.opacity(0.09)).frame(width: 1).ignoresSafeArea()
        }
    }

    private func group(_ title: String, _ sections: [SettingsSection]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary).padding(.leading, 10).padding(.vertical, 3)
                .accessibilityAddTraits(.isHeader)
            ForEach(sections, id: \.self) { section in
                navigationRow(section)
            }
        }
    }

    private func enabled(_ section: SettingsSection) -> Bool? {
        switch section {
        case .media: model.mediaEnabled
        case .trackpad: model.middleEnabled
        case .mouse: !model.tools.enabled.isDisjoint(with: [.wheel, .linear])
        case .keyboard: model.tools.remaining > 0
        case .layout: model.tools.enabled.contains(.layout)
        case .clipboard: model.tools.enabled.contains(.paste)
        case .links: model.tools.enabled.contains(.links)
        case .windows: !model.tools.enabled.isDisjoint(with: [.dock, .dockGap, .autoQuit])
        case .general: nil
        }
    }

    private func navigationRow(_ section: SettingsSection) -> some View {
        let selected = model.section == section
        let on = enabled(section)
        return Button { model.section = section } label: {
            row(section.title, symbol: section.symbol, selected: selected, tint: section.tint, on: on == true)
        }
        .buttonStyle(SidebarButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(Text(on.map { tr($0 ? "Enabled" : "Disabled") } ?? ""))
        .help(section.title + "  ⌘" + section.shortcut)
    }

    private func row(_ title: String, symbol: String, selected: Bool, tint: Color? = nil, on: Bool = false) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .resizable().scaledToFit()
                .frame(width: 14, height: 14)
                .foregroundStyle(tint == nil ? Color.secondary : .white)
                .frame(width: 20, height: 20)
                .background((tint ?? .clear).gradient, in: .rect(cornerRadius: 5))
                .accessibilityHidden(true)
            Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular))
            Spacer(minLength: 0)
            if on {
                Circle().fill(selected ? Color.white : .green)
                    .frame(width: 6, height: 6).accessibilityHidden(true)
            }
        }
        .foregroundStyle(selected ? Color.white : Color.primary)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .background(selected ? Color.accentColor : .clear, in: .rect(cornerRadius: 10))
        .contentShape(.rect(cornerRadius: 10))
    }
}

private struct SidebarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.1 : 0), in: .rect(cornerRadius: 10))
    }
}

extension SettingsSection {
    var requiresAccess: Bool {
        switch self {
        case .mouse, .keyboard, .layout, .clipboard, .windows: true
        default: false
        }
    }

    var summary: String {
        switch self {
        case .media: tr("Choose what opens when no app is using Play/Pause.")
        case .trackpad: tr("Use a physical three-finger click as the middle mouse button.")
        case .mouse: tr("Adjust the wheel and pointer independently of the trackpad.")
        case .keyboard: tr("Temporarily pause typing while you wipe the keys.")
        case .layout: tr("Fix text typed with the wrong keyboard layout without retyping it.")
        case .clipboard: tr("Paste text using the style of the document you are editing.")
        case .links: tr("Automatically remove tracking parameters from a single URL copied to the clipboard.")
        case .windows: tr("Manage windows and the space above the Dock.")
        case .general: tr("Manage startup and access to macOS features.")
        }
    }
}
