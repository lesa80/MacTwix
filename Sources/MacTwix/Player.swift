import AppKit

@MainActor
struct Player: Identifiable {
    let id: String
    let url: URL
    let name: String
    let icon: NSImage

    init?(url: URL) {
        guard url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
              id != Bundle.main.bundleIdentifier, bundle.executableURL != nil else { return nil }
        self.id = id
        self.url = url
        let displayName = FileManager.default.displayName(atPath: url.path)
        name = displayName.hasSuffix(".app") ? String(displayName.dropLast(4)) : displayName
        icon = NSWorkspace.shared.icon(forFile: url.path)
    }

    static func installed(_ id: String) -> Player? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
              let app = Player(url: url), app.id == id else { return nil }
        return app
    }

    static var saved: Player? {
        let defaults = UserDefaults.standard
        guard let id = defaults.string(forKey: "playerID") else { return nil }
        if let url = defaults.url(forKey: "playerURL"), let app = Player(url: url), app.id == id {
            return app
        }
        return installed(id)
    }

    static func choices(current: Player?) -> [Player] {
        let known = [
            "ru.yandex.desktop.music", "com.spotify.client", "com.apple.Music",
            "org.videolan.vlc", "com.colliderli.iina", "com.apple.podcasts",
            "com.apple.TV", "com.apple.QuickTimePlayerX", "com.tidal.desktop",
            "com.deezer.deezer-desktop", "io.mpv", "com.apple.iTunes",
            "com.roon.Roon", "com.coppertino.Vox", "com.pockethub.pocketcasts"
        ]
        var apps = known.compactMap { installed($0) }
        if let current {
            apps.removeAll { $0.id == current.id }
            apps.insert(current, at: 0)
        }
        return apps
    }

    func save() {
        UserDefaults.standard.set(id, forKey: "playerID")
        UserDefaults.standard.set(url, forKey: "playerURL")
    }

    func open() async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
