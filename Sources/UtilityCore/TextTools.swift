import Foundation

public enum LayoutFix {
    // Same physical keys, including shifted punctuation on Apple's Russian layout.
    private static let latin = #"`1234567890-=qwertyuiop[]\asdfghjkl;'zxcvbnm,./§~!@#$%^&*()_+QWERTYUIOP{}|ASDFGHJKL:"ZXCVBNM<>?±"#
    private static let russian = #"]1234567890-=йцукенгшщзхъёфывапролджэячсмитьбю/>[!"№%:,.;()_+ЙЦУКЕНГШЩЗХЪЁФЫВАПРОЛДЖЭЯЧСМИТЬБЮ?<"#
    private static let toRussian = Dictionary(uniqueKeysWithValues: zip(latin, russian))
    private static let toLatin = Dictionary(uniqueKeysWithValues: zip(russian, latin))

    // Accessibility reports UTF-16 offsets, including for text before the word.
    public static func word(in text: String, at offset: Int) -> NSRange? {
        guard offset >= 0, offset <= text.utf16.count else { return nil }
        for match in text.matches(of: /[\p{L}\p{M}\p{Nd}_]+/) {
            let span = NSRange(match.range, in: text)
            if span.location > offset { break }
            if NSMaxRange(span) >= offset { return span }
        }
        return nil
    }

    public static func convert(_ input: String) -> String {
        var score = 0
        for c in input where c.isLetter {
            if toRussian[c] != nil { score += 1 }
            if toLatin[c] != nil { score -= 1 }
        }
        let table = score < 0 ? toLatin : toRussian
        return String(input.map { table[$0] ?? $0 })
    }
}

public enum LinkCleaner {
    private static let trackers: Set<String> = [
        "gclid", "dclid", "gbraid", "wbraid", "fbclid", "msclkid", "yclid",
        "ysclid", "ttclid", "twclid", "igshid", "mc_cid", "mc_eid", "_ga", "_gl"
    ]
    private static let protected: Set<String> = [
        "sig", "signature", "token", "access_token", "id_token", "auth", "hmac",
        "key-pair-id", "policy", "hash", "code", "state", "expires", "oauth_signature"
    ]

    // Preserve bytes, order, repeated values and fragments. Never re-encode the URL.
    public static func cleaned(_ input: String) -> String? {
        guard input.utf8.count <= 16384, !input.contains(where: { $0.isWhitespace }),
              let url = URLComponents(string: input, encodingInvalidCharacters: false),
              ["http", "https"].contains(url.scheme?.lowercased()),
              url.host?.isEmpty == false, url.user == nil, url.password == nil,
              let question = input.firstIndex(of: "?") else { return nil }
        let end = input.firstIndex(of: "#") ?? input.endIndex
        guard question < end else { return nil }
        let query = input[input.index(after: question)..<end]
        var kept = [Substring]()
        var changed = false
        for item in query.split(separator: "&", omittingEmptySubsequences: false) {
            guard let name = item.prefix(while: { $0 != "=" }).removingPercentEncoding?.lowercased(),
                  !protected.contains(name), !name.hasPrefix("x-amz-"), !name.hasPrefix("x-goog-")
            else { return nil }
            if name.hasPrefix("utm_") || trackers.contains(name) { changed = true }
            else { kept.append(item) }
        }
        guard changed else { return nil }
        return String(input[..<question]) + (kept.isEmpty ? "" : "?" + kept.joined(separator: "&")) + input[end...]
    }
}
