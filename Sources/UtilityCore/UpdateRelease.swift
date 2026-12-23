import Foundation

public struct UpdateRelease: Sendable {
    public let version: String
    public let checksum: String

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let digest: String?
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    public static func available(in data: Data, current: String) throws -> Self? {
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease else { return nil }
        let version = String(release.tag_name.dropFirst())
        let pattern = /[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}/
        guard release.tag_name.first == "v", version.wholeMatch(of: pattern) != nil,
              current.wholeMatch(of: pattern) != nil else { throw URLError(.cannotParseResponse) }
        guard version.compare(current, options: .numeric) == .orderedDescending else { return nil }
        guard let digest = release.assets.first(where: { $0.name == "MacTwix.dmg" })?.digest,
              digest.wholeMatch(of: /sha256:[a-f0-9]{64}/) != nil else { throw URLError(.cannotParseResponse) }
        return Self(version: version, checksum: String(digest.dropFirst(7)))
    }
}
