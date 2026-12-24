import CoreML
import FluidAudio
import Foundation

/// Spokenly's Nano export stores cross-attention in MLState. FluidAudio's
/// standard loader expects these tensors as explicit decoder inputs.
final class Cohere {
    typealias Language = CohereAsrConfig.Language
    private let encoder: MLModel
    private let decoder: MLModel
    private let vocabulary: [Int: String]
    private let mel = CohereMelSpectrogram()
    private let positions: (cos: MLMultiArray, sin: MLMultiArray)

    init(directory: URL = URL.applicationSupportDirectory.appending(
        path: "FluidAudio/Models/cohere-transcribe/v2-nano-w8b")
    ) throws {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        encoder = try MLModel(contentsOf: directory.appending(path: "cohere_encoder.mlmodelc"), configuration: config)
        decoder = try MLModel(contentsOf: directory.appending(path: "cohere_decoder_cache_external_v2.mlmodelc"),
                              configuration: config)
        vocabulary = try JSONDecoder().decode([Int: String].self,
            from: Data(contentsOf: directory.appending(path: "vocab.json")))
        positions = try Self.rotations(0..<438, width: 96)
    }

    private static func half(_ shape: [NSNumber], _ value: (Int) -> Float16) throws -> MLMultiArray {
        let tensor = try MLMultiArray(shape: shape, dataType: .float16)
        tensor.withUnsafeMutableBufferPointer(ofType: Float16.self) { data, _ in
            for i in data.indices { data[i] = value(i) }
        }
        return tensor
    }

    private static func rotations(_ range: Range<Int>, width: Int) throws -> (MLMultiArray, MLMultiArray) {
        let shape: [NSNumber] = [1, 1, NSNumber(value: range.count), NSNumber(value: width)]
        let frequencies = (0..<(width / 2)).map { pow(10000.0, -2 * Double($0) / Double(width)) }
        func angle(_ index: Int) -> Double {
            Double(range.lowerBound + index / width) * frequencies[index % frequencies.count]
        }
        return try (half(shape) { Float16(cos(angle($0))) }, half(shape) { Float16(sin(angle($0))) })
    }

    private func encode(_ samples: [Float]) throws -> (MLState, MLMultiArray) {
        let features = mel.compute(audio: samples)
        let (padded, length) = CohereMelSpectrogram.padOrTruncate(
            mel: features.mel, validFrames: features.validFrames)
        let input = try MLMultiArray(shape: [1, 128, 3500], dataType: .float32)
        input.withUnsafeMutableBufferPointer(ofType: Float.self) { data, strides in
            for (bin, row) in padded.enumerated() {
                data.baseAddress!.advanced(by: bin * strides[1]).update(from: row, count: row.count)
            }
        }

        let frames = (length + 7) / 8
        let attention = try Self.half([1, 1, 1, 438]) { $0 < frames ? 0 : -10000 }
        let inputs = try MLDictionaryFeatureProvider(dictionary: [
            "input_features": input, "enc_cos": positions.cos, "enc_sin": positions.sin,
            "mask1": Self.half([1, 1, 1750, 1]) { $0 < (length + 1) / 2 ? 1 : 0 },
            "mask2": Self.half([1, 1, 875, 1]) { $0 < (length + 3) / 4 ? 1 : 0 },
            "mask3": Self.half([1, 1, 438, 1]) { $0 < frames ? 1 : 0 },
            "conv_mask": Self.half([1, 1, 438]) { $0 < frames ? 1 : 0 },
            "attn_mask": attention
        ])
        let encoded = try encoder.prediction(from: inputs)
        // Every window replays its full prefix, so start with an empty attention cache.
        let state = decoder.makeState()
        for name in encoded.featureNames {
            guard let tensor = encoded.featureValue(for: name)?.multiArrayValue,
                  let spec = decoder.modelDescription.stateDescriptionsByName[name]?.stateConstraint,
                  spec.bufferShape == tensor.shape.map(\.intValue) else {
                throw CaptionError("Incompatible Cohere encoder and decoder.")
            }
            state.withMultiArray(for: name) { tensor.transfer(to: $0) }
        }
        return (state, attention)
    }

    func transcribe(_ samples: [Float], language: Language) throws -> String {
        let (state, crossMask) = try encode(samples)
        let prompt = try CohereAsrConfig.Model.transcribe2Nano.promptSequence(language: language, mode: .clean)
        var token = prompt[0]
        var bytes: [UInt8] = []
        for index in 0..<min(266, 24 + samples.count / 1000) {
            try Task.checkCancellation()
            let (cosine, sine) = try Self.rotations(index..<(index + 1), width: 128)
            let id = try MLMultiArray(shape: [1, 1], dataType: .int32)
            id[0] = NSNumber(value: token)
            let inputs = try MLDictionaryFeatureProvider(dictionary: [
                "input_id": id, "cos": cosine, "sin": sine, "cross_attention_mask": crossMask,
                "write_mask": Self.half([1, 1, 266, 1]) { $0 == index ? 1 : 0 },
                "attention_mask": Self.half([1, 1, 1, 266]) { $0 <= index ? 0 : -10000 }
            ])
            let output = try decoder.prediction(from: inputs, using: state)
            if index + 1 < prompt.count {
                token = prompt[index + 1]
                continue
            }
            guard let logits = output.featureValue(for: "logits")?.multiArrayValue else {
                throw CaptionError("Missing Cohere logits.")
            }
            token = logits.withUnsafeBufferPointer(ofType: Float16.self) { values in
                values.indices.max { values[$0] < values[$1] } ?? 0
            }
            if token == CohereAsrConfig.SpecialTokens.eosToken {
                return String(decoding: bytes, as: UTF8.self)
                    .replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard token > 4, let piece = vocabulary[token], !piece.hasPrefix("<|") else { return "" }
            if piece.hasPrefix("<0x"), piece.count == 6, let byte = UInt8(piece.dropFirst(3).prefix(2), radix: 16) {
                bytes.append(byte)
            } else {
                bytes.append(contentsOf: piece.utf8)
            }
        }
        return ""
    }
}
