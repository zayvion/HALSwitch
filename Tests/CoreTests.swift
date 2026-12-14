import XCTest
#if SWIFT_PACKAGE
@testable import HALSwitchCore
#endif

/// Exercise real exclusive renames in disposable directories, never the system HAL path.
final class CoreTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!
    private var vault: Vault!
    private let file = "Unlisted.driver"
    private let bundle = "example.unknown"
    private var active: URL { vault.hal.appendingPathComponent(file) }
    private var saved: URL { vault.home.appendingPathComponent("Disabled/" + file) }

    /// Substitute a deterministic identity check for the unsigned test fixture.
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        vault = Vault(hal: root.appendingPathComponent("HAL"), home: root.appendingPathComponent("Shelf"),
                      validate: { _, _ in }, inspect: { url, _ in
            let content = try Data(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
            return ("TEST", Driver.key(content.base64EncodedString()))
        })
        try install()
    }

    /// Clean only this test's generated fixture.
    override func tearDownWithError() throws {
        try fm.removeItem(at: root)
    }

    /// Simulate a vendor install, including a conflicting version.
    private func install() throws {
        let contents = active.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": bundle],
                                                       format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
    }

    /// Same display name, distinct stable IDs and opposite directions.
    private func endpoint(_ uid: String, virtual: Bool = true, busy: Bool = false,
                          primary: Bool = false, grouped: Bool = false) -> Endpoint {
        Endpoint(uid: uid, name: "Device", input: uid == "a", output: uid != "a",
                 virtual: virtual, busy: busy, primary: primary, grouped: grouped)
    }

    private var live: Inventory {
        Inventory(devices: [bundle: [endpoint("a"), endpoint("b")]], visible: ["a", "b", "other"])
    }
    private var quiet: Inventory { Inventory(visible: ["other"]) }

    /// Hidden devices still participate in the worker’s busy check and confirmation.
    func testHiddenDriverSafety() throws {
        var device = endpoint("hidden")
        device.hidden = true
        var inventory = quiet
        inventory.devices[bundle] = [device]
        let row = try XCTUnwrap(vault.list(inventory).first)
        XCTAssertTrue(row.hiddenOnly)
        XCTAssertNil(row.block)
        XCTAssertFalse(inventory.visible.contains(device.uid))

        var busy = endpoint("hidden", busy: true)
        busy.hidden = true
        inventory.devices[bundle] = [busy]
        let used = try XCTUnwrap(vault.list(inventory).first)
        XCTAssertEqual(used.block, .busy)
        XCTAssertNotEqual(used.token, row.token)

        inventory.devices[bundle] = [device, endpoint("other")]
        XCTAssertFalse(try XCTUnwrap(vault.list(inventory).first).hiddenOnly)
        var stored = row
        stored.stored = true
        XCTAssertFalse(stored.hiddenOnly)
    }

    /// Old journals omit the optional visibility flag and must remain restorable.
    func testLegacyEndpointVisibility() throws {
        let original = endpoint("legacy")
        let data = try JSONEncoder().encode(original)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("hidden"))
        XCTAssertEqual(try JSONDecoder().decode(Endpoint.self, from: data), original)
    }

    /// A driver may be installed without currently exporting a device.
    private func installIdleDriver() throws {
        let factory = UUID().uuidString
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundle,
            "CFBundlePackageType": "BNDL",
            "CFPlugInTypes": ["443ABAB8-E7B3-491A-B985-BEB9187030DB": [factory]],
            "CFPlugInFactories": [factory: "Driver_Create"]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: active.appendingPathComponent("Contents/Info.plist"))
    }

    /// Verify an idle installation, the still-loaded interval and the restored path.
    func testInstalledWithoutActiveEndpoint() throws {
        try installIdleDriver()
        var loaded = quiet
        loaded.devices[bundle] = []
        let row = try vault.list(loaded)[0]
        XCTAssertTrue(row.installed)
        XCTAssertTrue(row.endpoints.isEmpty)
        XCTAssertNil(row.block)
        XCTAssertNil(try vault.list(quiet)[0].block)
        let initial = try fm.attributesOfItem(atPath: active.path)
        try vault.change(token: row.token, disable: true) { loaded }
        XCTAssertTrue(try vault.list(loaded)[0].pending)
        let saved = try vault.list(quiet)[0]
        XCTAssertTrue(saved.stored)
        XCTAssertFalse(saved.installed)
        XCTAssertFalse(saved.pending)
        try vault.change(token: saved.token, disable: false) { self.quiet }
        let restored = try vault.list(quiet)[0]
        XCTAssertTrue(restored.installed)
        XCTAssertEqual(restored.digest, row.digest)
        XCTAssertNil(restored.block)
        let final = try fm.attributesOfItem(atPath: active.path)
        for key in [FileAttributeKey.systemFileNumber, .ownerAccountID, .groupOwnerAccountID, .posixPermissions] {
            XCTAssertEqual(initial[key] as? NSNumber, final[key] as? NSNumber)
        }
    }

    /// A device appearing during authorization or a hardware box invalidates the request.
    func testIdleSelectionCannotOverrideHardwareOrNewEndpoints() throws {
        try installIdleDriver()
        let row = try vault.list(quiet)[0]
        var hardware = quiet
        hardware.hardwareProviders.insert(bundle)
        XCTAssertEqual(try vault.list(hardware)[0].block, .mixed)
        XCTAssertThrowsError(try vault.change(token: row.token, disable: true) { hardware })
        XCTAssertThrowsError(try vault.change(token: row.token, disable: true) { self.live })
        XCTAssertTrue(fm.fileExists(atPath: active.path))
    }

    /// A generic disable and the two permission operations cannot substitute for one another.
    func testPermissionRepairNeedsSeparateConsent() throws {
        let clean = try vault.list(live)[0]
        var candidate = clean
        candidate.needsRepair = true
        XCTAssertNotEqual(clean.token, candidate.token)
        XCTAssertThrowsError(try ChangeRequest(rows: [candidate]))
        XCTAssertEqual(try ChangeRequest(rows: [candidate], approveRepair: true).action, .repairAndDisable)
        XCTAssertThrowsError(try ChangeRequest(rows: [clean], revertRepair: true))
        let unexpected = try ChangeRequest(arguments: ["repairAndDisable", clean.token])
        XCTAssertEqual(try vault.perform(unexpected) { self.live }, "metadata")
        var restored = clean
        restored.metadataBackup = UUID()
        XCTAssertTrue(restored.canRevertRepair)
        XCTAssertEqual(try ChangeRequest(rows: [restored], revertRepair: true).action, .revertRepair)
        restored.stored = true
        XCTAssertThrowsError(try ChangeRequest(rows: [restored], revertRepair: true))
    }

    /// If verification fails after restore, the exact package must remain recoverable.
    func testRestoreRollsBackWhenVerificationFails() throws {
        try vault.change(token: vault.list(live)[0].token, disable: true) { self.live }
        let disabled = try vault.list(quiet)[0]
        let failing = Vault(hal: vault.hal, home: vault.home, validate: vault.validate, inspect: { url, bundle in
            if url.path == self.active.path { throw Block.unsigned }
            return try self.vault.inspect(url, bundle)
        })
        let request = try ChangeRequest(rows: [disabled])
        XCTAssertEqual(try failing.perform(request) { self.quiet }, "rolledBack")
        XCTAssertTrue(fm.fileExists(atPath: saved.path))
        XCTAssertFalse(fm.fileExists(atPath: active.path))
        let retry = try vault.list(quiet)[0]
        XCTAssertNil(retry.block)
        try vault.change(token: retry.token, disable: false) { self.quiet }
        XCTAssertEqual(try vault.list(live)[0].digest, disabled.digest)
    }

    /// A clean Mac can have no third-party HAL directory at all.
    func testNoThirdPartyDirectory() throws {
        try fm.removeItem(at: vault.hal)
        XCTAssertTrue(try vault.list(quiet).isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: vault.home.path))
    }

    /// The move alone is never treated as confirmation of the new audio state.
    func testRoundTripAndPending() throws {
        let driver = try XCTUnwrap(vault.list(live).first)
        XCTAssertEqual(driver.endpoints.count, 2)
        try vault.change(token: driver.token, disable: true) { self.live }
        XCTAssertTrue(try vault.list(live)[0].pending)
        let disabled = try vault.list(quiet)[0]
        XCTAssertTrue(disabled.stored)
        XCTAssertFalse(disabled.pending)
        XCTAssertNotNil(disabled.transaction)
        XCTAssertThrowsError(try vault.change(token: driver.token, disable: true) { self.live })
        try vault.change(token: disabled.token, disable: false) { self.quiet }
        XCTAssertTrue(try vault.list(quiet)[0].pending)
        let restored = try vault.list(live)[0]
        XCTAssertFalse(restored.pending)
        XCTAssertFalse(restored.stored)
        XCTAssertNotEqual(driver.token, restored.token)
        XCTAssertEqual(driver.digest, restored.digest)
    }

    /// A blocked sibling must prevent a whole-bundle operation.
    func testRestrictionsAndStaleConfirmation() throws {
        let token = try vault.list(live)[0].token
        let cases: [(Endpoint, Block)] = [
            (endpoint("b", busy: true), .busy), (endpoint("b", primary: true), .primary),
            (endpoint("b", grouped: true), .grouped), (endpoint("b", virtual: false), .mixed)
        ]
        for (device, reason) in cases {
            var changed = live
            changed.devices[bundle] = [endpoint("a"), device]
            XCTAssertEqual(try vault.list(changed)[0].block, reason)
            XCTAssertThrowsError(try vault.change(token: token, disable: true) { changed })
        }
        XCTAssertEqual(try vault.list(quiet)[0].block, .host)
        XCTAssertTrue(fm.fileExists(atPath: active.path))
    }

    /// Never overwrite a vendor reinstall or silently lose missing records.
    func testConflictAndMissing() throws {
        try vault.change(token: vault.list(live)[0].token, disable: true) { self.live }
        let token = try vault.list(quiet)[0].token
        try install()
        XCTAssertEqual(try vault.list(quiet)[0].block, .conflict)
        XCTAssertThrowsError(try vault.change(token: token, disable: false) { self.quiet })
        XCTAssertTrue(fm.fileExists(atPath: active.path))
        XCTAssertTrue(fm.fileExists(atPath: saved.path))
        try fm.removeItem(at: active)
        try fm.removeItem(at: saved)
        XCTAssertEqual(try vault.list(quiet)[0].block, .missing)
    }

    /// Simulate termination immediately before and after the rename.
    func testInterruptedJournalAndTampering() throws {
        let driver = try vault.list(live)[0]
        try fm.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
        let journal = vault.home.appendingPathComponent(driver.id + ".json")
        try JSONEncoder().encode(Record(driver)).write(to: journal)
        XCTAssertNil(try vault.list(live)[0].transaction)
        try fm.moveItem(at: active, to: saved)
        XCTAssertNotNil(try vault.list(quiet)[0].transaction)
        let url = saved.appendingPathComponent("Contents/Info.plist")
        var data = try Data(contentsOf: url)
        data.append(32)
        try data.write(to: url)
        XCTAssertEqual(try vault.list(quiet)[0].block, .damaged)
    }

    /// Production path checks must not follow symbolic links.
    func testSymlink() throws {
        let link = root.appendingPathComponent("alias")
        try fm.createSymbolicLink(at: link, withDestinationURL: active)
        XCTAssertThrowsError(try Integrity.validate(link))
    }

    /// The worker accepts no paths, empty lists, repeated hashes or mixed operations.
    func testOneShotRequestValidation() throws {
        let row = try XCTUnwrap(vault.list(live).first)
        let request = try ChangeRequest(rows: [row])
        XCTAssertEqual(request.arguments, ["disable", row.token])
        XCTAssertEqual(try ChangeRequest(arguments: request.arguments), request)
        let invalid: [[String]] = [
            [], ["restore"], ["disable", row.token, Driver.key("extra")],
            ["restore", row.token, row.token], ["exec", row.token],
            ["disable", "/tmp/file"], ["restore", row.token + "\n"],
            ["disable", String(repeating: "G", count: 64)]
        ]
        for arguments in invalid {
            XCTAssertThrowsError(try ChangeRequest(arguments: arguments))
        }
        var blocked = row
        blocked.block = .metadata
        XCTAssertThrowsError(try ChangeRequest(rows: [blocked]))
        var stored = row
        stored.stored = true
        XCTAssertThrowsError(try ChangeRequest(rows: [row, stored]))
        XCTAssertFalse(fm.fileExists(atPath: vault.home.path))
    }

    /// A cancelled or denied prompt, a failed integrity check and a lost reply all
    /// need different feedback. None of these responses may report success.
    func testAuthorizationResponses() throws {
        let request = try ChangeRequest(rows: vault.list(live))
        let failures: [(String, Block)] = [
            ("cancelled", .cancelled), ("denied", .permission), ("invalid-helper", .helper),
            ("", .unknown), ("ok,ok", .unknown), ("failed", .unknown)
        ]
        for (text, reason) in failures {
            XCTAssertThrowsError(try request.results(text)) { error in
                XCTAssertEqual(error as? Block, reason)
            }
        }
        XCTAssertEqual(try request.results("ok"), [nil])
        XCTAssertFalse(fm.fileExists(atPath: vault.home.path))
    }

    /// A stale selection cannot be replaced by another driver between review and execution.
    func testRestoreBatchReportsPartialResult() throws {
        try vault.change(token: vault.list(live)[0].token, disable: true) { self.live }
        let stored = try XCTUnwrap(vault.list(quiet).first)
        let request = try ChangeRequest(arguments: ["restore", Driver.key("stale item"), stored.token])
        let reply = try vault.perform(request) { self.quiet }
        XCTAssertEqual(try request.results(reply), [.stale, nil])
        XCTAssertTrue(fm.fileExists(atPath: active.path))
        XCTAssertFalse(fm.fileExists(atPath: saved.path))
    }

    /// Two independently started workers must never enter the journal at the same time.
    func testConcurrentWorkerCannotEnterVault() throws {
        let request = try ChangeRequest(rows: vault.list(live))
        let reply = try vault.perform(request) {
            XCTAssertThrowsError(try self.vault.perform(request) { self.live }) { error in
                XCTAssertEqual(error as? Block, .locked)
            }
            return self.live
        }
        XCTAssertEqual(try request.results(reply), [nil])
        try vault.change(token: vault.list(quiet)[0].token, disable: false) { self.quiet }
        XCTAssertTrue(fm.fileExists(atPath: active.path))
    }

    /// An empty or interrupted rescan must not authorize a file move.
    func testFailedRescanPreservesSource() throws {
        let request = try ChangeRequest(rows: vault.list(live))
        let empty = try vault.perform(request) { Inventory() }
        let failed = try vault.perform(request) { throw AudioService.ReadError.unavailable }
        XCTAssertEqual(try request.results(empty), [.unknown])
        XCTAssertEqual(try request.results(failed), [.unknown])
        XCTAssertTrue(fm.fileExists(atPath: active.path))
        XCTAssertFalse(fm.fileExists(atPath: saved.path))
    }

    /// Reject malformed tags and exclude drafts and previews.
    func testVersionPolicy() throws {
        XCTAssertNil(UpdateTarget.repository("", "HALSwitch"))
        XCTAssertNil(UpdateTarget.repository("team", "../repo"))
        XCTAssertTrue(try Release(tag_name: "v1.10.0", body: nil, draft: false, prerelease: false).newer(than: "1.9.0"))
        XCTAssertFalse(try Release(tag_name: "v1.0.0", body: nil, draft: false, prerelease: false).newer(than: "1.9.0"))
        XCTAssertEqual(Version("1.0.0"), Version("v1.0.0"))
        XCTAssertThrowsError(try Release(tag_name: "v2.0.0", body: nil, draft: false, prerelease: true).newer(than: "1.0.0"))
        for value in ["1.2", "v1.2.3-beta", "v1.0.0/other", "2..0", "v1.2.3\n", "-1.2.3"] {
            XCTAssertNil(Version(value))
        }
    }

    /// Each new process bypasses the daily limit once, including after an offline launch.
    func testLaunchSchedule() {
        for _ in 0..<2 {
            var schedule = UpdateSchedule()
            XCTAssertTrue(schedule.shouldCheck(.launch, automatic: true, now: 2, last: 1, retry: 5))
            XCTAssertFalse(schedule.shouldCheck(.launch, automatic: true, now: 3, last: 1, retry: 0))
            XCTAssertFalse(schedule.shouldCheck(.periodic, automatic: true, now: 86400, last: 1, retry: 0))
            XCTAssertTrue(schedule.shouldCheck(.periodic, automatic: true, now: 86401, last: 1, retry: 0))
            XCTAssertFalse(schedule.shouldCheck(.periodic, automatic: true, now: 4, last: 0, retry: 5))
            XCTAssertTrue(schedule.shouldCheck(.periodic, automatic: true, now: 5, last: 1, retry: 5))
        }
    }

    /// Disabling automatic checks still permits manual checks and an immediate re-enable check.
    func testAutomaticOptOut() {
        var schedule = UpdateSchedule()
        XCTAssertFalse(schedule.shouldCheck(.launch, automatic: false, now: 2, last: 0, retry: 0))
        XCTAssertFalse(schedule.shouldCheck(.periodic, automatic: false, now: 2, last: 0, retry: 0))
        XCTAssertTrue(schedule.shouldCheck(.manual, automatic: false, now: 2, last: 1, retry: 0))
        XCTAssertTrue(schedule.shouldCheck(.enabled, automatic: true, now: 2, last: 1, retry: 0))
    }

    /// A reminder is per version per launch. A timer must not revive a dismissed alert.
    func testUpdateReminder() {
        var schedule = UpdateSchedule()
        XCTAssertTrue(schedule.announce("v1.2.3"))
        XCTAssertFalse(schedule.announce("1.2.3"))
        XCTAssertFalse(schedule.announce("v1.2.4-beta"))
        XCTAssertTrue(schedule.announce("v1.2.4"))
        var nextLaunch = UpdateSchedule()
        XCTAssertTrue(nextLaunch.announce("v1.2.4"))
    }

    /// A valid tag pins both URLs. A downgrade, prerelease or unexpected path can never reach Sparkle.
    func testInstallationTarget() throws {
        let target = try XCTUnwrap(UpdateTarget(owner: "zayvion", name: "HALSwitch", tag: "v1.10.0", installed: "1.9.0"))
        let root = "https://github.com/zayvion/HALSwitch/releases/download/v1.10.0/"
        XCTAssertEqual(target.feed.absoluteString, root + "appcast.xml")
        XCTAssertEqual(target.archive.absoluteString, root + "HALSwitch-1.10.0-universal.dmg")
        XCTAssertEqual(target.version, "1.10.0")
        for tag in ["1.9.0", "v1.8.5", "v1.0.0/other", "2.0.0?url=x", "v2.0.0-beta", ""] {
            XCTAssertNil(UpdateTarget(owner: "team", name: "app", tag: tag, installed: "1.9.0"))
        }
        XCTAssertNil(UpdateTarget(owner: "team@other", name: "app", tag: "2.0.0", installed: "1.0.0"))
    }
}

/// Adapt a single fixture operation to the same request and reply format as the app.
private extension Vault {
    /// Assert that both ends agree on the operation and on the number of results.
    func change(token: String, disable: Bool, scan: () throws -> Inventory) throws {
        let request = try ChangeRequest(arguments: [disable ? "disable" : "restore", token])
        let reply = try perform(request, scan: scan)
        if let reason = try request.results(reply)[0] { throw reason }
    }
}

/// Exercise local launch history without changing the developer's application preferences.
final class ReleaseNotesHistoryTests: XCTestCase {
    /// 2026-12-13: Reopening, skipping releases and rolling back must preserve the highest seen version.
    func testPresentationAcrossLaunches() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = ReleaseNotesHistory(defaults: defaults)
        XCTAssertFalse(history.shouldPresent("—"))
        XCTAssertTrue(history.shouldPresent("0.1.2"))
        history.didPresent("0.1.2")

        let reopened = ReleaseNotesHistory(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertFalse(reopened.shouldPresent("0.1.2"))
        XCTAssertTrue(reopened.shouldPresent("0.1.10"))
        reopened.didPresent("0.1.10")
        XCTAssertFalse(reopened.shouldPresent("0.1.3"))
        reopened.didPresent("0.1.3")
        XCTAssertFalse(reopened.shouldPresent("0.1.10"))
        XCTAssertTrue(reopened.shouldPresent("1.0.0"))
    }
}

/// Simulate the public update sources without depending on an active Pages deployment.
final class ReleaseFeedTests: XCTestCase {
    private let repository = "zayvion/HALSwitch"

    /// A valid feed provides notes and completes without contacting GitHub Releases.
    func testStaticFeed() async throws {
        let release = try await Release.latest(repository: repository) { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.absoluteString, "https://zayvion.github.io/HALSwitch/version.json")
            let json = #"{"tag_name":"v1.2.3","draft":false,"prerelease":false,"body":"notes"}"#
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), response)
        }
        XCTAssertEqual(release.body, "notes")
        XCTAssertTrue(try release.newer(than: "1.2.2"))
    }

    /// Reject preview data and recover through the public stable release redirect.
    func testPreviewFallback() async throws {
        let release = try await Release.latest(repository: repository) { request in
            if request.httpMethod == "GET" {
                let json = #"{"tag_name":"v2.0.0","draft":false,"prerelease":true}"#
                return (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            XCTAssertEqual(request.httpMethod, "HEAD")
            XCTAssertEqual(request.url?.absoluteString, "https://github.com/zayvion/HALSwitch/releases/latest")
            let tag = URL(string: "https://github.com/zayvion/HALSwitch/releases/tag/v1.0.0")!
            return (Data(), HTTPURLResponse(url: tag, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertEqual(release.tag_name, "v1.0.0")
        XCTAssertNil(release.body)
    }

    /// A timeout followed by a foreign redirect cannot establish a valid release.
    func testRejectForeignRedirect() async throws {
        do {
            _ = try await Release.latest(repository: repository) { request in
                if request.httpMethod == "GET" {
                    throw URLError(.timedOut)
                }
                let url = URL(string: "https://github.com/other/HALSwitch/releases/tag/v3.0.0")!
                return (Data(), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            XCTFail("Unexpected release")
        } catch Block.unknown {
            // Expected when the final URL belongs to another repository.
        }
    }
}

/// 2026-12-14: Only a supported plug-in signed by the expected vendor may change a row.
final class HostMappingTests: XCTestCase {
    /// Both installed and stored devices use identity, even without live audio endpoints.
    func testKnownApplications() {
        let toDesk = Driver(file: "A.driver", bundle: "audio.existential.ToDeskOutputDriver2ch",
                            version: "1", endpoints: [], stored: true, team: "KM56KD59W4")
        let oray = Driver(file: "B.driver", bundle: "com.oray.sunlogin.MacVirtualAudioDevice",
                          version: "1", endpoints: [], team: "ZBNMDRTU32")
        XCTAssertEqual(toDesk.knownHost?.identifier, "com.youqu.todesk.mac")
        XCTAssertEqual(oray.knownHost?.identifier, "com.oray.sunlogin.macclient")
    }

    /// A convincing filename, a bundle ID alone or an unrelated app from the same team is insufficient.
    func testUnknownOrMismatchedIdentity() {
        var driver = Driver(file: "ToDesk.driver", bundle: "audio.existential.ToDeskOutputDriver2ch",
                            version: "1", endpoints: [])
        XCTAssertNil(driver.knownHost)
        driver.team = "ZBNMDRTU32"
        XCTAssertNil(driver.knownHost)
        driver = Driver(file: "ToDesk.driver", bundle: "example.unrelated",
                        version: "1", endpoints: [], team: "ZBNMDRTU32")
        XCTAssertNil(driver.knownHost)
        XCTAssertEqual(driver.name, "ToDesk")
    }
}
