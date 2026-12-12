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

/// Run one check per process launch. The daily window only throttles wake and timer events.
struct UpdateSchedule {
    enum Trigger {
        case launch
        case periodic
        case manual
        case enabled
    }

    private var launched = false
    private var announced: Version?

    /// A manual request works even when the user has disabled automatic network access.
    /// Failed requests only delay background retries. Don't reuse an offline state across launches.
    mutating func shouldCheck(_ trigger: Trigger, automatic: Bool, now: Double, last: Double, retry: Double) -> Bool {
        if trigger == .launch {
            guard !launched else { return false }
            launched = true
        }
        guard automatic || trigger == .manual else { return false }
        guard trigger == .periodic else { return true }
        if retry > 0 { return now >= retry }
        return last == 0 || now - last >= 86400
    }

    /// Later applies only to this process and this version. About always keeps the action available.
    mutating func announce(_ tag: String) -> Bool {
        guard let version = Version(tag), version != announced else { return false }
        announced = version
        return true
    }
}

/// Both processes derive the feed and archive from the same fixed repository and reviewed stable tag.
struct UpdateTarget {
    let tag: String
    let version: String
    let feed: URL
    let archive: URL

    /// 2026-12-13: Never follow a download URL supplied by the unsigned discovery feed.
    init?(bundle: Bundle, tag: String) {
        guard let owner = bundle.object(forInfoDictionaryKey: "GITHUB_OWNER") as? String,
              let name = bundle.object(forInfoDictionaryKey: "GITHUB_REPO") as? String,
              let installed = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { return nil }
        self.init(owner: owner, name: name, tag: tag, installed: installed)
    }

    /// The appcast belongs to a single release so a later publication cannot silently change the selection.
    init?(owner: String, name: String, tag: String, installed: String) {
        guard let remote = Version(tag), let local = Version(installed), remote > local,
              let repository = Self.repository(owner, name) else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let base = "https://github.com/\(repository)/releases/download/\(tag)"
        guard let feed = URL(string: "\(base)/appcast.xml"),
              let archive = URL(string: "\(base)/HALSwitch-\(version)-universal.dmg") else { return nil }
        self.tag = tag
        self.version = version
        self.feed = feed
        self.archive = archive
    }

    /// Unconfigured repositories and path components containing delimiters are never requested.
    static func repository(_ owner: String, _ name: String) -> String? {
        guard [owner, name].allSatisfy({ part in
            !part.isEmpty && part.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
            }
        }) else { return nil }
        return owner + "/" + name
    }
}

/// Exit codes carry only a failure category. Never display arbitrary network or installer output.
enum InstallationFailure: Int32 {
    case unavailable = 1
    case unverified = 2
    case location = 3
    case cancelled = 4
}
