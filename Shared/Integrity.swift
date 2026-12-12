import CryptoKit
import Foundation
import Security

/// Validate packages before either move. Only root-controlled ordinary files are eligible.
enum Integrity {
    /// Reject symlinks, non-root owners, extra ACLs and writable groups other than admin/wheel.
    static func validate(_ url: URL, directory: Bool = true) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0,
              info.st_uid == 0,
              info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG),
              directory || info.st_nlink == 1,
              info.st_mode & 0o002 == 0,
              info.st_mode & 0o020 == 0 || [0, 80].contains(info.st_gid)
        else { throw Block.unsafe }
        try rejectACL(url)
    }

    /// Unexpected extended access can invalidate the POSIX permission checks.
    private static func rejectACL(_ url: URL) throws {
        errno = 0
        if let acl = acl_get_file(url.path, ACL_TYPE_EXTENDED) {
            acl_free(UnsafeMutableRawPointer(acl))
            throw Block.unsafe
        }
        guard errno == ENOENT || errno == 0 else { throw Block.unsafe }
    }

    /// Hash each relative path and its content separately to preserve file boundaries.
    static func inspect(_ root: URL, bundle: String) throws -> (team: String, digest: String) {
        try inspectPackage(root, bundle: bundle, repairCandidate: false)
    }

    /// Read-only assessment of a signed vendor plist with weak POSIX permissions.
    /// Never use this relaxed assessment to authorize a move or a restore.
    static func candidate(_ root: URL, bundle: String) throws -> (team: String, digest: String) {
        try inspectPackage(root, bundle: bundle, repairCandidate: true)
    }

    /// Only ordinary, single-link metadata under protected directories is eligible.
    /// The executable, signature, resources and containing directories stay strict.
    private static func checkCandidate(_ url: URL) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_mode & 0o7002 == 0,
              (1...4_194_304).contains(info.st_size) else { throw Block.metadata }
        try rejectACL(url)
    }

    /// Verify every slice and the signed Info.plist, including the factory declaration.
    private static func inspectPackage(_ root: URL, bundle: String, repairCandidate: Bool) throws -> (String, String) {
        try validate(root)
        var hash = SHA256()
        let plist = root.appendingPathComponent("Contents/Info.plist")
        try hashTree(root, root: root, candidate: repairCandidate ? plist.path : nil, hash: &hash)
        var code: SecStaticCode?
        var metadata: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString("anchor apple generic" as CFString, [], &requirement) == errSecSuccess,
              SecStaticCodeCreateWithPath(root as CFURL, [], &code) == errSecSuccess,
              let code, let requirement,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &metadata) == errSecSuccess,
              let info = metadata as? [String: Any],
              info[kSecCodeInfoIdentifier as String] as? String == bundle,
              let signed = info[kSecCodeInfoPList as String] as? NSDictionary,
              let current = NSDictionary(contentsOf: plist), signed == current,
              let team = info[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty
        else { throw Block.unsigned }
        return (team, hash.finalize().map { String(format: "%02x", $0) }.joined())
    }

    /// Validate every component before descending, so links cannot escape the bundle.
    private static func hashTree(_ directory: URL, root: URL, candidate: String?, hash: inout SHA256) throws {
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() {
            let child = directory.appendingPathComponent(name, isDirectory: false)
            var info = stat()
            guard lstat(child.path, &info) == 0 else { throw Block.unsafe }
            let folder = info.st_mode & S_IFMT == S_IFDIR
            if child.path == candidate {
                try checkCandidate(child)
            } else {
                try validate(child, directory: folder)
            }
            hash.update(data: Data(child.path.dropFirst(root.path.count).utf8))
            hash.update(data: [0, folder ? 1 : 0])
            if folder {
                try hashTree(child, root: root, candidate: candidate, hash: &hash)
            } else {
                hash.update(data: Data(SHA256.hash(data: try Data(contentsOf: child, options: .mappedIfSafe))))
            }
        }
    }
}

extension Integrity {
    /// Replace only the vendor-signed metadata, after explicit permission-repair
    /// consent. A new inode prevents an existing writable descriptor from modifying
    /// the protected package later. The original stays available until revalidation.
    static func secureMetadata(for row: Driver, at root: URL, vault: URL, backup: UUID) throws {
        guard geteuid() == 0, row.needsRepair, !row.stored else { throw Block.metadata }
        let identity = try candidate(root, bundle: row.bundle)
        guard identity.digest == row.digest, identity.team == row.team else { throw Block.stale }
        let original = root.appendingPathComponent("Contents/Info.plist")
        let folder = vault.appendingPathComponent(".repair-" + backup.uuidString)
        guard mkdir(folder.path, 0o700) == 0 else { throw Block.metadata }
        let staged = folder.appendingPathComponent("Info.plist")
        var swapped = false
        defer {
            if !swapped {
                unlink(staged.path)
                rmdir(folder.path)
            }
        }
        try validate(folder)
        let source = open(original.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard source >= 0 else { throw Block.metadata }
        defer { close(source) }
        let output = open(staged.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard output >= 0 else { throw Block.metadata }
        defer { close(output) }
        let flags = copyfile_flags_t(COPYFILE_DATA | COPYFILE_XATTR)
        guard fcopyfile(source, output, nil, flags) == 0,
              fchown(output, 0, 0) == 0, fchmod(output, 0o644) == 0, fsync(output) == 0,
              renamex_np(staged.path, original.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Block.metadata
        }
        swapped = true
        do {
            let result = try inspect(root, bundle: row.bundle)
            guard result.digest == row.digest, result.team == row.team else { throw Block.damaged }
        } catch {
            // Preserve both files for manual recovery if the filesystem refuses rollback.
            guard renamex_np(staged.path, original.path, UInt32(RENAME_SWAP)) == 0 else {
                throw Block.damaged
            }
            swapped = false
            throw error
        }
        // Keep the original inode, including owner, mode and extended attributes,
        // under a private root-only directory for opt-in compatibility recovery.
    }

    /// Undo only our own metadata repair. No user-supplied mode, owner or path is
    /// accepted. A changed vendor installation must never receive an old plist.
    static func revertMetadata(for row: Driver, at root: URL, vault: URL, backup: UUID) throws {
        guard geteuid() == 0, row.canRevertRepair, row.metadataBackup == backup else { throw Block.metadata }
        let checked = try inspect(root, bundle: row.bundle)
        guard checked.team == row.team, checked.digest == row.digest else { throw Block.stale }
        let folder = vault.appendingPathComponent(".repair-" + backup.uuidString)
        try validate(folder)
        var attributes = stat()
        guard lstat(folder.path, &attributes) == 0, attributes.st_mode & 0o077 == 0 else {
            throw Block.unsafe
        }
        let saved = folder.appendingPathComponent("Info.plist")
        let current = root.appendingPathComponent("Contents/Info.plist")
        try checkCandidate(saved)
        let bytes = try Data(contentsOf: current)
        guard try Data(contentsOf: saved) == bytes else { throw Block.damaged }
        guard renamex_np(saved.path, current.path, UInt32(RENAME_SWAP)) == 0 else { throw Block.metadata }
        do {
            let result = try candidate(root, bundle: row.bundle)
            guard result.digest == row.digest, result.team == row.team else { throw Block.damaged }
        } catch {
            guard renamex_np(saved.path, current.path, UInt32(RENAME_SWAP)) == 0 else { throw Block.damaged }
            throw error
        }
        // The private path now holds only the redundant hardened copy.
        unlink(saved.path)
        rmdir(folder.path)
    }
}
