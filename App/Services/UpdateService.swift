import SwiftUI

/// Ordinary user process only. No driver data is attached to release requests.
@MainActor final class UpdateService: ObservableObject {
    @Published var release: Release?
    @Published var status = ""
    @Published var checking = false
    private let defaults = UserDefaults.standard
    private var report = false
    private let repository = Release.repository(
        Bundle.main.object(forInfoDictionaryKey: "GITHUB_OWNER") as? String ?? "",
        Bundle.main.object(forInfoDictionaryKey: "GITHUB_REPO") as? String ?? ""
    )
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"

    /// The project homepage is available even before the first release.
    var homepage: URL? {
        guard let repository else { return nil }
        return URL(string: "https://github.com/\(repository)")
    }

    /// Build links from the configured repository and validated stable tag only.
    var page: URL? {
        guard let repository, let release, Version(release.tag_name) != nil else { return nil }
        return URL(string: "https://github.com/\(repository)/releases/tag/\(release.tag_name)")
    }

    /// Preserve the reason for automatic backoff so a manual check can explain it.
    private func backoff(until date: Double, reason: String) {
        defaults.set(date, forKey: "nextAttempt")
        defaults.set(reason, forKey: "lastFailure")
        if report { status = reason }
    }

    /// Coalesce concurrent user and timer requests. Only valid responses advance last success.
    func check(manual: Bool = false) async {
        guard manual || defaults.object(forKey: "automatic") as? Bool != false else { return }
        guard let repository, let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            if manual { status = tr("尚未配置发布仓库", "No release repository configured") }
            return
        }
        if checking {
            report = report || manual
            return
        }
        let now = Date().timeIntervalSince1970
        guard Release.due(now: now, last: defaults.double(forKey: "last"),
                          retry: defaults.double(forKey: "nextAttempt"), manual: manual) else {
            if manual {
                status = defaults.string(forKey: "lastFailure") ?? tr("请稍后再试", "Try again later")
            }
            return
        }
        checking = true
        report = manual
        defer { checking = false }
        do {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw Block.unknown }
            if http.statusCode == 403 || http.statusCode == 429 {
                let reset = Double(http.value(forHTTPHeaderField: "X-RateLimit-Reset") ?? "") ?? 0
                let wait = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
                backoff(until: max(reset, now + wait),
                        reason: tr("GitHub 请求受限，请稍后再试", "GitHub rate limit reached. Try later"))
                return
            }
            guard http.statusCode == 200 else {
                let reason = http.statusCode == 404
                    ? tr("暂无可访问的正式版本", "No accessible stable release")
                    : "GitHub HTTP \(http.statusCode)"
                backoff(until: now + 300, reason: reason)
                return
            }
            let candidate = try JSONDecoder().decode(Release.self, from: data)
            release = try candidate.newer(than: version) ? candidate : nil
            defaults.removeObject(forKey: "lastFailure")
            defaults.removeObject(forKey: "nextAttempt")
            defaults.set(Date().timeIntervalSince1970, forKey: "last")
            status = release == nil && report ? tr("已是最新版本", "Up to date") : ""
        } catch {
            let reason = error is URLError ? error.localizedDescription : tr("无法判断版本", "Invalid release metadata")
            backoff(until: now + 60, reason: reason)
        }
    }
}
