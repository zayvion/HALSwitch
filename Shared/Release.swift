import Foundation

/// Only display release notes as text. Ignore links from the response.
struct Release: Decodable {
    let tag_name: String
    let body: String?
    let draft: Bool
    let prerelease: Bool

    /// Invalid metadata must not be reported as a successful check.
    func newer(than current: String) throws -> Bool {
        guard !draft, !prerelease, let remote = Version(tag_name), let local = Version(current)
        else { throw Block.unknown }
        return remote > local
    }
}

/// Track the highest displayed marketing version independently of online update checks.
struct ReleaseNotesHistory {
    let defaults: UserDefaults
    private let key = "lastDisplayedReleaseNotesVersion"

    /// 2026-12-13: Ignore rebuilds and downgrades. A fresh profile sees its installed version once.
    func shouldPresent(_ installed: String) -> Bool {
        guard let current = Version(installed) else { return false }
        guard let previous = defaults.string(forKey: key).flatMap(Version.init) else { return true }
        return current > previous
    }

    /// Record only visible sheets, including those opened manually from About.
    func didPresent(_ installed: String) {
        guard shouldPresent(installed) else { return }
        defaults.set(installed, forKey: key)
    }
}

/// Read the static feed first. Neither request consumes anonymous REST API quota.
extension Release {
    /// Accept only stable metadata or a redirect to this repository's exact tag page.
    static func latest(
        repository: String,
        fetch: (URLRequest) async throws -> (Data, URLResponse)
    ) async throws -> Release {
        let parts = repository.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              UpdateTarget.repository(String(parts[0]), String(parts[1])) == repository,
              let feed = URL(string: "https://\(parts[0]).github.io/\(parts[1])/version.json"),
              let latest = URL(string: "https://github.com/\(repository)/releases/latest")
        else { throw Block.unknown }

        // A missing Pages deployment or an invalid manifest must not block update checks.
        let request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        if let (data, response) = try? await fetch(request),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let release = try? JSONDecoder().decode(Release.self, from: data),
           !release.draft, !release.prerelease, Version(release.tag_name) != nil {
            return release
        }

        // URLSession follows redirects. HEAD avoids downloading the release page.
        try Task.checkCancellation()
        var fallback = URLRequest(url: latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 7)
        fallback.httpMethod = "HEAD"
        let (_, response) = try await fetch(fallback)
        guard let http = response as? HTTPURLResponse else { throw Block.unknown }
        guard http.statusCode == 200 else { throw ReleaseHTTPError(status: http.statusCode) }
        guard let url = http.url,
              Version(url.lastPathComponent) != nil,
              url.absoluteString == "https://github.com/\(repository)/releases/tag/\(url.lastPathComponent)"
        else { throw Block.unknown }
        return Release(tag_name: url.lastPathComponent, body: nil, draft: false, prerelease: false)
    }
}

/// Preserve the final HTTP status without treating every access error as a rate limit.
struct ReleaseHTTPError: Error {
    let status: Int
}
