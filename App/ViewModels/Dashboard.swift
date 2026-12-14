import CoreAudio
import SwiftUI
import Security

/// 2026-12-14: Presentation only. Keep app metadata out of the privileged change request.
struct HostApplication {
    let name: String
    let icon: NSImage

    /// Prefer registered copies, then check standard locations for unregistered installations.
    /// Validate the signed identity without scanning the host's entire resource tree on every refresh.
    static func locate(_ driver: Driver) -> URL? {
        guard let host = driver.knownHost else { return nil }
        let rule = "anchor apple generic and identifier \"\(host.identifier)\" and certificate leaf[subject.OU] = \"\(driver.team)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return nil }

        let registered = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: host.identifier)
        let folders = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        let candidates = folders.flatMap { folder in
            host.filenames.map { folder.appendingPathComponent($0) }
        }
        let flags = SecCSFlags(rawValue: kSecCSDoNotValidateResources)
        return (registered + candidates).first { url in
            var code: SecStaticCode?
            guard url.pathExtension == "app", Bundle(url: url)?.bundleIdentifier == host.identifier,
                  SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
                  let code else { return false }
            return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
        }
    }

    /// Use Finder's localized name and icon together, or leave the original row untouched.
    @MainActor init?(url: URL) {
        let title = FileManager.default.displayName(atPath: url.path)
        let image = NSWorkspace.shared.icon(forFile: url.path)
        guard image.isValid, !title.isEmpty else { return nil }
        name = title.hasSuffix(".app") ? String(title.dropLast(4)) : title
        icon = image
    }
}

/// Capture exactly what the user reviewed, even if an audio notification arrives meanwhile.
struct Plan: Identifiable {
    let id = UUID()
    let rows: [Driver]
    var skipped: [Driver] = []
    var revertRepair = false

    var title: String {
        if revertRepair { return tr("恢复原权限", "Restore Original Permissions") }
        return rows.first?.stored == true ? tr("恢复虚拟声卡", "Restore devices") : tr("停用虚拟声卡", "Disable devices")
    }

    var needsRepair: Bool { rows.contains(where: \.needsRepair) }
    var inactive: Bool { !revertRepair && rows.contains { !$0.stored && $0.endpoints.isEmpty } }

    var summary: String {
        if revertRepair {
            return tr("仅在修复权限后原软件无法正常工作时使用。将放回保留的原始 Info.plist，恢复原所有者和访问权限。普通账户可能重新获得写入权限。若文件版本已改变，将停止操作。",
                      "Use only if audio stopped working after the permission repair. Restoring the original Info.plist restores its ownership and permissions, including write access for ordinary users. A version mismatch stops the operation.")
                + "\n\n" + (rows.first?.file ?? "")
        }
        let impact = tr("影响这台 Mac 的所有账户。相关软件可能无法传声、录音或投屏，可能需要重启。请先保存工作。",
                        "Affects all users. Audio, recording or casting may stop. Save your work. A restart may be needed.")
        let names = rows.map { row in
            ([row.file] + row.endpoints.map(\.name)).joined(separator: " · ")
        }
        let excluded = skipped.map { tr("跳过 ", "Skip ") + $0.file + " — " + ($0.block?.message ?? "") }
        let authorization = tr("确认后将向 macOS 请求本次操作的管理员授权。取消授权不会移动文件。",
                               "macOS will request administrator access for this change. Cancelling leaves files in place.")
        return ([impact, authorization] + names + excluded).joined(separator: "\n\n")
    }
}

/// Keep observed state independent of requested changes. Never optimistically flip a switch.
@MainActor final class Dashboard: ObservableObject {
    @Published var rows: [Driver] = []
    @Published private(set) var hosts: [String: HostApplication] = [:]
    @Published var offerRestart = false
    @Published var loading = false
    @Published var changing = false
    @Published var failure: String?
    @Published var result: String?
    @Published var plan: Plan?
    @Published var about = false
    private var rescan = false
    private var listening = false

    var locked: Bool { changing || loading || failure != nil }
    var recoverable: [Driver] { rows.filter { $0.stored && $0.block == nil } }
    var last: Driver? {
        rows.filter { $0.changed != nil }.max { ($0.changed ?? .distantPast) < ($1.changed ?? .distantPast) }
    }

    /// The app owns one dashboard for its lifetime. Coalesce hardware and routing changes.
    func start() {
        if !listening {
            listening = true
            for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyPlugInList,
                             kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultOutputDevice,
                             kAudioHardwarePropertyDefaultSystemOutputDevice] {
                var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
                AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                    Task { @MainActor in self?.refresh() }
                }
            }
        }
        refresh()
    }

    /// Run HAL and signature checks away from the UI thread.
    func refresh() {
        if changing || loading {
            rescan = true
            return
        }
        loading = true
        Task {
            do {
                // 2026-12-14: Rebuild matches on each scan so uninstalled apps disappear.
                let (devices, locations) = try await Task.detached {
                    let devices = try Vault.system.list(AudioService.scan())
                    var locations: [String: URL] = [:]
                    for driver in devices {
                        locations[driver.id] = HostApplication.locate(driver)
                    }
                    return (devices, locations)
                }.value
                hosts = locations.compactMapValues(HostApplication.init)
                rows = devices
                failure = nil
            } catch {
                failure = (error as? Block)?.message ?? tr("无法读取声音列表，请重试", "Cannot read audio devices. Retry")
            }
            loading = false
            if rescan {
                rescan = false
                refresh()
            }
        }
    }

    /// 2026-12-13: Hold the change lock through authorization and device discovery.
    /// Only scans are retried while Core Audio reconnects, never the privileged action.
    func restartAudio() {
        guard !changing, !loading else { return }
        changing = true
        Task {
            defer {
                changing = false
                rescan = false
                refresh()
            }
            do {
                try await Task.detached { try Administrator.restartAudio() }.value
                let snapshot = await Task.detached { () -> [Driver]? in
                    for attempt in 0..<10 {
                        if attempt > 0 {
                            try? await Task.sleep(nanoseconds: 500_000_000)
                        }
                        if let devices = try? Vault.system.list(AudioService.scan()),
                           !devices.contains(where: { $0.pending }) {
                            return devices
                        }
                    }
                    return nil
                }.value
                if let snapshot {
                    rows = snapshot
                    failure = nil
                    result = tr("音频服务已重启，已重新检测设备。", "Audio service restarted. Devices rescanned.")
                } else {
                    result = tr("音频服务已重启，尚未确认所有设备状态。请稍后重新检测。",
                                "Audio restarted. Some devices are still unverified. Scan again shortly.")
                }
            } catch Block.cancelled {
                return
            } catch Block.permission {
                result = Block.permission.message
            } catch {
                result = tr("无法确认音频服务是否已重启。请检查声音设置，必要时保存工作并重启 Mac。",
                            "Could not verify the restart. Check Sound settings and restart your Mac if needed.")
            }
        }
    }

    /// One prompt covers only the reviewed selection. Refresh after a cancellation
    /// or ambiguous outcome as another login session could have changed the inventory.
    func apply(_ request: Plan, approveRepair: Bool) {
        guard !locked, !request.needsRepair || approveRepair else { return }
        changing = true
        Task {
            result = await Task.detached {
                do {
                    let replies = try Administrator.perform(request.rows, approveRepair: approveRepair, revertRepair: request.revertRepair)
                    let errors = zip(request.rows, replies).compactMap { row, reason in
                        reason.map { row.name + " — " + $0.message }
                    }
                    return errors.isEmpty ? nil : errors.joined(separator: "\n")
                } catch {
                    return (error as? Block ?? .unknown).message
                }
            }.value
            // 2026-12-14: A successful move can leave Core Audio's device list cached.
            // Restores, permission-only changes and failed requests must never prompt.
            offerRestart = result == nil && !request.revertRepair && request.rows.first?.stored == false
            changing = false
            rescan = false
            refresh()
        }
    }
}
