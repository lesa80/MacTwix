import AppKit
import Observation
import UtilityCore

@MainActor @Observable
final class Updater {
    private(set) var release: UpdateRelease?
    private(set) var busy = false
    private(set) var status = tr("Check GitHub for updates.")

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored var availabilityChanged: (Bool) -> Void = { _ in }
    var automatic = UserDefaults.standard.object(forKey: "automaticUpdates") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "automaticUpdates")
            schedule()
        }
    }

    func schedule() {
        timer?.invalidate()
        timer = nil
        guard automatic else { return }
        check()
        let daily = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        daily.tolerance = 300
        timer = daily
    }

    private func fetch() async throws -> UpdateRelease? {
        let base = URL(string: "https://github.com/lesa80/MacTwix/releases/latest")!
        guard let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              let number = Bundle.main.infoDictionary?["CFBundleVersion"] as? String, let build = Int(number)
        else { throw URLError(.cannotParseResponse) }
        var request = URLRequest(url: base.appendingPathComponent("download/update.json"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode
        if code == 404 {
            // Releases before the manifest existed can only confirm that we are current.
            request.url = base
            request.httpMethod = "HEAD"
            let (_, latest) = try await URLSession.shared.data(for: request)
            if (latest as? HTTPURLResponse)?.statusCode == 200, let url = latest.url,
               url.host == "github.com", url.deletingLastPathComponent().path == "/lesa80/MacTwix/releases/tag",
               url.lastPathComponent.hasPrefix("v"),
               try !UpdateRelease.newer(String(url.lastPathComponent.dropFirst()), than: current) { return nil }
        }
        guard code == 200, response.url?.scheme == "https", data.count <= 16384 else {
            throw URLError(.badServerResponse)
        }
        return try UpdateRelease.available(in: data, current: current, build: build)
    }

    func check() {
        guard !busy else { return }
        busy = true
        status = tr("Checking GitHub…")
        Task {
            defer { busy = false }
            do {
                release = try await fetch()
                availabilityChanged(release != nil)
                status = release.map { String(format: tr("Version %@ • Restarts MacTwix"), $0.version) }
                    ?? tr("MacTwix is up to date.")
            } catch UpdateRelease.Failure.incompatible {
                release = nil
                availabilityChanged(false)
                status = tr("A newer macOS is required.")
            } catch {
                status = release.map { String(format: tr("Version %@ • Restarts MacTwix"), $0.version) }
                    ?? tr("Could not check GitHub. Try again.")
            }
        }
    }

    func update() {
        guard !busy, let release else { return }
        busy = true
        status = tr("Downloading and verifying…")
        Task {
            defer { busy = false }
            do {
                try await install(release)
                NSApp.terminate(nil)
            } catch {
                self.release = nil
                availabilityChanged(false)
                status = tr("Update failed. Check folder permissions or retry.")
            }
        }
    }

    private func install(_ release: UpdateRelease) async throws {
        let target = Bundle.main.bundleURL
        let parent = target.deletingLastPathComponent()
        let stage = parent.appendingPathComponent(".MacTwix-" + UUID().uuidString)
        let candidate = stage.appendingPathComponent("MacTwix.app")
        guard target.lastPathComponent == "MacTwix.app",
              let script = Bundle.main.path(forResource: "prepare-update", ofType: "sh")
        else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        var handedOff = false
        defer {
            if !handedOff { try? FileManager.default.removeItem(at: stage) }
        }
        try await Task.detached {
            let prepare = Process()
            prepare.executableURL = URL(fileURLWithPath: "/bin/bash")
            prepare.arguments = [script, target.path, stage.path, release.version, release.sha256, String(release.build)]
            try prepare.run()
            prepare.waitUntilExit()
            guard prepare.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
        }.value
        // Exchange both bundles on the same volume, retaining the previous copy until launch.
        let restart = Process()
        restart.executableURL = URL(fileURLWithPath: "/bin/bash")
        restart.arguments = ["-c", """
            while kill -0 "$1" 2>/dev/null; do sleep 0.1; done
            if /usr/bin/open "$2"; then
                /bin/rm -rf "$3"
            elif /bin/mv "$2" "$3/failed.app" && /bin/mv "$3/MacTwix.app" "$2"; then
                /usr/bin/open "$2"
            fi
            """, "MacTwix", String(getpid()), target.path, stage.path]
        guard renamex_np(candidate.path, target.path, UInt32(RENAME_SWAP)) == 0
        else { throw CocoaError(.fileWriteUnknown) }
        do {
            try restart.run()
            handedOff = true
        } catch {
            if renamex_np(candidate.path, target.path, UInt32(RENAME_SWAP)) != 0 { handedOff = true }
            throw error
        }
    }
}
