import Foundation
import Testing
@testable import UtilityCore

@Test func stableUpdates() throws {
    let hash = String(repeating: "a", count: 64)
    func parse(_ version: String, digest: String = hash, build: Int = 29, os: String = "26.0") throws -> UpdateRelease? {
        let json = """
        {"version":"\(version)","build":\(build),"sha256":"\(digest)","minimumOS":"\(os)"}
        """
        return try UpdateRelease.available(in: Data(json.utf8), current: "2.0.9", build: 28,
            os: OperatingSystemVersion(majorVersion: 26, minorVersion: 1, patchVersion: 0))
    }
    #expect(try parse("2.0.10")?.sha256 == hash)
    #expect(try parse("2.0.9") == nil)
    #expect(try parse("2.0.8") == nil)
    #expect(throws: UpdateRelease.Failure.self) { try parse("3.0.0", os: "26.1.1") }
    #expect(throws: URLError.self) { try parse("3.0.0", digest: "abc") }
    #expect(throws: URLError.self) { try parse("3.0.0/other") }
    #expect(throws: URLError.self) { try parse("3.0.0", build: 28) }
    #expect(throws: URLError.self) { try parse("3.0.0-beta") }
}
