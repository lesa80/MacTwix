import SwiftUI

@MainActor @Observable
final class ExceptionList {
    var rows: [AutoQuit.Entry] = []
    var loading = true
    var revision = 0
}

struct QuitExceptions: View {
    let autoQuit: AutoQuit
    let list: ExceptionList
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(action: back) { Label(tr("Quit apps"), systemImage: "chevron.left") }
                    .buttonStyle(.link)
                Spacer()
                Button { list.revision += 1 } label: {
                    Label(tr("Refresh"), systemImage: "arrow.clockwise")
                }.buttonStyle(.link).disabled(list.loading)
            }
            Text(tr("Exceptions")).font(.system(size: 24, weight: .semibold))
            Text(tr("Turn on an exception to keep the app running after its last window closes. Applies to all its windows."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(list.rows) { row in
                        if row.id != list.rows.first?.id { Divider() }
                        HStack(spacing: 10) {
                            if let icon = row.icon {
                                Image(nsImage: icon).resizable().frame(width: 32, height: 32)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(row.name).fontWeight(.medium).lineLimit(1)
                                if row.windows.isEmpty {
                                    Text(tr("No open windows")).foregroundStyle(.secondary).font(.caption)
                                } else {
                                    ForEach(row.windows.indices, id: \.self) { i in
                                        Text(row.windows[i]).font(.caption).foregroundStyle(.secondary)
                                            .lineLimit(1).truncationMode(.middle).help(row.windows[i])
                                    }
                                }
                            }
                            Spacer()
                            Toggle(row.name, isOn: Binding(
                                get: { autoQuit.exceptions[row.id] != nil },
                                set: { autoQuit.setExcluded($0, entry: row) }
                            )).labelsHidden().toggleStyle(.switch)
                        }.padding(.vertical, 10)
                    }
                }.padding(.horizontal, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(SettingsGroup())
            .overlay {
                if list.loading { ProgressView().controlSize(.small) }
                else if list.rows.isEmpty { Text(tr("No available windows")).foregroundStyle(.secondary) }
            }
        }
        .padding(24)
        .task(id: list.revision) {
            list.loading = true
            let result = await autoQuit.entries()
            if !Task.isCancelled { list.rows = result; list.loading = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            list.revision += 1
        }
    }
}
