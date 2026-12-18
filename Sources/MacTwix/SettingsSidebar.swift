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
            .padding(.leading, 3).padding(.bottom, 10)

            Text(tr("Utilities")).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary).padding(.leading, 11).padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
            ForEach(SettingsSection.allCases.filter { $0 != .general }, id: \.self) { section in
                navigationRow(section)
            }
            Spacer(minLength: 10)
            Divider().padding(.horizontal, 7).padding(.bottom, 6)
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

    private func navigationRow(_ section: SettingsSection) -> some View {
        let selected = model.section == section
        return Button { model.section = section } label: {
            row(section.title, symbol: section.symbol, selected: selected)
        }
        .buttonStyle(SidebarButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(section.title + "  ⌘" + section.shortcut)
    }

    private func row(_ title: String, symbol: String, selected: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 18)
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular))
        }
        .foregroundStyle(selected ? Color.white : Color.primary)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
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
        case .windows: tr("Minimize a window with a second click on the app in the Dock.")
        case .general: tr("Manage startup and access to macOS features.")
        }
    }
}
