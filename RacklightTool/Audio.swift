import AudioToolbox
import CoreAudio

/// Sound outputs and the default one, through CoreAudio.
enum Audio {
    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    static func list() {
        var devicesAddress = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(system, &devicesAddress, 0, nil, &size)
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &devicesAddress, 0, nil, &size, &ids)

        var defaultAddress = address(kAudioHardwarePropertyDefaultOutputDevice)
        var current = AudioDeviceID(0)
        var currentSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &defaultAddress, 0, nil, &currentSize, &current)

        for id in ids {
            var streams = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
            var streamSize: UInt32 = 0
            AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize)
            guard streamSize > 0 else { continue }
            var nameAddress = address(kAudioObjectPropertyName)
            var name: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &nameSize, &name)
            var volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
            let label = (name?.takeRetainedValue() as String?) ?? "Output \(id)"
            print("RL\t\(id)\t\(id == current ? 1 : 0)\t\(AudioObjectHasProperty(id, &volume) ? 1 : 0)\t\(label)")
        }
    }

    static func setDefaultOutput(_ id: AudioDeviceID) -> Bool {
        var defaultAddress = address(kAudioHardwarePropertyDefaultOutputDevice)
        var target = id
        return AudioObjectSetPropertyData(system, &defaultAddress, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &target) == noErr
    }
}
