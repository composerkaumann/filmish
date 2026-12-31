import Foundation

enum ProcessRunner {
    nonisolated static func stop(_ process: Process) {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        // Signal a group only when the worker is its leader, never the app's group.
        let target = pid > 1 && getpgid(pid) == pid ? -pid : pid
        guard pid > 1 else { return }
        kill(target, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(target, SIGKILL) }
        }
    }

    nonisolated static var toolDirectories: [String] {
        let inherited = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return ["/opt/homebrew/bin", "/opt/local/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            + inherited.split(separator: ":").filter { $0.hasPrefix("/") }.map(String.init)
    }

    nonisolated static func version(of url: URL) async -> String? {
        let result = await runProbe(executable: url, arguments: ["-version"], timeout: 5)
        guard result.status == 0, let line = result.output.split(separator: "\n").first else { return nil }
        let fields = line.split(separator: " ")
        guard fields.count >= 3, fields[1] == "version" else { return nil }
        return String(fields[2])
    }

    nonisolated static func predatesTestedVersion(_ version: String) -> Bool {
        let parts = version.drop(while: { $0 == "n" }).split(separator: ".")
        guard parts.count >= 2, let major = Int(parts[0]),
              let minor = Int(parts[1].prefix(while: { $0.isNumber })) else { return false }
        return (major, minor) < (9, 1)
    }

    nonisolated static func ffmpegURL(named name: String) -> URL? {
        let prefixes = toolDirectories
        for prefix in prefixes {
            let url = URL(fileURLWithPath: prefix).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }

    static func start(_ process: Process) throws -> AsyncStream<String> {
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        // One reader owns the pipe until all inherited writers have closed.
        return AsyncStream<String> { continuation in
            DispatchQueue.global(qos: .utility).async {
                let handle = pipe.fileHandleForReading
                var pending = Data()
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    pending.append(chunk)
                    while let end = pending.firstIndex(of: 10) {
                        continuation.yield(String(decoding: pending[...end], as: UTF8.self))
                        pending.removeSubrange(...end)
                    }
                }
                if !pending.isEmpty { continuation.yield(String(decoding: pending, as: UTF8.self)) }
                process.waitUntilExit()
                continuation.finish()
            }
        }
    }

    nonisolated private static func drain(_ pipe: Pipe) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                continuation.resume(returning: String(decoding: data, as: UTF8.self))
            }
        }
    }

    nonisolated static func runProbe(
        executable: URL, arguments: [String], timeout: TimeInterval = 30
    ) async -> (status: Int32, output: String, errorOutput: String) {
        let process = Process()
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = errors
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }
        async let stdout = drain(output)
        async let stderr = drain(errors)
        let timedOut = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let expired = process.isRunning && exited.wait(timeout: .now() + timeout) == .timedOut
                if expired { stop(process) }
                process.waitUntilExit()
                continuation.resume(returning: expired)
            }
        }
        let streams = await (stdout, stderr)
        if timedOut { return (-1, "", String(localized: "Image or transition analysis timed out.")) }
        return (process.terminationStatus, streams.0, streams.1)
    }
}
