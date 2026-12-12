import CoreAudio
import Foundation

/// Only stable device UIDs survive a restart of Core Audio.
struct Endpoint: Codable, Equatable {
    let uid: String
    let name: String
    let input: Bool
    let output: Bool
    let virtual: Bool
    let busy: Bool
    let primary: Bool
    let grouped: Bool

    /// Optional so records written before hidden-device discovery remain readable.
    var hidden: Bool? = nil
}

/// Snapshot of plug-in ownership, including physical siblings that veto a move.
struct Inventory {
    var devices: [String: [Endpoint]] = [:]
    var duplicates = Set<String>()
    var visible = Set<String>()
    var dependenciesKnown = true
    var members = Set<String>()
    var hardwareProviders = Set<String>()
}

/// Reads HAL properties without opening streams or changing routing.
enum AudioService {
    enum ReadError: Error {
        case unavailable
    }

    /// Reject partial reads, including a device list changing size during enumeration.
    private static func read<T>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                _ initial: T) throws -> T {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        }
        guard result == noErr, size == MemoryLayout<T>.size else {
            throw ReadError.unavailable
        }
        return value
    }

    /// Core Audio returns retained CF properties.
    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        guard let value = try read(id, selector, Optional<Unmanaged<CFString>>.none) else {
            throw ReadError.unavailable
        }
        return value.takeRetainedValue() as String
    }

    /// Read arrays of object IDs, scoped to input or output for stream discovery.
    private static func ids(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                            _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) throws -> [UInt32] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr,
              size % 4 == 0 else { throw ReadError.unavailable }
        if size == 0 { return [] }
        var result = [UInt32](repeating: 0, count: Int(size / 4))
        let expected = size
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &result) == noErr,
              expected == size else { throw ReadError.unavailable }
        return result
    }

    /// Resolve a UID through either the publishing plug-in or the system registry.
    private static func translate(_ uid: String, in plugin: AudioObjectID) -> AudioObjectID {
        let selector = plugin == kAudioObjectSystemObject
            ? kAudioHardwarePropertyTranslateUIDToDevice
            : kAudioPlugInPropertyTranslateUIDToDevice
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var result: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let value = uid as CFString
        return withExtendedLifetime(value) {
            var pointer = Unmanaged.passUnretained(value)
            let status = AudioObjectGetPropertyData(plugin, &address, UInt32(MemoryLayout.size(ofValue: pointer)),
                                                    &pointer, &size, &result)
            return status == noErr ? result : 0
        }
    }

    /// 2026-12-13: Some HAL drivers omit hidden devices from both public lists.
    /// The bundle suffix is only a hint. Require the exact UID and both registries to agree.
    private static func hiddenCandidate(_ bundle: String, plugin: AudioObjectID, visible: [AudioObjectID]) throws -> AudioObjectID? {
        guard let suffix = bundle.split(separator: ".").last else { return nil }
        let uid = String(suffix) + "_UID"
        let device = translate(uid, in: plugin)
        guard device != kAudioObjectUnknown, !visible.contains(device),
              translate(uid, in: AudioObjectID(kAudioObjectSystemObject)) == device,
              try string(device, kAudioDevicePropertyDeviceUID) == uid,
              try read(device, kAudioDevicePropertyIsHidden, UInt32(0)) != 0
        else { return nil }
        return device
    }

    /// Cross-check the global device list against the plug-in's own list.
    static func scan() throws -> Inventory {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let all = try ids(system, kAudioHardwarePropertyDevices)
        guard !all.isEmpty else { throw ReadError.unavailable }
        let defaults = try [
            kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultSystemOutputDevice
        ].map { try read(system, $0, UInt32(0)) }
        var inventory = Inventory()
        var members = Set<String>()
        for device in all {
            let uid = try string(device, kAudioDevicePropertyDeviceUID)
            guard !uid.isEmpty, inventory.visible.insert(uid).inserted else { throw ReadError.unavailable }
            let type = try read(device, kAudioDevicePropertyTransportType, UInt32(0))
            if type == kAudioDeviceTransportTypeAggregate {
                if let list = try? read(device, kAudioAggregateDevicePropertyFullSubDeviceList,
                                        Optional<Unmanaged<CFArray>>.none),
                   let values = list.takeRetainedValue() as? [String] {
                    members.formUnion(values)
                } else {
                    inventory.dependenciesKnown = false
                }
            }
        }
        inventory.members = members
        for plugin in try ids(system, kAudioHardwarePropertyPlugInList) {
            let bundle = try string(plugin, kAudioPlugInPropertyBundleID)
            if inventory.devices[bundle] != nil { inventory.duplicates.insert(bundle) }
            if bundle.hasPrefix("com.apple.") { continue }
            // A vendor may publish a hardware box even when no streams are active.
            if let boxes = try? ids(plugin, kAudioPlugInPropertyBoxList) {
                for box in boxes {
                    let transport = try? read(box, kAudioBoxPropertyTransportType, UInt32(0))
                    if transport != kAudioDeviceTransportTypeVirtual {
                        inventory.hardwareProviders.insert(bundle)
                    }
                }
            }
            var endpoints: [Endpoint] = []
            // 2026-12-13: Keep hidden endpoints out of the public list, but include
            // them in the same safety checks and confirmation token as visible ones.
            var devices = Set(try ids(plugin, kAudioPlugInPropertyDeviceList))
            if let candidate = try hiddenCandidate(bundle, plugin: plugin, visible: all) {
                devices.insert(candidate)
            }
            for device in devices {
                let uid = try string(device, kAudioDevicePropertyDeviceUID)
                let type = try read(device, kAudioDevicePropertyTransportType, UInt32(0))
                let owned = translate(uid, in: plugin) == device
                let hidden = !all.contains(device)
                    && (try? read(device, kAudioDevicePropertyIsHidden, UInt32(0))) == 1
                let verifiedHidden = hidden
                    && translate(uid, in: system) == device
                    && (try? read(device, kAudioDevicePropertyDeviceIsAlive, UInt32(0))) == 1
                let running = try? read(device, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0))
                endpoints.append(Endpoint(
                    uid: uid, name: try string(device, kAudioObjectPropertyName),
                    input: try !ids(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput).isEmpty,
                    output: try !ids(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).isEmpty,
                    virtual: type == kAudioDeviceTransportTypeVirtual && owned && (all.contains(device) || verifiedHidden),
                    busy: running != 0, primary: defaults.contains(device), grouped: members.contains(uid),
                    hidden: verifiedHidden ? true : nil
                ))
            }
            inventory.devices[bundle] = endpoints.sorted { $0.uid < $1.uid }
        }
        guard all == (try ids(system, kAudioHardwarePropertyDevices)) else { throw ReadError.unavailable }
        return inventory
    }
}
