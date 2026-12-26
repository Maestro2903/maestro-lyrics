import CoreAudio
import Foundation

/// Latency of the default audio output device, from CoreAudio.
///
/// A player's reported position is where its *render* is, not what the ear
/// hears: the device, its safety offset, the I/O buffer and the stream all add
/// delay before sound comes out. Built-in speakers add ~40 ms; Bluetooth
/// headphones 150-250 ms. That is a per-device constant the lyrics must be
/// delayed by, and it is read from the system rather than guessed. Re-read
/// whenever the default output device changes (AirPods on/off).
@MainActor
final class AudioOutputLatency {
    static let shared = AudioOutputLatency()

    private(set) var seconds: Double = 0
    private(set) var deviceName = "?"

    private init() {
        refresh()
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { _, _ in
            MainActor.assumeIsolated { AudioOutputLatency.shared.refresh() }
        }
    }

    private func refresh() {
        guard let dev: AudioDeviceID = Self.property(AudioObjectID(kAudioObjectSystemObject),
                                                     kAudioHardwarePropertyDefaultOutputDevice,
                                                     kAudioObjectPropertyScopeGlobal, AudioDeviceID(0)),
              dev != kAudioObjectUnknown else {
            seconds = 0; deviceName = "none"; return
        }
        let out = kAudioObjectPropertyScopeOutput
        let rate: Double = Self.property(dev, kAudioDevicePropertyNominalSampleRate, out, 0.0) ?? 48_000
        let device: UInt32 = Self.property(dev, kAudioDevicePropertyLatency, out, 0) ?? 0
        let safety: UInt32 = Self.property(dev, kAudioDevicePropertySafetyOffset, out, 0) ?? 0
        let buffer: UInt32 = Self.property(dev, kAudioDevicePropertyBufferFrameSize, out, 0) ?? 0
        let stream: UInt32 = Self.firstStream(of: dev).flatMap {
            Self.property($0, kAudioStreamPropertyLatency, kAudioObjectPropertyScopeGlobal, UInt32(0))
        } ?? 0
        let frames = device + safety + buffer + stream
        seconds = rate > 0 ? Double(frames) / rate : 0
        deviceName = Self.name(of: dev)
        Log.line(String(format: "audio output: %@ - latency %.0f ms (device %d + safety %d + buffer %d + stream %d frames @ %.0f Hz)",
                        deviceName, seconds * 1000, device, safety, buffer, stream, rate))
    }

    // MARK: - CoreAudio plumbing

    private static func property<T>(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                    _ scope: AudioObjectPropertyScope, _ zero: T) -> T? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                              mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        var value = zero
        let status = withUnsafeMutableBytes(of: &value) { raw in
            AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, raw.baseAddress!)
        }
        return status == noErr ? value : nil
    }

    private static func firstStream(of dev: AudioDeviceID) -> AudioStreamID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                              mScope: kAudioObjectPropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(dev, &addr, 0, nil, &size) == noErr, size > 0 else { return nil }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &streams) == noErr else { return nil }
        return streams.first
    }

    private static func name(of dev: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr,
              let cf = value?.takeRetainedValue() else { return "?" }
        return cf as String
    }
}
