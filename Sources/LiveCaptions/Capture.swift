import AVFoundation
import CoreAudio

final class Capture {
    private var tap: AudioObjectID = 0
    private var device: AudioObjectID = 0
    private var callback: AudioDeviceIOProcID?
    private var microphone: AVAudioEngine?
    private let frames = AsyncStream<[Float]>.makeStream(bufferingPolicy: .bufferingNewest(120))

    func start(mic: Bool) throws -> (AsyncStream<[Float]>, Double) {
        let rate = try mic ? startMicrophone() : startMac()
        return (frames.stream, rate)
    }

    private func startMicrophone() throws -> Double {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw CaptionError("No microphone available.")
        }
        microphone = engine
        let sink = frames.continuation
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            sink.yield(Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))))
        }
        try engine.start()
        return format.sampleRate
    }

    private func startMac() throws -> Double {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "Live Captions"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap))

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: format))
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format))
        guard format.mSampleRate > 0, format.mChannelsPerFrame == 1,
              format.mBitsPerChannel == 32, format.mFormatFlags & kAudioFormatFlagIsFloat != 0
        else { throw CaptionError("Unsupported Mac audio format.") }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Live Captions",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true
            ]]
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device))
        let sink = frames.continuation
        let queue = DispatchQueue(label: "local.livecaptions.audio", qos: .userInitiated)
        try check(AudioDeviceCreateIOProcIDWithBlock(&callback, device, queue) { _, input, _, _, _ in
            let buffer = input.pointee.mBuffers
            guard let data = buffer.mData, buffer.mDataByteSize > 0 else { return }
            let floats = data.assumingMemoryBound(to: Float.self)
            sink.yield(Array(UnsafeBufferPointer(start: floats, count: Int(buffer.mDataByteSize) / 4)))
        })
        try check(AudioDeviceStart(device, callback))
        return format.mSampleRate
    }

    private func check(_ status: OSStatus) throws {
        guard status == noErr else {
            throw CaptionError("Mac audio error (\(status)). Check System Audio Recording permission.")
        }
    }

    func stop() {
        frames.continuation.finish()
        microphone?.inputNode.removeTap(onBus: 0)
        microphone?.stop()
        microphone = nil
        if let callback {
            AudioDeviceStop(device, callback)
            AudioDeviceDestroyIOProcID(device, callback)
            self.callback = nil
        }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device); device = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
    }

    deinit { stop() }
}

final class Resampler {
    private let converter: AVAudioConverter

    init(rate: Double) throws {
        guard let input = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let output = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let converter = AVAudioConverter(from: input, to: output)
        else { throw CaptionError("Cannot convert the input audio.") }
        self.converter = converter
    }

    func convert(_ samples: [Float]) throws -> [Float] {
        guard !samples.isEmpty else { return [] }
        let count = AVAudioFrameCount(samples.count)
        let capacity = AVAudioFrameCount(ceil(Double(count) * 16000 / converter.inputFormat.sampleRate)) + 32
        guard let input = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: count),
              let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
        else { throw CaptionError("Cannot allocate an audio buffer.") }
        input.frameLength = count
        input.floatChannelData![0].update(from: samples, count: samples.count)
        var sent = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, flag in
            if sent { flag.pointee = .noDataNow; return nil }
            sent = true
            flag.pointee = .haveData
            return input
        }
        if let error { throw error }
        guard status != .error else { throw CaptionError("Audio conversion failed.") }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }
}
