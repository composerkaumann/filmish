import Foundation

enum HoldAllocationError: Error, Equatable {
    case fixedTimesExceedAvailable
    case automaticTimesTooShort
    case allFixedTimesDoNotMatch
}

struct Timeline {
    let frameRate: Int
    let totalFrames: Int
    let holdFrames: [Int]
    let transitionFrames: [Int]
    let fadeInFrames: Int
    let fadeOutFrames: Int

    func displayTime(at index: Int) -> String {
        TimelineCalculator.secondsDisplay(Double(holdFrames[index]) / Double(frameRate))
    }
}

struct TimingError: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

struct TimelineCalculator {
    let durationSeconds: Double
    let frameRate: Int
    let fadeIn: Double?
    let fadeOut: Double?

    func calculate(images: [ImageInfo], transitions: [String]) throws(TimingError) -> Timeline {
        guard durationSeconds.isFinite, durationSeconds > 0 else {
            throw TimingError("Total duration must be a positive number of seconds.")
        }
        guard let totalFrames = Self.roundedFrames(seconds: durationSeconds, fps: frameRate) else {
            throw TimingError("Total duration is outside the supported frame range.")
        }
        if totalFrames < 1 {
            throw TimingError("Total duration is too short at \(frameRate) fps.")
        }

        var boundaryFrames: [Int] = []
        for (index, image) in images.dropLast().enumerated() {
            if image.transitionName == "none" {
                boundaryFrames.append(0)
                continue
            }
            if !transitions.contains(image.transitionName) {
                throw TimingError("Fade \(index + 1) uses a transition that is not available in this FFmpeg installation.")
            }
            guard image.transitionDurationSeconds.isFinite, image.transitionDurationSeconds > 0 else {
                throw TimingError("Fade \(index + 1) must have a positive duration in seconds.")
            }
            guard let frames = Self.roundedFrames(seconds: image.transitionDurationSeconds, fps: frameRate), frames > 0 else {
                throw TimingError("Fade \(index + 1) is too short at \(frameRate) fps.")
            }
            boundaryFrames.append(frames)
        }

        let start = try edgeFrames(fadeIn, label: "Fade-in")
        let end = try edgeFrames(fadeOut, label: "Fade-out")
        var remaining = totalFrames
        for frames in boundaryFrames + [start, end] {
            guard frames <= remaining else {
                throw TimingError("Fade durations exceed the available video frames.")
            }
            remaining -= frames
        }

        var fixedDisplaySeconds: [Double?] = []
        for (index, image) in images.enumerated() {
            let value = image.fixedDisplaySecondsText.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                fixedDisplaySeconds.append(nil)
                continue
            }
            guard let seconds = Self.parseDecimalSeconds(value) else {
                throw TimingError("Clear display time for image \(index + 1) must be a positive decimal number, such as 1.2, or left blank for Auto.")
            }
            if Self.roundedFrames(seconds: seconds, fps: frameRate) == 0 {
                throw TimingError("Clear display time for image \(index + 1) is too short at \(frameRate) fps.")
            }
            fixedDisplaySeconds.append(seconds)
        }

        switch Self.allocateHoldFrames(
            totalFrames: totalFrames,
            transitionFrames: totalFrames - remaining,
            fixedDisplaySeconds: fixedDisplaySeconds,
            fps: frameRate
        ) {
        case .success(let holds):
            return Timeline(frameRate: frameRate, totalFrames: totalFrames, holdFrames: holds,
                            transitionFrames: boundaryFrames, fadeInFrames: start, fadeOutFrames: end)
        case .failure(.fixedTimesExceedAvailable):
            throw TimingError("The fixed clear display times and fades exceed the total video duration.")
        case .failure(.automaticTimesTooShort):
            throw TimingError("The fixed clear display times and fades leave no usable time for every Auto image.")
        case .failure(.allFixedTimesDoNotMatch):
            throw TimingError("Every image has a fixed clear display time, but those times and the fades do not match the total video duration. Leave at least one image on Auto or adjust the times.")
        }
    }

    private func edgeFrames(_ seconds: Double?, label: String) throws(TimingError) -> Int {
        guard let seconds else { return 0 }
        guard seconds.isFinite, seconds > 0 else {
            throw TimingError("\(label) must have a positive duration in seconds.")
        }
        guard let frames = Self.roundedFrames(seconds: seconds, fps: frameRate), frames > 0 else {
            throw TimingError("\(label) is too short at \(frameRate) fps.")
        }
        return frames
    }

    nonisolated static func roundedFrames(seconds: Double, fps: Int) -> Int? {
        guard fps > 0, seconds > 0 else { return nil }
        return Int(exactly: (seconds * Double(fps)).rounded())
    }

    nonisolated static func parseDecimalSeconds(_ text: String) -> Double? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !normalized.isEmpty,
              let value = Double(normalized), value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    nonisolated static func secondsDisplay(_ seconds: Double) -> String {
        var value = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), seconds)
        while value.contains(".") && value.last == "0" { value.removeLast() }
        if value.last == "." { value.removeLast() }
        return value
    }

    nonisolated static func allocateHoldFrames(
        totalFrames: Int,
        transitionFrames: Int,
        fixedDisplaySeconds: [Double?],
        fps: Int
    ) -> Result<[Int], HoldAllocationError> {
        guard fps > 0, transitionFrames >= 0, totalFrames >= transitionFrames else {
            return .failure(.fixedTimesExceedAvailable)
        }
        let clearBudget = totalFrames - transitionFrames
        var result = Array(repeating: 0, count: fixedDisplaySeconds.count)
        var automaticIndices: [Int] = []
        var fixedTotal = 0

        for (index, seconds) in fixedDisplaySeconds.enumerated() {
            if let seconds {
                guard let frames = roundedFrames(seconds: seconds, fps: fps),
                      frames > 0, frames <= clearBudget - fixedTotal else {
                    return .failure(.fixedTimesExceedAvailable)
                }
                result[index] = frames
                fixedTotal += frames
            } else {
                automaticIndices.append(index)
            }
        }

        let remaining = clearBudget - fixedTotal
        guard !automaticIndices.isEmpty else {
            return remaining == 0 ? .success(result) : .failure(.allFixedTimesDoNotMatch)
        }
        guard remaining >= automaticIndices.count else { return .failure(.automaticTimesTooShort) }

        let base = remaining / automaticIndices.count
        let extra = remaining % automaticIndices.count
        for (offset, index) in automaticIndices.enumerated() {
            result[index] = base + (offset < extra ? 1 : 0)
        }
        return .success(result)
    }
}
