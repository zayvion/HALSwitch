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
        XCTAssertNil(Release.repository("", "HALSwitch"))
        XCTAssertNil(Release.repository("team", "../repo"))
        XCTAssertTrue(try Release(tag_name: "v1.10.0", body: nil, draft: false, prerelease: false).newer(than: "1.9.0"))
        XCTAssertFalse(try Release(tag_name: "v1.0.0", body: nil, draft: false, prerelease: false).newer(than: "1.9.0"))
        XCTAssertEqual(Version("1.0.0"), Version("v1.0.0"))
        XCTAssertThrowsError(try Release(tag_name: "v2.0.0", body: nil, draft: false, prerelease: true).newer(than: "1.0.0"))
        for value in ["1.2", "v1.2.3-beta", "v1.0.0/other", "2..0", "v1.2.3\n", "-1.2.3"] {
            XCTAssertNil(Version(value))
        }
    }

    /// Verify daily deduplication, manual override and rate limiting.
    func testSchedule() {
        XCTAssertFalse(Release.due(now: 86400, last: 1, retry: 0, manual: false))
        XCTAssertTrue(Release.due(now: 86401, last: 1, retry: 0, manual: false))
        XCTAssertTrue(Release.due(now: 2, last: 1, retry: 0, manual: true))
        XCTAssertFalse(Release.due(now: 2, last: 1, retry: 3, manual: true))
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
