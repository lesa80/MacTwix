import Foundation

public struct UpdateRelease: Decodable, Sendable {
    public let version: String
    public let build: Int
    public let sha256: String
    public let minimumOS: String

    public enum Failure: Error { case incompatible }

    public static func newer(_ version: String, than current: String) throws -> Bool {
        let pattern = /[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}/
        guard version.wholeMatch(of: pattern) != nil, current.wholeMatch(of: pattern) != nil
        else { throw URLError(.cannotParseResponse) }
        return version.compare(current, options: .numeric) == .orderedDescending
    }

    public static func available(in data: Data, current: String, build: Int,
                                 os: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) throws -> Self? {
        let release = try JSONDecoder().decode(Self.self, from: data)
        guard release.sha256.wholeMatch(of: /[a-f0-9]{64}/) != nil, release.build > 0,
              release.minimumOS.wholeMatch(of: /[0-9]{1,4}(\.[0-9]{1,4}){0,2}/) != nil
        else { throw URLError(.cannotParseResponse) }
        guard try newer(release.version, than: current) else { return nil }
        guard release.build > build else { throw URLError(.cannotParseResponse) }
        let components = release.minimumOS.split(separator: ".").compactMap { Int($0) } + [0, 0]
        if [os.majorVersion, os.minorVersion, os.patchVersion].lexicographicallyPrecedes(components.prefix(3)) {
            throw Failure.incompatible
        }
        return release
    }
}
