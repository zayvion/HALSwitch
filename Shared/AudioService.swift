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

    /// Ask the publishing plug-in to resolve the UID back to the same live object.
    private static func translate(_ uid: String, in plugin: AudioObjectID) -> AudioObjectID {
        var address = AudioObjectPropertyAddress(mSelector: kAudioPlugInPropertyTranslateUIDToDevice,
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
            for device in try ids(plugin, kAudioPlugInPropertyDeviceList) {
                let uid = try string(device, kAudioDevicePropertyDeviceUID)
                let type = try read(device, kAudioDevicePropertyTransportType, UInt32(0))
                let owned = translate(uid, in: plugin) == device
                let running = try? read(device, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0))
                endpoints.append(Endpoint(
                    uid: uid, name: try string(device, kAudioObjectPropertyName),
                    input: try !ids(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput).isEmpty,
                    output: try !ids(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).isEmpty,
                    virtual: type == kAudioDeviceTransportTypeVirtual && owned && all.contains(device),
                    busy: running != 0, primary: defaults.contains(device), grouped: members.contains(uid)
                ))
            }
            inventory.devices[bundle] = endpoints.sorted { $0.uid < $1.uid }
        }
        guard all == (try ids(system, kAudioHardwarePropertyDevices)) else { throw ReadError.unavailable }
        return inventory
    }
}
