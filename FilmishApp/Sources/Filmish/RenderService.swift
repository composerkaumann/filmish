import Foundation

struct RenderService {
    let inputFolder: URL
    let outputURL: URL
    let images: [ImageInfo]
    let timeline: Timeline
    var soundtrack: Soundtrack? = nil
    var profile: ExportProfile = .none

    // The worker accepts decimal seconds. Convert only after allocating whole frames.
    private func argument(_ frames: Int) -> String {
        let seconds = Double(frames) / Double(timeline.frameRate)
        var value = String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), seconds)
        while value.contains(".") && value.last == "0" { value.removeLast() }
        if value.last == "." { value.removeLast() }
        return value
    }

    func arguments(worker: URL) -> [String] {
        var arguments = [
            worker.path,
            "--input", inputFolder.path,
            "--duration", argument(timeline.totalFrames),
            "--fps", String(timeline.frameRate),
            "--output", outputURL.path,
            "--overwrite"
        ]
        if profile == .err { arguments += ["--profile", "err"] }
        if let soundtrack { arguments += ["--audio", soundtrack.url.path] }
        for image in images {
            arguments += ["--image", image.url.path]
        }
        for frames in timeline.holdFrames {
            arguments += ["--hold-time", argument(frames)]
        }
        for (image, frames) in zip(images.dropLast(), timeline.transitionFrames) {
            arguments += ["--transition-spec", image.transitionName, argument(frames)]
        }
        if timeline.fadeInFrames > 0 { arguments += ["--fade-in", argument(timeline.fadeInFrames)] }
        if timeline.fadeOutFrames > 0 { arguments += ["--fade-out", argument(timeline.fadeOutFrames)] }
        return arguments
    }

    func start(worker: URL) throws -> (process: Process, lines: AsyncStream<String>) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = arguments(worker: worker)
        process.currentDirectoryURL = inputFolder

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["FILMISH_PROGRESS"] = "1"
        process.environment = environment

        return (process, try ProcessRunner.start(process))
    }

    nonisolated static func workerScriptURL() -> URL? {
        if let bundled = Bundle.main.url(forResource: "filmish", withExtension: "sh") {
            return bundled
        }
        let development = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .deletingLastPathComponent()
            .appendingPathComponent("filmish.sh")
        return FileManager.default.fileExists(atPath: development.path) ? development : nil
    }

    nonisolated static func readTransitions() async -> [String] {
        guard let ffmpeg = ProcessRunner.ffmpegURL(named: "ffmpeg") else { return [] }
        let result = await ProcessRunner.runProbe(executable: ffmpeg, arguments: ["-hide_banner", "-h", "filter=xfade"])
        guard result.status == 0 else { return [] }

        var names: [String] = []
        var reading = false
        for rawLine in result.output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("transition ") {
                reading = true
                continue
            }
            if line.hasPrefix("duration ") { break }
            guard reading else { continue }
            let fields = line.split(whereSeparator: { $0.isWhitespace })
            if fields.count >= 2, fields[0] != "custom", Int(fields[1]) != nil {
                names.append(String(fields[0]))
            }
        }
        return names
    }
}
