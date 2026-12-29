import AppKit
import AudioToolbox
import CoreAudio

/// Volume of the Mac's current output device, as the keys on the keyboard set it. The music menu at the right edge shows and moves it
/// (`RoomVolume`). Only what macOS offers without any permission; changes are reported by listeners. Everything runs on the main thread.
final class MacVolume {
    private let model: IslandModel
    private let sys = AudioObjectID(kAudioObjectSystemObject)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var canMute = false
    private var watching: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var timer: Timer?

    init(model: IslandModel) { self.model = model }

    func start() {
        model.setVolume = { [weak self] v in self?.set(v) }
        // `ServiceRestarted`: the audio service began anew, all numbers of devices are void.
        for what in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyServiceRestarted] {
            var a = Self.address(what)
            AudioObjectAddPropertyListenerBlock(sys, &a, .main) { [weak self] _, _ in self?.bind() }
        }
        bind()
        // Some drivers do not report every change.
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.read() }
    }

    /// 0…1. Devices without a control (HDMI, some USB) ignore it, `volumeAdjustable` says so.
    private func set(_ value: Double) {
        guard device != kAudioObjectUnknown, model.volumeAdjustable else { return }
        if model.muted, canMute {
            var off: UInt32 = 0, a = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
        }
        var v = Float32(max(0, min(1, value))), a = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        let state = AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        if state != noErr { log("Lautstärke des Macs: Setzen ging nicht (\(state))") }
    }

    /// Follow the device that plays now.
    private func bind() {
        for (a, b) in watching { var a = a; AudioObjectRemovePropertyListenerBlock(device, &a, .main, b) }
        watching = []
        var id = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size), a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        device = AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &id) == noErr ? id : AudioObjectID(kAudioObjectUnknown)
        let out = kAudioDevicePropertyScopeOutput
        // Depending on the driver only one of them reports: the volume as a whole, or that of the channels.
        for w in [Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, out), Self.address(kAudioDevicePropertyMute, out),
                  Self.address(kAudioDevicePropertyVolumeScalar, out), Self.address(kAudioDevicePropertyVolumeScalar, out, 1), Self.address(kAudioDevicePropertyVolumeScalar, out, 2),
                  Self.address(kAudioDevicePropertyDataSource, out)] {
            var a = w
            guard device != kAudioObjectUnknown, AudioObjectHasProperty(device, &a) else { continue }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.read() }
            if AudioObjectAddPropertyListenerBlock(device, &a, .main, block) == noErr { watching.append((w, block)) }
        }
        read()
    }

    private func read() {
        var volume = model.volume, muted = false, adjustable = false, name = ""
        canMute = false
        if device != kAudioObjectUnknown {
            let out = kAudioDevicePropertyScopeOutput
            var settable: DarwinBoolean = false
            var a = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, out), v: Float32 = 0, size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectHasProperty(device, &a) {
                if AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v) == noErr { volume = Double(v) }
                adjustable = AudioObjectIsPropertySettable(device, &a, &settable) == noErr && settable.boolValue
            }
            var m: UInt32 = 0
            a = Self.address(kAudioDevicePropertyMute, out); size = UInt32(MemoryLayout<UInt32>.size); settable = false
            if AudioObjectHasProperty(device, &a) {
                muted = AudioObjectGetPropertyData(device, &a, 0, nil, &size, &m) == noErr && m != 0
                canMute = AudioObjectIsPropertySettable(device, &a, &settable) == noErr && settable.boolValue
            }
            var s: Unmanaged<CFString>?
            a = Self.address(kAudioObjectPropertyName); size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            if AudioObjectGetPropertyData(device, &a, 0, nil, &size, &s) == noErr, let s { name = s.takeRetainedValue() as String }
        }
        // Only what has changed: every assignment draws the island anew.
        if model.volume != volume { model.volume = volume }
        if model.muted != muted { model.muted = muted }
        if model.volumeAdjustable != adjustable { model.volumeAdjustable = adjustable }
        if model.outputName != name { model.outputName = name }
    }

    private static func address(_ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: element)
    }
}
