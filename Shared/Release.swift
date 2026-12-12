import Foundation

/// Parse only stable three-part tags, also safe as a single HTTPS path component.
struct Version: Comparable {
    private let numbers: [Int]

    /// Reject overflow, whitespace, prerelease tags and incomplete versions.
    init?(_ text: String) {
        let value = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } })
        else { return nil }
        numbers = parts.compactMap { Int($0) }
        if numbers.count != 3 { return nil }
    }

    /// Compare numeric components instead of alphabetic tag ordering.
    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.numbers.lexicographicallyPrecedes(rhs.numbers)
    }
}

/// Only display release notes as text. Ignore links from the response.
struct Release: Decodable {
    let tag_name: String
    let body: String?
    let draft: Bool
    let prerelease: Bool

    /// A missing configuration disables all network activity.
    static func repository(_ owner: String, _ name: String) -> String? {
        guard [owner, name].allSatisfy({
            $0.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil
        }) else { return nil }
        return owner + "/" + name
    }

    /// Invalid metadata must not be reported as a successful check.
    func newer(than current: String) throws -> Bool {
        guard !draft, !prerelease, let remote = Version(tag_name), let local = Version(current)
        else { throw Block.unknown }
        return remote > local
    }

    /// Manual checks bypass the daily schedule, but must still observe server backoff.
    static func due(now: Double, last: Double, retry: Double, manual: Bool) -> Bool {
        now >= retry && (manual || last == 0 || now - last >= 86400)
    }
}
