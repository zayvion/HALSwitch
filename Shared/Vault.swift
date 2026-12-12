import Foundation

/// The one-shot worker uses fixed system locations. Tests inject isolated directories.
struct Vault {
    let hal: URL
    let home: URL
    let validate: (URL, Bool) throws -> Void
    let inspect: (URL, String) throws -> (team: String, digest: String)
    private var disabled: URL { home.appendingPathComponent("Disabled") }
    private let fm = FileManager.default

    static let system = Vault(
        hal: URL(fileURLWithPath: "/Library/Audio/Plug-Ins/HAL"),
        home: URL(fileURLWithPath: "/Library/Application Support/HALSwitch"),
        validate: Integrity.validate, inspect: Integrity.inspect
    )

    /// lstat distinguishes a missing path from an inaccessible path or a dangling link.
    private func present(_ url: URL) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0 { return true }
        guard errno == ENOENT else { throw Block.unsafe }
        return false
    }

    /// Validate parents before any root write. Never create a missing HAL tree.
    private func checkRoots(allowMissingHAL: Bool = false) throws {
        for root in [hal, home.deletingLastPathComponent()] {
            var path = URL(fileURLWithPath: "/")
            for part in root.pathComponents.dropFirst() {
                path.appendPathComponent(part, isDirectory: true)
                if allowMissingHAL, root == hal, try !present(path) { break }
                try validate(path, true)
            }
        }
        if try present(home) {
            try validate(home, true)
            if try present(disabled) { try validate(disabled, true) }
        }
    }

    /// Load only trusted records. Never use a decoded string as a path before validation.
    private func records() throws -> [String: Record] {
        guard try present(home) else { return [:] }
        var result: [String: Record] = [:]
        for name in try fm.contentsOfDirectory(atPath: home.path) where name.hasSuffix(".json") {
            let url = home.appendingPathComponent(name)
            try validate(url, false)
            let record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: url))
            guard record.file.hasSuffix(".driver"), !record.file.contains("/"),
                  !record.file.utf8.contains(0), name == Driver.key(record.file) + ".json"
            else { throw Block.damaged }
            result[record.file] = record
        }
        return result
    }

    /// Merge observed files and history, keeping missing and conflicting entries visible.
    func list(_ inventory: Inventory) throws -> [Driver] {
        try checkRoots(allowMissingHAL: true)
        let history = try records()
        var files = try present(hal) ? Set(fm.contentsOfDirectory(atPath: hal.path)) : []
        if try present(disabled) { files.formUnion(try fm.contentsOfDirectory(atPath: disabled.path)) }
        files.formUnion(history.keys)
        var rows: [Driver] = []
        for file in files.sorted() where file.hasSuffix(".driver") {
            let active = hal.appendingPathComponent(file)
            let saved = disabled.appendingPathComponent(file)
            let original = try present(active)
            let stored = try present(saved)
            let record = history[file]
            let url = stored ? saved : active
            var row = Driver(file: file, bundle: record?.bundle ?? "", version: record?.version ?? "",
                             endpoints: record?.endpoints ?? [], stored: stored)
            row.installed = original
            do {
                guard original || stored else { throw Block.missing }
                guard !original || !stored else { throw Block.conflict }
                guard !stored || record != nil else { throw Block.damaged }
                try validate(url, true)
                let contents = url.appendingPathComponent("Contents")
                try validate(contents, true)
                let plist = contents.appendingPathComponent("Info.plist")
                var info = stat()
                guard lstat(plist.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                      let properties = NSDictionary(contentsOf: plist),
                      let bundle = properties["CFBundleIdentifier"] as? String, !bundle.isEmpty else { throw Block.unsafe }
                if bundle.hasPrefix("com.apple.") {
                    if record != nil { throw Block.damaged }
                    continue
                }
                let version = properties["CFBundleShortVersionString"] as? String
                    ?? properties["CFBundleVersion"] as? String ?? "—"
                let live = inventory.devices[bundle] ?? []
                row = Driver(file: file, bundle: bundle, version: version,
                             endpoints: stored ? record?.endpoints ?? [] : live, stored: stored)
                row.audioFactory = Driver.declaresAudioFactory(properties)
                row.installed = original
                // A signed metadata-only permission issue can be repaired with separate
                // consent. Never accept weak permissions on a stored copy or executable.
                do {
                    try validate(plist, false)
                } catch {
                    guard original, row.audioFactory else { throw Block.metadata }
                    row.needsRepair = true
                }
                if row.needsRepair {
                    (row.team, row.digest) = try Integrity.candidate(url, bundle: bundle)
                } else {
                    (row.team, row.digest) = try inspect(url, bundle)
                }
                if let record {
                    guard record.bundle == bundle, record.digest == row.digest, record.team == row.team
                    else { throw Block.damaged }
                    // On interruption, the actual location determines whether rename completed.
                    let moved = record.disable == stored
                    guard moved || !record.committed else { throw Block.damaged }
                    row.metadataBackup = record.metadataBackup
                    row.transaction = moved ? record.transaction : record.previousTransaction
                    row.changed = moved ? record.date : record.previousDate
                    let expected = Set(record.endpoints.map(\.uid))
                    if stored {
                        // An idle plug-in may still be loaded in coreaudiod after the file moved.
                        row.pending = !expected.isDisjoint(with: inventory.visible) || !live.isEmpty
                            || (expected.isEmpty && inventory.devices[bundle] != nil)
                    } else if row.transaction != nil && !expected.isSubset(of: Set(live.map(\.uid))) {
                        row.pending = true
                        row.endpoints = record.endpoints
                        guard live.isEmpty, expected.isDisjoint(with: inventory.visible),
                              inventory.dependenciesKnown, expected.isDisjoint(with: inventory.members),
                              !inventory.hardwareProviders.contains(bundle), !inventory.duplicates.contains(bundle)
                        else { throw Block.unknown }
                    }
                }
                if !stored && !row.pending { row.block = row.restriction(in: inventory) }
                if stored, try !present(hal) { row.block = .missing }
            } catch {
                row.block = error as? Block ?? .unsafe
            }
            rows.append(row)
        }
        let groups = Dictionary(grouping: rows, by: \.bundle)
        for index in rows.indices where rows[index].block == nil {
            if groups[rows[index].bundle]?.count != 1 { rows[index].block = .ambiguous }
        }
        return rows
    }

    /// Serialize independent workers from every login session. The kernel releases
    /// the exclusive lock on exit, including a crash during a rename.
    func perform(_ request: ChangeRequest, scan: () throws -> Inventory) throws -> String {
        try checkRoots()
        for folder in [home, disabled] {
            if try !present(folder), mkdir(folder.path, 0o755) != 0, errno != EEXIST {
                throw Block.unsafe
            }
            try validate(folder, true)
        }
        let lock = home.appendingPathComponent(".lock")
        let flags = O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | O_EXLOCK
        let descriptor = open(lock.path, flags, 0o600)
        guard descriptor >= 0 else { throw errno == EWOULDBLOCK ? Block.locked : Block.unsafe }
        defer { close(descriptor) }
        try validate(lock, false)
        var source = stat()
        var destination = stat()
        guard lstat(hal.path, &source) == 0, lstat(disabled.path, &destination) == 0 else {
            throw Block.unsafe
        }
        guard source.st_dev == destination.st_dev else { throw Block.volume }
        return request.tokens.map { token in
            do {
                try move(token: token, action: request.action, scan: scan)
                return "ok"
            } catch {
                return (error as? Block ?? .unknown).rawValue
            }
        }.joined(separator: ",")
    }

    /// Reject stale or newly restricted targets even when the user already confirmed.
    private func move(token: String, action: ChangeRequest.Action, scan: () throws -> Inventory) throws {
        let disable = action != .restore
        let inventory = try scan()
        guard !inventory.visible.isEmpty else { throw Block.unknown }
        guard let row = try list(inventory).first(where: { $0.token == token }),
              row.stored == !disable else { throw Block.stale }
        if let reason = row.block { throw reason }
        if action == .revertRepair {
            guard row.canRevertRepair, var record = try records()[row.file],
                  let backup = record.metadataBackup, backup == row.metadataBackup else { throw Block.stale }
            try Integrity.revertMetadata(for: row, at: hal.appendingPathComponent(row.file),
                                         vault: home, backup: backup)
            record.metadataBackup = nil
            try save(record, at: home.appendingPathComponent(row.id + ".json"))
            return
        }
        guard row.needsRepair == (action == .repairAndDisable) else { throw Block.metadata }
        let guide = home.appendingPathComponent("Recovery.txt")
        if try !present(guide) {
            let note = """
            Quit affected apps. Verify the driver signature and JSON record. Move the intact
            .driver from Disabled back to /Library/Audio/Plug-Ins/HAL as administrator only
            if the original path is empty. Never replace an existing copy. Restart macOS.
            退出相关软件，核对签名与记录。仅在原位置为空时以管理员身份将 Disabled 下的完整
            .driver 移回 /Library/Audio/Plug-Ins/HAL，再重启。遇到冲突请保留两份并联系厂商。
            """
            try Data(note.utf8).write(to: guide, options: .withoutOverwriting)
        }
        let source = (disable ? hal : disabled).appendingPathComponent(row.file)
        let target = (disable ? disabled : hal).appendingPathComponent(row.file)
        let journal = home.appendingPathComponent(row.id + ".json")
        var record = Record(row)
        try save(record, at: journal)
        if row.needsRepair {
            try Integrity.secureMetadata(for: row, at: source, vault: home, backup: record.transaction)
            // The device may have become busy while its metadata was secured.
            var expected = row
            expected.needsRepair = false
            expected.metadataBackup = record.metadataBackup
            guard let current = try list(scan()).first(where: { $0.token == expected.token }),
                  current.block == nil else { throw Block.stale }
        }
        var before = stat()
        guard lstat(source.path, &before) == 0 else { throw Block.missing }
        // RENAME_EXCL is atomic and fails across volumes or on any destination collision.
        guard renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            switch errno {
            case EEXIST: throw Block.conflict
            case EXDEV: throw Block.volume
            default: throw Block.unknown
            }
        }
        // Verify the exact directory, vendor signature and file contents at the
        // destination. Never roll back a package another installer has substituted.
        var after = stat()
        guard lstat(target.path, &after) == 0, before.st_dev == after.st_dev,
              before.st_ino == after.st_ino else { throw Block.damaged }
        do {
            let verified = try inspect(target, row.bundle)
            guard verified.team == row.team, verified.digest == row.digest else { throw Block.damaged }
        } catch {
            // Do not return an unverifiable package to the system loading path.
            if !disable, lstat(target.path, &after) == 0, after.st_dev == before.st_dev,
               after.st_ino == before.st_ino, renamex_np(target.path, source.path, UInt32(RENAME_EXCL)) == 0 {
                throw Block.rolledBack
            }
            throw Block.damaged
        }
        record.committed = true
        try save(record, at: journal)
    }

    /// Flush the journal before moving the original package.
    private func save(_ record: Record, at url: URL) throws {
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.synchronize()
    }
}
