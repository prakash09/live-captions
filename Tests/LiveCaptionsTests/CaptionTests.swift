import AVFoundation
import Testing
@testable import LiveCaptions

private func fixture(_ file: String) throws -> [Float] {
    let url = URL(filePath: ".build/checkouts/FluidAudio/Tests/FluidAudioTests/ASR/Parakeet/SlidingWindow/Fixtures")
        .appendingPathComponent(file)
    let audio = try AVAudioFile(forReading: url)
    let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 96000)!
    try audio.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

@Test func handlesSilenceAndBoundsLatency() throws {
    var window = SpeechWindows(automatic: true)
    let quiet = [Float](repeating: 0, count: 8000)
    #expect(window.append(quiet) == nil)
    let voice = try fixture("02-release-readiness-19.8s.wav")
    #expect(window.append(Array(voice.prefix(26000))) == nil)
    #expect(window.append(Array(voice[26000..<28000])) != nil)
    #expect(window.append(quiet) != nil)
    #expect(window.append(quiet) == nil)
    for _ in 0..<100 {
        let result = window.append(Array(voice.prefix(20000)))
        #expect((result?.count ?? 0) < 148000)
    }
}

@Test func resamplesContinuousAudio() throws {
    let converter = try Resampler(rate: 48000)
    var total = 0
    for _ in 0..<100 {
        total += try converter.convert([Float](repeating: 0, count: 480)).count
    }
    #expect((15900...16000).contains(total))
}

@Test func offlineModels() async throws {
    let engine = Recognizer()
    let resources = URL(filePath: "dist/Live Captions.app/Contents/Resources")
    try await engine.prepare(automatic: true, resources: resources)
    let english = try await engine.caption(fixture("02-release-readiness-19.8s.wav"))
    print("English", english)
    #expect(english.lowercased().contains("improvements"))
    let spanish = try await engine.caption(fixture("dral-es-002-3.34-3s-16k-mono.wav"))
    print("Spanish to English", spanish)
    #expect(spanish.lowercased().contains("i want"))
    let silence = try await engine.caption(Array(repeating: 0, count: 32000))
    #expect(silence.isEmpty)
    await engine.stop()
}
