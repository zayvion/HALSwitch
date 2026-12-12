import AppKit
import Sparkle

/// One explicit approval, one matching signed release. This process never runs audio commands.
@main @MainActor final class UpdateInstaller: NSObject, SPUUpdaterDelegate, SPUUserDriver {
    private let target: UpdateTarget
    private var approved = false
    private var rejection: InstallationFailure?

    /// The parent supplies only a tag, never a path, feed URL or shell command.
    private init(target: UpdateTarget) {
        self.target = target
    }

    /// Only the running enclosing app may launch an install for itself. Reject standalone launches.
    static func main() {
        let hostURL = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard geteuid() != 0, CommandLine.arguments.count == 2,
              let parent = NSRunningApplication(processIdentifier: getppid()),
              parent.bundleURL?.resolvingSymlinksInPath() == hostURL.resolvingSymlinksInPath(),
              let host = Bundle(url: hostURL),
              let target = UpdateTarget(bundle: host, tag: CommandLine.arguments[1])
        else { exit(2) }

        let driver = UpdateInstaller(target: target)
        let updater = SPUUpdater(hostBundle: host, applicationBundle: host, userDriver: driver, delegate: driver)
        do {
            try updater.start()
            updater.checkForUpdates()
            withExtendedLifetime((driver, updater)) {
                RunLoop.main.run()
            }
        } catch {
            NSLog("HALSwitch updater could not start: %@", error.localizedDescription)
        }
        exit(1)
    }

    /// Bind the signed appcast to the release the user saw, even if Latest changes during download.
    func feedURLString(for updater: SPUUpdater) -> String? {
        target.feed.absoluteString
    }

    /// Ignore remote notes. The host already presented plain text and obtained consent.
    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem) -> Bool {
        false
    }

    /// Enforce the same version and archive even for a cached installation from an earlier session.
    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        approved = appcastItem.signingValidationStatus == .succeeded
            && appcastItem.installationType == "application"
            && !appcastItem.isInformationOnlyUpdate
            && appcastItem.displayVersionString == target.version
            && appcastItem.fileURL == target.archive
        if !approved { rejection = .unverified }
        reply(approved ? .install : .dismiss)
    }

    /// Sparkle must verify and extract the DMG before requesting the final relaunch.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        reply(approved ? .install : .dismiss)
    }

    /// All errors return control to the host. Never retry a failed verification with an unsigned file.
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if let rejection { exit(rejection.rawValue) }
        if let error {
            NSLog("HALSwitch update failed: %@", error.localizedDescription)
            exit(Self.failure(error as NSError).rawValue)
        }
        exit(approved ? 0 : InstallationFailure.unavailable.rawValue)
    }

    /// Sparkle can wrap a verification error inside an installation error.
    /// Walk the underlying errors before suggesting any alternative download.
    private static func failure(_ error: NSError) -> InstallationFailure {
        var cause: NSError? = error
        for _ in 0..<8 {
            guard let current = cause else { break }
            if current.domain == SUSparkleErrorDomain, let code = Int32(exactly: current.code) {
                switch SUError(rawValue: code) {
                case .signatureError, .validationError, .insufficientSigningError, .downgradeError:
                    return .unverified
                case .runningFromDiskImageError, .runningTranslocated, .installationWriteNoPermissionError:
                    return .location
                case .installationCanceledError, .installationAuthorizeLaterError:
                    return .cancelled
                default:
                    break
                }
            }
            cause = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .unavailable
    }

    /// The host owns the schedule. The installer never opts into telemetry or future downloads.
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }

    /// The host displays a single progress indicator throughout this short-lived session.
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

    /// External release notes are disabled.
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}

    /// A missing note cannot alter the selected archive.
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    /// A missing or incompatible build is reported by the host when the cycle ends.
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    /// Let Sparkle clean up before returning an error to the parent.
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    /// The explicit action in HALSwitch already approved this download.
    func showDownloadInitiated(cancellation: @escaping () -> Void) {}

    /// The indicator remains indeterminate for unknown or changing file sizes.
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}

    /// Do not mix transfer progress with verification and installation progress.
    func showDownloadDidReceiveData(ofLength length: UInt64) {}

    /// Keep the host locked during archive validation and extraction.
    func showDownloadDidStartExtractingUpdate() {}

    /// The host stays open until Sparkle has a verified replacement.
    func showExtractionReceivedProgress(_ progress: Double) {}

    /// Never force-quit a host that has refused to terminate.
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
                              retryTerminatingApplication: @escaping () -> Void) {}

    /// Allow the installer to finish cleanup after relaunch.
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    /// There is no additional UI owned by the installer.
    func dismissUpdateInstallation() {}
}
