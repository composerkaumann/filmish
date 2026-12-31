import Foundation

struct Soundtrack: Sendable {
    let url: URL
    let codec: String
    let sampleRate: Int
    let seconds: Double

    var isAAC: Bool { codec == "aac" }
    var description: String {
        isAAC ? "AAC" : (codec == "pcm_s24le" ? "PCM 24-bit" : "PCM 16-bit")
    }

    static func supports(_ url: URL) -> Bool {
        url.isFileURL && ["wav", "m4a", "aac"].contains(url.pathExtension.lowercased())
    }

    private struct Probe: Decodable {
        struct Stream: Decodable {
            let codec_name: String
            let channels: Int
            let sample_rate: String
            let duration: String
        }
        let streams: [Stream]
    }

    struct InvalidAudio: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func read(_ url: URL) async throws -> Soundtrack {
        guard supports(url), let probe = ProcessRunner.ffmpegURL(named: "ffprobe") else {
            throw InvalidAudio(message: String(localized: "Select a WAV or AAC audio file and check FFprobe."))
        }
        let result = await ProcessRunner.runProbe(executable: probe, arguments: [
            "-v", "error", "-select_streams", "a", "-show_entries",
            "stream=codec_name,channels,sample_rate,duration", "-of", "json", "--", url.path
        ])
        guard result.status == 0,
              let data = try? JSONDecoder().decode(Probe.self, from: Data(result.output.utf8)),
              data.streams.count == 1, let stream = data.streams.first,
              let rate = Int(stream.sample_rate), rate > 0,
              let duration = Double(stream.duration), duration.isFinite, duration > 0 else {
            throw InvalidAudio(message: String(localized: "Choose a readable file with exactly one audio track."))
        }
        guard stream.channels == 2 else {
            throw InvalidAudio(message: String(localized: "The soundtrack must be stereo."))
        }
        let wav = url.pathExtension.lowercased() == "wav"
        guard wav ? ["pcm_s16le", "pcm_s24le"].contains(stream.codec_name) : stream.codec_name == "aac" else {
            throw InvalidAudio(message: String(localized: "Use a 16- or 24-bit PCM WAV, or AAC in M4A or AAC format."))
        }
        return Soundtrack(url: url, codec: stream.codec_name, sampleRate: rate, seconds: duration)
    }
}
