import Foundation
import CryptoKit

/// Stable identifiers are derived locally. Only confirmation hashes go to the worker.
struct Driver: Identifiable, Equatable {
    let file: String
    let bundle: String
    let version: String
    var endpoints: [Endpoint]
    var stored = false
    var pending = false
    var audioFactory = false
    var needsRepair = false
    var installed = true
    var block: Block?
    var team = ""
    var digest = ""
    var transaction: UUID?
    var changed: Date?
    var metadataBackup: UUID?

    /// Recovery is offered only on the original installed package after a repair.
    var canRevertRepair: Bool {
        metadataBackup != nil && installed && !stored && !needsRepair && block == nil
    }

    var id: String { Self.key(file) }
    var name: String { endpoints.first?.name ?? String(file.dropLast(7)) }

    /// 2026-12-14: Match verified plug-in identities only. A vendor can ship several
    /// unrelated apps, so neither a team nor an endpoint name alone identifies a host.
    var knownHost: (identifier: String, filenames: [String])? {
        switch (bundle, team) {
        case ("audio.existential.ToDeskOutputDriver2ch", "KM56KD59W4"):
            return ("com.youqu.todesk.mac", ["ToDesk.app"])
        case ("com.oray.sunlogin.MacVirtualAudioDevice", "ZBNMDRTU32"):
            return ("com.oray.sunlogin.macclient", ["AweSun.app", "SunloginClient.app"])
        default:
            return nil
        }
    }

    /// Only label the whole driver hidden when every live endpoint is hidden.
    var hiddenOnly: Bool {
        installed && !stored && !pending && !endpoints.isEmpty && endpoints.allSatisfy { $0.hidden == true }
    }

    /// Bind the confirmation to the package, operation, device list and previous change.
    var token: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let encoded = (try? encoder.encode(endpoints))?.base64EncodedString() ?? ""
        let values = [id, digest, team, encoded, transaction?.uuidString ?? "",
                      String(stored), String(needsRepair), String(audioFactory), metadataBackup?.uuidString ?? ""]
        return Self.key(values.joined(separator: "|"))
    }

    /// Fixed-length safe record names also avoid collisions between display names.
    static func key(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Validate the AudioServerPlugIn factory declared in the vendor-signed plist.
    /// The type identifies a HAL plug-in, not the nature of any disconnected hardware.
    static func declaresAudioFactory(_ plist: NSDictionary) -> Bool {
        guard plist["CFBundlePackageType"] as? String == "BNDL",
              plist["IOKitPersonalities"] == nil, plist["OSBundleLibraries"] == nil,
              let types = plist["CFPlugInTypes"] as? [String: [String]], types.count == 1,
              let type = types.first, type.key.uppercased() == "443ABAB8-E7B3-491A-B985-BEB9187030DB",
              !type.value.isEmpty,
              let factories = plist["CFPlugInFactories"] as? [String: String] else { return false }
        return type.value.allSatisfy { id in
            UUID(uuidString: id) != nil && factories[id]?.isEmpty == false
        }
    }

    /// Never let a single virtual endpoint authorize moving a mixed driver.
    func restriction(in inventory: Inventory) -> Block? {
        if inventory.duplicates.contains(bundle) { return .ambiguous }
        if inventory.hardwareProviders.contains(bundle) { return .mixed }
        if !inventory.dependenciesKnown || inventory.visible.isEmpty { return .unknown }
        if endpoints.isEmpty { return audioFactory ? nil : .host }
        if endpoints.contains(where: { !$0.virtual || (!$0.input && !$0.output) }) { return .mixed }
        if endpoints.contains(where: { $0.primary }) { return .primary }
        if endpoints.contains(where: { $0.grouped }) { return .grouped }
        if endpoints.contains(where: { $0.busy }) { return .busy }
        return nil
    }
}

/// Reasons for refusing a change are separate from observed on/off state.
enum Block: String, Error {
    case host, mixed, busy, primary, grouped, unknown, ambiguous
    case metadata, unsafe, unsigned, conflict, missing, damaged, stale, permission, helper, restart
    case cancelled, locked, volume, rolledBack
}

/// Durable write-ahead journal. An interrupted rename is reconciled against both directories.
struct Record: Codable {
    let file: String
    let bundle: String
    let version: String
    let endpoints: [Endpoint]
    let team: String
    let digest: String
    let disable: Bool
    let transaction: UUID
    let date: Date
    var committed: Bool
    var metadataBackup: UUID?
    let previousTransaction: UUID?
    let previousDate: Date?

    /// Capture everything needed to verify the original package during recovery.
    init(_ driver: Driver) {
        file = driver.file
        bundle = driver.bundle
        version = driver.version
        endpoints = driver.endpoints
        team = driver.team
        digest = driver.digest
        disable = !driver.stored
        transaction = UUID()
        date = Date()
        committed = false
        metadataBackup = driver.needsRepair ? transaction : driver.metadataBackup
        previousTransaction = driver.transaction
        previousDate = driver.changed
    }
}
