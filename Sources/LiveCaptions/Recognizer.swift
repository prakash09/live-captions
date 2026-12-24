import FluidAudio
import Foundation

struct CaptionError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private final class Translator {
    private struct Reply: Decodable {
        let english: Bool?
        let text: String?
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    init(resources: URL) throws {
        process.executableURL = resources.appendingPathComponent("runtime/bin/python")
        process.arguments = ["-I", resources.appendingPathComponent("translate.py").path]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        _ = try readReply()
    }

    deinit {
        try? input.fileHandleForWriting.close()
    }

    private func readReply() throws -> Reply {
        var data = Data()
        while data.last != 10 {
            let chunk = output.fileHandleForReading.availableData
            guard !chunk.isEmpty else {
                throw CaptionError("Whisper unavailable. Choose English only or run build.sh again.")
            }
            data.append(chunk)
        }
        return try JSONDecoder().decode(Reply.self, from: data)
    }

    func translate(_ samples: [Float]) throws -> String? {
        var size = UInt32(samples.count * MemoryLayout<Float>.size).littleEndian
        var data = Data(bytes: &size, count: 4)
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        try input.fileHandleForWriting.write(contentsOf: data)
        let reply = try readReply()
        return reply.english == true ? nil : reply.text ?? ""
    }
}

actor Recognizer {
    private var parakeet: AsrManager?
    private var translator: Translator?

    func prepare(automatic: Bool, resources: URL) throws {
        if parakeet == nil {
            let directory = URL.applicationSupportDirectory
                .appending(path: "FluidAudio/Models/parakeet-ultra")
            let models = try AsrModels.loadLocal(from: directory, version: .ultra)
            parakeet = AsrManager(models: models)
        }
        translator = automatic ? try Translator(resources: resources) : nil
    }

    func stop() { translator = nil }

    func caption(_ samples: [Float]) async throws -> String {
        if let translation = try translator?.translate(samples) { return translation }
        guard let parakeet else { throw CaptionError("Parakeet is unavailable.") }
        var state = try TdtDecoderState()
        let result = try await parakeet.transcribe(samples, decoderState: &state)
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
