// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import CoreAudio
import Foundation

/// The Mac's own volume, 0 to 1. Some displays and adapters have none to set.
@MainActor
enum Volume {
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var output: AudioDeviceID? {
        var spot = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &spot, 0, nil, &size, &device) == 0, device != 0 else { return nil }
        return device
    }

    /// 'vmvc', the volume of all channels together: what the volume keys change.
    private static var main: AudioObjectPropertyAddress { address(0x766D_7663, kAudioObjectPropertyScopeOutput) }

    static func read() -> Double? {
        guard let device = output else { return nil }
        var spot = main, value = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &spot), AudioObjectGetPropertyData(device, &spot, 0, nil, &size, &value) == 0 else { return nil }
        var quiet = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput), muted = UInt32(0), room = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectHasProperty(device, &quiet), AudioObjectGetPropertyData(device, &quiet, 0, nil, &room, &muted) == 0, muted == 1 { return 0 }
        return Double(value)
    }

    static func set(_ level: Double) {
        guard let device = output else { return }
        var spot = main, value = Float32(min(max(level, 0), 1))
        AudioObjectSetPropertyData(device, &spot, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        var quiet = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput), muted = UInt32(value == 0 ? 1 : 0)
        if AudioObjectHasProperty(device, &quiet) { AudioObjectSetPropertyData(device, &quiet, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muted) }
    }
}
