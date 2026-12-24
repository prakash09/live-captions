import Foundation

/// Each update replaces the previous subtitle. Keep a little context across
/// long phrases so a word split at the boundary can still be recognised.
struct SpeechWindows {
    private var samples: [Float] = []
    private var quiet = 0
    private var nextUpdate = 0
    private let interval: Int
    private let firstUpdate: Int
    private let preRoll = 3200
    private let limit = 128000
    private var hasSpeech = false

    init(automatic: Bool) {
        interval = automatic ? 20800 : 11200
        firstUpdate = automatic ? 27200 : interval
    }

    mutating func append(_ chunk: [Float]) -> [Float]? {
        guard !chunk.isEmpty else { return nil }
        let energy = chunk.reduce(Float.zero) { $0 + $1 * $1 }
        let active = energy > Float(chunk.count) * 0.000001
        samples.append(contentsOf: chunk)
        if active {
            // Do not count the silence before speech as language detection context.
            if !hasSpeech { nextUpdate = samples.count - chunk.count + firstUpdate }
            hasSpeech = true
            quiet = 0
        } else if !hasSpeech {
            if samples.count > preRoll { samples.removeFirst(samples.count - preRoll) }
            return nil
        } else {
            quiet += chunk.count
        }

        let finished = quiet >= 8000 || samples.count >= limit
        guard finished || samples.count >= nextUpdate else { return nil }
        let window = samples
        if finished {
            let overlap = quiet >= 8000 ? preRoll : 9600
            samples = Array(samples.suffix(overlap))
            hasSpeech = false
            quiet = 0
        } else {
            nextUpdate = samples.count + interval
        }
        return window
    }
}
