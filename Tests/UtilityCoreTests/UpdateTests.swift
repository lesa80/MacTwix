import Foundation
import Testing
@testable import UtilityCore

@Test func stableUpdates() throws {
    let hash = String(repeating: "a", count: 64)
    func parse(_ tag: String, digest: String = hash, draft: Bool = false, preview: Bool = false) throws -> UpdateRelease? {
        let json = """
        {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(preview),
         "assets":[{"name":"MacTwix.dmg","digest":"sha256:\(digest)"}]}
        """
        return try UpdateRelease.available(in: Data(json.utf8), current: "2.0.9")
    }
    #expect(try parse("v2.0.10")?.checksum == hash)
    #expect(try parse("v2.0.9") == nil)
    #expect(try parse("v2.0.8") == nil)
    #expect(try parse("v3.0.0", draft: true) == nil)
    #expect(try parse("v3.0.0", preview: true) == nil)
    #expect(throws: URLError.self) { try parse("v3.0.0", digest: "abc") }
    #expect(throws: URLError.self) { try parse("v3.0.0/other") }
}
