import SwiftUI

@MainActor @Observable
final class BrowserChoice: NSObject {
    struct Browser: Identifiable {
        let id: String
        let url: URL
        let name: String
        var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }
    }

    private(set) var browsers: [Browser] = []
    private(set) var hidden = Set(UserDefaults.standard.stringArray(forKey: "browser.hidden") ?? [])
    var available: [Browser] { browsers.filter { !hidden.contains($0.id) } }

    func reload() {
        let workspace = NSWorkspace.shared
        let probe = URL(string: "https://example.org")!
        let preferred = workspace.urlForApplication(toOpen: probe)
        let ownID = Bundle.main.bundleIdentifier ?? ""
        let https = handles("https", ownID)
        let http = handles("http", ownID)
        isDefault = https || http
        partial = https != http
        if https && http { changeFailed = false }
        let order = UserDefaults.standard.stringArray(forKey: "browser.order") ?? []
        var seen = Set<String>()
        browsers = workspace.urlsForApplications(toOpen: probe).compactMap { url -> Browser? in
            guard let id = Bundle(url: url)?.bundleIdentifier, id != ownID, id != "app.f8play.F8Play",
                  seen.insert(id).inserted else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            if name.hasSuffix(" for Testing") && !order.contains(id) { hidden.insert(id) }
            return Browser(id: id, url: url, name: name)
        }.sorted {
            let a = order.firstIndex(of: $0.id) ?? Int.max
            let b = order.firstIndex(of: $1.id) ?? Int.max
            if a != b { return a < b }
            if $0.url == preferred || $1.url == preferred { return $0.url == preferred }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        if available.isEmpty, let first = browsers.first { hidden.remove(first.id) }
        if !available.contains(where: { $0.id == primaryID }) {
            if let selected = available.first(where: { $0.url == preferred }) ?? available.first {
                primaryID = selected.id
            }
        }
    }

    func toggle(_ id: String) {
        if hidden.contains(id) { hidden.remove(id) }
        else if available.count > 1 { hidden.insert(id) }
        if let primary { primaryID = primary.id }
        save()
    }

    func move(_ index: Int, by delta: Int) {
        guard browsers.indices.contains(index), browsers.indices.contains(index + delta) else { return }
        browsers.swapAt(index, index + delta)
        save()
    }

    private func save() {
        UserDefaults.standard.set(browsers.map(\.id), forKey: "browser.order")
        UserDefaults.standard.set(Array(hidden), forKey: "browser.hidden")
    }

    private(set) var isDefault = false
    private(set) var partial = false
    private(set) var changing = false
    private(set) var changeFailed = false
    var always = UserDefaults.standard.bool(forKey: "browser.always") {
        didSet { UserDefaults.standard.set(always, forKey: "browser.always") }
    }
    var primaryID = UserDefaults.standard.string(forKey: "browser.primary") ?? "" {
        didSet { UserDefaults.standard.set(primaryID, forKey: "browser.primary") }
    }
    var primary: Browser? { available.first { $0.id == primaryID } ?? available.first }

    private func handles(_ scheme: String, _ id: String) -> Bool {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(string: scheme + "://example.org")!)
        else { return false }
        return Bundle(url: app)?.bundleIdentifier == id
    }

    func toggleDefault() {
        guard !changing, let primary, let ownID = Bundle.main.bundleIdentifier else { return }
        let destination = isDefault ? primary.url : Bundle.main.bundleURL
        let id = isDefault ? primary.id : ownID
        changing = true
        changeFailed = false
        Task {
            defer { reload(); changing = false }
            do {
                for scheme in ["https", "http"] where !handles(scheme, id) {
                    try await NSWorkspace.shared.setDefaultApplication(at: destination, toOpenURLsWithScheme: scheme)
                }
            } catch { changeFailed = true }
        }
    }

    func route(_ urls: [URL], option: Bool) {
        let links = urls.filter {
            ["http", "https"].contains($0.scheme?.lowercased()) && $0.host?.isEmpty == false
        }
        guard let first = links.first else { return }
        reload()
        guard let primary else { NSSound.beep(); return }
        if always || option {
            let panel = NSMenu()
            panel.autoenablesItems = false
            let title = links.count == 1 ? (first.host ?? "") : String(format: tr("%d links"), links.count)
            panel.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
            panel.addItem(.separator())
            for browser in available {
                let item = panel.addItem(withTitle: browser.name, action: #selector(openLink(_:)), keyEquivalent: "")
                let image = browser.icon.copy() as? NSImage
                image?.size = NSSize(width: 24, height: 24)
                item.image = image
                item.target = self
                item.representedObject = [browser.url] + links
            }
            NSApp.activate(ignoringOtherApps: true)
            panel.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        } else {
            open(links, in: primary.url)
        }
    }

    @objc private func openLink(_ sender: NSMenuItem) {
        guard let urls = sender.representedObject as? [URL], let browser = urls.first else { return }
        open(Array(urls.dropFirst()), in: browser)
    }

    private func open(_ urls: [URL], in browser: URL) {
        guard let id = Bundle(url: browser)?.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              available.contains(where: { $0.id == id }) else { return }
        NSWorkspace.shared.open(urls, withApplicationAt: browser, configuration: .init()) { _, error in
            if error != nil { DispatchQueue.main.async { NSSound.beep() } }
        }
    }
}

struct BrowserSettings: View {
    let choice: BrowserChoice
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: back) { Label(tr("Back"), systemImage: "chevron.left") }.buttonStyle(.link)
            Text(tr("Browsers")).font(.system(size: 24, weight: .semibold))
            Text(tr("Choose which browsers appear and in what order.")).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(choice.browsers.enumerated()), id: \.element.id) { i, browser in
                        if i > 0 { Divider() }
                        HStack(spacing: 8) {
                            Image(nsImage: browser.icon).resizable().frame(width: 30, height: 30)
                            Text(browser.name).lineLimit(1)
                            Spacer()
                            Button { choice.move(i, by: -1) } label: { Image(systemName: "chevron.up") }
                                .disabled(i == 0).accessibilityLabel(tr("Move up"))
                            Button { choice.move(i, by: 1) } label: { Image(systemName: "chevron.down") }
                                .disabled(i + 1 == choice.browsers.count).accessibilityLabel(tr("Move down"))
                            Toggle(browser.name, isOn: Binding(get: { !choice.hidden.contains(browser.id) },
                                set: { _ in choice.toggle(browser.id) })).labelsHidden().toggleStyle(.switch)
                                .disabled(!choice.hidden.contains(browser.id) && choice.available.count == 1)
                        }.frame(height: 54)
                    }
                }.padding(.horizontal, 14)
            }.modifier(SettingsGroup())
        }.padding(24)
    }
}
