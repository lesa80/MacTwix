import SwiftUI

func tr(_ text: String) -> String { NSLocalizedString(text, comment: "") }

struct WindowSurface: ViewModifier {
    let width: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        content
            .frame(width: width)
            .background {
                // Extend only the material under the native title bar. AppKit
                // owns the corners, shadow, window controls and drag region.
                ZStack {
                    if opaque {
                        Color(nsColor: .windowBackgroundColor)
                    } else {
                        Color(nsColor: .windowBackgroundColor).opacity(scheme == .dark ? 0.58 : 0.7)
                        RadialGradient(colors: [.cyan.opacity(0.19), .clear],
                                       center: .topLeading, startRadius: 0, endRadius: 255)
                        RadialGradient(colors: [.indigo.opacity(0.22), .clear],
                                       center: .topTrailing, startRadius: 0, endRadius: 265)
                    }
                }
                .glassEffect(.regular, in: .rect)
                .ignoresSafeArea()
            }
    }
}

@MainActor @Observable
final class Selection {
    var cursor: Int?

    func move(down: Bool, count: Int) {
        guard count > 0 else { return }
        cursor = down ? min((cursor ?? -1) + 1, count - 1) : max((cursor ?? count) - 1, 0)
    }
}

struct PickerView: View {
    let players: [Player]
    let savedID: String?
    let launch: Bool
    let select: (Player) -> Void
    let browse: () -> Void
    let selection: Selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 12) {
            Text(tr(launch ? "Open a player and remember it for Play/Pause."
                           : "Play/Pause opens this app when the key is free."))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if !players.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(players.indices, id: \.self) { index in
                                row(index).id(index)
                            }
                        }.padding(5)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: CGFloat(min(players.count, 5) * 44 + 8))
                    .modifier(SettingsGroup())
                    .onChange(of: selection.cursor) { _, value in
                        if let value { proxy.scrollTo(value) }
                    }
                }
            }
            Button(action: browse) {
                Label(tr("Other application…"), systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.glass).controlSize(.large)
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 18)
        .modifier(WindowSurface(width: 364))
    }

    private func row(_ index: Int) -> some View {
        let player = players[index]
        let selected = player.id == savedID
        let highlighted = selection.cursor == index
        return Button { select(player) } label: {
            HStack(spacing: 12) {
                Image(nsImage: player.icon).resizable().frame(width: 30, height: 30)
                Text(player.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                        .font(.system(size: 18)).accessibilityLabel(tr("Current player"))
                } else if highlighted {
                    Image(systemName: launch ? "arrow.up.right" : "return")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).frame(height: 42)
            .background(Color.accentColor.opacity(highlighted ? 0.16 : 0), in: .rect(cornerRadius: 11))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { selection.cursor = index } else if highlighted { selection.cursor = nil }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: highlighted)
    }
}
