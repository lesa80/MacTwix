import AppKit
import Observation
import UtilityCore

@MainActor @Observable
final class Updater {
    private(set) var release: UpdateRelease?
    private(set) var busy = false
    private(set) var status = tr("Check GitHub for updates.")

    func perform() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            if let release {
                status = tr("Downloading and verifying…")
                do {
                    try await install(release)
                    NSApp.terminate(nil)
                } catch {
                    self.release = nil
                    status = tr("Update failed. Check folder permissions or retry.")
                }
                return
            }
            status = tr("Checking GitHub…")
            do {
                let url = URL(string: "https://api.github.com/repos/lesa80/MacTwix/releases/latest")!
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                request.setValue("MacTwix", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
                else { throw URLError(.badServerResponse) }
                release = try UpdateRelease.available(in: data, current: current)
                status = release.map { String(format: tr("Version %@ • Restarts MacTwix"), $0.version) }
                    ?? tr("MacTwix is up to date.")
            } catch {
                status = tr("Could not check GitHub. Try again.")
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
            prepare.arguments = [script, target.path, stage.path, release.version, release.checksum]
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
