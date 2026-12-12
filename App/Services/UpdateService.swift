import Security
import SwiftUI

/// Public discovery never uploads device data. Only explicit consent starts the signed installer.
@MainActor final class UpdateService: ObservableObject {
    @Published private(set) var release: Release?
    @Published private(set) var status = ""
    @Published private(set) var checking = false
    @Published private(set) var installing = false
    @Published var prompt: Release?
    @Published var failure: InstallationFailure?

    private let defaults = UserDefaults.standard
    private var schedule = UpdateSchedule()
    private var retry: Double = 0
    private var report = false
    private let repository = UpdateTarget.repository(
        Bundle.main.object(forInfoDictionaryKey: "GITHUB_OWNER") as? String ?? "",
        Bundle.main.object(forInfoDictionaryKey: "GITHUB_REPO") as? String ?? ""
    )
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"

    /// The project homepage is available even before the first release.
    var homepage: URL? {
        guard let repository else { return nil }
        return URL(string: "https://github.com/\(repository)")
    }

    /// Manual recovery stays on this repository's validated tag page.
    var page: URL? {
        guard let repository, let release, Version(release.tag_name) != nil else { return nil }
        return URL(string: "https://github.com/\(repository)/releases/tag/\(release.tag_name)")
    }

    /// One service per process. Reopening the window doesn't restart a cancelled view task.
    func launch() {
        Task { await check(.launch) }
    }

    /// 2026-12-13: Launch checks bypass yesterday's schedule. A concurrent manual request
    /// upgrades the pending check to a visible one without issuing a second network request.
    func check(_ trigger: UpdateSchedule.Trigger = .periodic) async {
        guard !installing else { return }
        let manual = trigger == .manual
        guard let repository else {
            if manual { status = tr("尚未配置发布仓库", "No release repository configured") }
            return
        }
        let now = Date().timeIntervalSince1970
        guard schedule.shouldCheck(trigger, automatic: automatic, now: now,
                                   last: defaults.double(forKey: "last"), retry: retry) else { return }
        if checking {
            report = report || manual
            return
        }
        checking = true
        status = ""
        report = manual
        defer { checking = false }
        do {
            let candidate = try await Release.latest(repository: repository) { request in
                try await URLSession.shared.data(for: request)
            }
            guard automatic || report else { return }
            release = try candidate.newer(than: version) ? candidate : nil
            retry = 0
            defaults.set(Date().timeIntervalSince1970, forKey: "last")
            if let release {
                // A manual result is already visible in About. Never add a second alert over it.
                if schedule.announce(release.tag_name) && !report {
                    prompt = release
                }
            } else {
                prompt = nil
                if report { status = tr("已是最新版本", "Up to date") }
            }
        } catch let error as ReleaseHTTPError {
            retry = Date().timeIntervalSince1970 + 300
            if report {
                status = error.status == 404
                    ? tr("暂无可访问的正式版本", "No accessible stable release")
                    : "GitHub HTTP \(error.status)"
            }
        } catch {
            retry = Date().timeIntervalSince1970 + 60
            if report {
                status = error is URLError ? error.localizedDescription : tr("无法判断版本", "Invalid release metadata")
            }
        }
    }

    /// Do not resume a previously queued notification after the user disables checks.
    private var automatic: Bool {
        defaults.object(forKey: "automatic") as? Bool != false
    }

    /// Pin the version visible at confirmation. Hold the dashboard lock until Sparkle
    /// terminates this application or the installer fails and returns control.
    func install(_ selected: Release) {
        guard !installing, selected.tag_name == release?.tag_name,
              let target = UpdateTarget(bundle: .main, tag: selected.tag_name) else { return }
        prompt = nil
        installing = true
        failure = nil
        Task {
            // On success Sparkle closes this process before this task could return.
            let reason = await Task.detached { Self.runInstaller(target) }.value
            installing = false
            if reason != .cancelled { failure = reason }
        }
    }

    /// Verify the sealed app and nested code before launching the unprivileged installer.
    /// No shell, authorization script or HALSwitchHelper participates in an update.
    private nonisolated static func runInstaller(_ target: UpdateTarget) -> InstallationFailure {
        let host = Bundle.main.bundleURL
        let flags = SecCSFlags(rawValue: kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(host as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess else { return .unverified }
        let process = Process()
        process.executableURL = host.appendingPathComponent(
            "Contents/Helpers/HALSwitchUpdater.app/Contents/MacOS/HALSwitchUpdater"
        )
        process.arguments = [target.tag]
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationReason == .exit else { return .unavailable }
            return InstallationFailure(rawValue: process.terminationStatus) ?? .unavailable
        } catch {
            NSLog("HALSwitch could not launch its installer: %@", error.localizedDescription)
            return .unavailable
        }
    }
}
