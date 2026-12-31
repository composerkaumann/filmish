import Foundation
import Testing
import XCTest
@testable import Filmish

final class ImageProbeTests: XCTestCase {
    func testAttachedPNGDimensions() async throws {
        guard let path = ProcessInfo.processInfo.environment["PNG_TEST_DIR"] else {
            throw XCTSkip("PNG_TEST_DIR was not provided")
        }

        let images = try await ImageScanner.scanFolder(URL(fileURLWithPath: path))
        XCTAssertEqual(images.count, 5)
        XCTAssertTrue(images.allSatisfy(\.isReadable))
        XCTAssertTrue(images.allSatisfy { $0.width == 1080 && $0.height == 1920 })
        XCTAssertTrue(images.allSatisfy { $0.dimensions == "1080×1920" })
    }

    func testRescanPreservesExistingOrderAndAppendsNewImagesAlphabetically() {
        let folder = URL(fileURLWithPath: "/tmp/order-test")
        let a = image(named: "a.png", in: folder)
        let b = image(named: "b.png", in: folder)
        let c = image(named: "c.png", in: folder)
        let d = image(named: "d.png", in: folder)

        let result = ImageScanner.mergeScannedImages([d, a, c, b], preserving: [c, a, b])
        XCTAssertEqual(result.map(\.name), ["c.png", "a.png", "b.png", "d.png"])
    }

    func testRescanPreservesIndividualFadeSettings() {
        let folder = URL(fileURLWithPath: "/tmp/order-test")
        var configured = image(named: "a.png", in: folder)
        configured.transitionName = "dissolve"
        configured.transitionDurationSeconds = 1.24
        configured.fixedDisplaySecondsText = "2.5"

        let result = ImageScanner.mergeScannedImages(
            [image(named: "a.png", in: folder)],
            preserving: [configured]
        )

        XCTAssertEqual(result[0].id, configured.id)
        XCTAssertEqual(result[0].transitionName, "dissolve")
        XCTAssertEqual(result[0].transitionDurationSeconds, 1.24)
        XCTAssertEqual(result[0].fixedDisplaySecondsText, "2.5")
    }

    func testAlphabeticalResetUsesNaturalFileNameOrder() {
        let folder = URL(fileURLWithPath: "/tmp/order-test")
        let images = [image(named: "10.png", in: folder), image(named: "2.png", in: folder), image(named: "1.png", in: folder)]
        XCTAssertEqual(ImageScanner.alphabeticallySorted(images).map(\.name), ["1.png", "2.png", "10.png"])
    }

    @MainActor func testMovingAnImageUpdatesPlaybackOrder() {
        let folder = URL(fileURLWithPath: "/tmp/order-test")
        let model = AppModel()
        model.images = [image(named: "a.png", in: folder), image(named: "b.png", in: folder), image(named: "c.png", in: folder)]

        model.moveImages(from: IndexSet(integer: 0), to: 3)

        XCTAssertEqual(model.images.map(\.name), ["b.png", "c.png", "a.png"])
    }

    func testLinkedFadeChangeUpdatesEveryImage() async {
        await MainActor.run {
            let folder = URL(fileURLWithPath: "/tmp/order-test")
            let model = AppModel()
            model.images = [
                image(named: "a.png", in: folder),
                image(named: "b.png", in: folder),
                image(named: "c.png", in: folder),
            ]

            model.setTransitionName("dissolve", for: model.images[1].id)
            model.setTransitionDuration(1.3, for: model.images[1].id)

            XCTAssertTrue(model.images.allSatisfy { $0.transitionName == "dissolve" })
            XCTAssertTrue(model.images.allSatisfy { $0.transitionDurationSeconds == 1.3 })
        }
    }

    func testUnlinkedFadeChangeUpdatesOnlyOneImage() async {
        await MainActor.run {
            let folder = URL(fileURLWithPath: "/tmp/order-test")
            let model = AppModel()
            model.images = [
                image(named: "a.png", in: folder),
                image(named: "b.png", in: folder),
                image(named: "c.png", in: folder),
            ]
            model.setSameFadesEnabled(false)

            model.setTransitionName("wipeleft", for: model.images[1].id)
            model.setTransitionDuration(0.2, for: model.images[1].id)

            XCTAssertEqual(model.images.map(\.transitionName), ["none", "wipeleft", "none"])
            XCTAssertEqual(model.images.map(\.transitionDurationSeconds), [1.0, 0.2, 1.0])
        }
    }

    func testFixedDisplayTimeNeverPropagatesWithLinkedFades() async {
        await MainActor.run {
            let folder = URL(fileURLWithPath: "/tmp/order-test")
            let model = AppModel()
            model.images = [
                image(named: "a.png", in: folder),
                image(named: "b.png", in: folder),
                image(named: "c.png", in: folder),
            ]

            model.setFixedDisplaySecondsText("2.5", for: model.images[1].id)

            XCTAssertEqual(model.images.map(\.fixedDisplaySecondsText), ["", "2.5", ""])
        }
    }

    func testRemovingImageOnlyChangesSlideshowList() async {
        await MainActor.run {
            let folder = URL(fileURLWithPath: "/tmp/order-test")
            let model = AppModel()
            model.images = [
                image(named: "correct.png", in: folder),
                image(named: "wrong-size.png", in: folder),
                image(named: "also-correct.png", in: folder),
            ]
            let removedID = model.images[1].id
            model.selectedImageID = removedID

            model.removeImage(removedID)

            XCTAssertEqual(model.images.map(\.name), ["correct.png", "also-correct.png"])
            XCTAssertFalse(model.images.contains { $0.id == removedID })
            XCTAssertNil(model.selectedImageID)
        }
    }

    func testDecimalSecondsRoundToNearestFrame() {
        XCTAssertEqual(TimelineCalculator.roundedFrames(seconds: 1.2, fps: 24), 29)
        XCTAssertEqual(TimelineCalculator.roundedFrames(seconds: 1.2, fps: 25), 30)
        XCTAssertEqual(TimelineCalculator.roundedFrames(seconds: 1.2, fps: 30), 36)
    }

    func testFixedAndAutomaticDisplayAllocation() throws {
        let result = TimelineCalculator.allocateHoldFrames(
            totalFrames: 300,
            transitionFrames: 30,
            fixedDisplaySeconds: [2.0, nil, nil],
            fps: 30
        )
        XCTAssertEqual(try result.get(), [60, 105, 105])
    }

    func testEdgeFadesReduceAutomaticClearDisplayTime() throws {
        let result = TimelineCalculator.allocateHoldFrames(
            totalFrames: 300,
            transitionFrames: 30 + 12 + 18,
            fixedDisplaySeconds: [2.0, nil, nil],
            fps: 30
        )
        XCTAssertEqual(try result.get(), [60, 90, 90])
    }

    func testAutomaticDisplayAllocationMayDifferByOneFrame() throws {
        let result = TimelineCalculator.allocateHoldFrames(
            totalFrames: 101,
            transitionFrames: 20,
            fixedDisplaySeconds: [nil, nil, nil],
            fps: 30
        )
        XCTAssertEqual(try result.get(), [27, 27, 27])
    }

    func testAllFixedDisplayTimesMustExactlyFillClearBudget() {
        let result = TimelineCalculator.allocateHoldFrames(
            totalFrames: 300,
            transitionFrames: 30,
            fixedDisplaySeconds: [2.0, 3.0, 3.0],
            fps: 30
        )
        XCTAssertEqual(result, .failure(.allFixedTimesDoNotMatch))
    }

    func testFixedDisplayTimesCannotConsumeAutomaticRows() {
        let result = TimelineCalculator.allocateHoldFrames(
            totalFrames: 100,
            transitionFrames: 20,
            fixedDisplaySeconds: [2.65, nil],
            fps: 30
        )
        XCTAssertEqual(result, .failure(.automaticTimesTooShort))
    }

    private func image(named name: String, in folder: URL) -> ImageInfo {
        ImageInfo(
            name: name,
            url: folder.appendingPathComponent(name),
            dimensions: "100×100",
            width: 100,
            height: 100,
            probeError: nil
        )
    }
}


struct StageOneTests {
    @Test func frameLimits() {
        for seconds in [1e20, Double.infinity, .nan, -1] {
            #expect(TimelineCalculator.roundedFrames(seconds: seconds, fps: 30) == nil)
        }
        let allocation = TimelineCalculator.allocateHoldFrames(
            totalFrames: Int.max, transitionFrames: 0,
            fixedDisplaySeconds: [5e18, 5e18], fps: 1
        )
        #expect(allocation == .failure(.fixedTimesExceedAvailable))
    }

    @Test @MainActor func invalidTimesBlockPreviewAndExport() {
        let model = AppModel()
        let file = URL(fileURLWithPath: "/tmp/test.png")
        model.inputFolder = file.deletingLastPathComponent()
        model.outputURL = file.deletingPathExtension().appendingPathExtension("mp4")
        let image = ImageInfo(name: "test.png", url: file, dimensions: "64×64",
                              width: 64, height: 64, probeError: nil)
        model.images = [image]
        model.images[0].fixedDisplaySecondsText = "1e20"
        #expect((try? model.timeline.get()) == nil)
        #expect(!model.canRender)
        model.images[0].fixedDisplaySecondsText = ""
        model.durationSeconds = 1e20
        #expect((try? model.timeline.get()) == nil)
        #expect(!model.canRender)
        model.durationSeconds = 3e17
        model.fadeInEnabled = true
        model.fadeOutEnabled = true
        model.fadeInDurationSeconds = 2e17
        model.fadeOutDurationSeconds = 2e17
        #expect((try? model.timeline.get()) == nil)
        #expect(!model.canRender)
    }

    @Test @MainActor func latestScanWins() async {
        let model = AppModel()
        let first = URL(fileURLWithPath: "/tmp/first")
        let second = URL(fileURLWithPath: "/tmp/second")
        let (gate, release) = AsyncStream<Void>.makeStream()
        model.inputFolder = first
        let slow = Task {
            await model.scanImages(in: first) { _ in
                for await _ in gate { break }
                return []
            }
        }
        while !model.isScanning { await Task.yield() }
        model.inputFolder = second
        await model.scanImages(in: second) { folder in
            [ImageInfo(name: "second.png", url: folder.appendingPathComponent("second.png"),
                       dimensions: "64×64", width: 64, height: 64, probeError: nil)]
        }
        release.finish()
        await slow.value
        #expect(model.images.map(\.name) == ["second.png"])
        #expect(!model.isScanning)
    }
}

struct ReliabilityTests {
    @Test func drainsBothStreams() async {
        let result = await ProcessRunner.runProbe(
            executable: URL(fileURLWithPath: "/bin/bash"),
            arguments: ["-c", "head -c 524288 /dev/zero >&2; head -c 524288 /dev/zero"],
            timeout: 5
        )
        #expect(result.status == 0)
        #expect(result.output.utf8.count == 524288)
        #expect(result.errorOutput.utf8.count == 524288)
    }

    @Test func probeTimeout() async {
        let result = await ProcessRunner.runProbe(
            executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["5"], timeout: 0.1
        )
        #expect(result.status == -1)
        #expect(!result.errorOutput.isEmpty)
    }

    @Test @MainActor func failedRescanKeepsSettings() async {
        let model = AppModel()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        model.inputFolder = folder
        let image = ImageInfo(name: "a.png", url: folder.appendingPathComponent("a.png"),
                              dimensions: "64×64", width: 64, height: 64, probeError: nil,
                              fixedDisplaySecondsText: "1.5")
        model.images = [image]
        await model.scanImages(in: folder)
        #expect(model.images.first?.id == image.id)
        #expect(model.images.first?.fixedDisplaySecondsText == "1.5")
        #expect(model.errorMessage != nil)
        #expect(!model.isScanning)
    }

    @Test @MainActor func exportAndCancel() async throws {
        let model = AppModel()
        try #require(model.dependenciesAvailable)
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            model.cancelRendering()
            try? manager.removeItem(at: folder)
        }
        let input = folder.appendingPathComponent("test.png")
        let output = folder.appendingPathComponent("movie.mp4")
        let ffmpeg = try #require(ProcessRunner.ffmpegURL(named: "ffmpeg"))
        let ffprobe = try #require(ProcessRunner.ffmpegURL(named: "ffprobe"))
        let setup = await ProcessRunner.runProbe(executable: ffmpeg, arguments: [
            "-v", "error", "-f", "lavfi", "-i", "color=red:s=320x240", "-frames:v", "1", input.path
        ])
        try #require(setup.status == 0)
        model.inputFolder = folder
        model.outputURL = output
        await model.scanImages(in: folder)
        model.durationSeconds = 1
        model.render()
        try #require(model.isRendering)
        for _ in 0..<500 where model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
        try #require(model.finishedOutput == output, "\(model.logText)")
        let probe = await ProcessRunner.runProbe(executable: ffprobe, arguments: [
            "-v", "error", "-show_entries", "stream=nb_frames", "-of", "csv=p=0", output.path
        ])
        #expect(probe.output.trimmingCharacters(in: .whitespacesAndNewlines) == "30")

        let cancelled = folder.appendingPathComponent("cancel.mp4")
        model.outputURL = cancelled
        for (duration, stage) in [(600.0, "Preparing image clips"), (60.0, "Encoding final MP4")] {
            model.durationSeconds = duration
            model.render()
            for _ in 0..<500 where model.isRendering && !model.logText.contains(stage) {
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(model.logText.contains(stage), "\(model.logText)")
            try await Task.sleep(for: .milliseconds(100))
            try #require(model.isRendering)
            model.durationSeconds = 600
            model.render()
            for _ in 0..<250 where model.isRendering && !model.logText.contains("Preparing image clips") {
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(model.isRendering)
            try await Task.sleep(for: .milliseconds(100))
            let image = try #require(model.images.first)
            model.setFixedDisplaySecondsText("2", for: image.id)
            model.removeImage(image.id)
            #expect(model.images.first?.fixedDisplaySecondsText == "")
            model.cancelRendering()
            #expect(model.isCancelling)
            for _ in 0..<250 where model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
            #expect(!model.isRendering)
            #expect(!model.isCancelling)
            #expect(model.finishedOutput == nil)
            #expect(model.errorMessage != nil)
            #expect(!manager.fileExists(atPath: cancelled.path))
            let leftovers = try manager.contentsOfDirectory(atPath: folder.path)
            #expect(!leftovers.contains { $0.hasPrefix(".filmish.") })
        }
    }
}

struct TimelineExportTests {
    @Test @MainActor func switchContainer() {
        let model = AppModel()
        let original = URL(fileURLWithPath: "/tmp/my.movie.mp4")
        model.outputURL = original
        model.container = .mov
        #expect(model.outputURL?.path == "/tmp/my.movie.mov")
        model.container = .mp4
        #expect(model.outputURL == original)
    }

    @Test(arguments: [24, 25, 30], [true, false])
    func mixedTiming(frameRate: Int, withTransition: Bool) async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }

        let ffmpeg = try #require(ProcessRunner.ffmpegURL(named: "ffmpeg"))
        let ffprobe = try #require(ProcessRunner.ffmpegURL(named: "ffprobe"))
        let worker = try #require(RenderService.workerScriptURL())
        let setup = await ProcessRunner.runProbe(executable: ffmpeg, arguments: [
            "-v", "error", "-f", "lavfi", "-i", "testsrc=s=64x64", "-frames:v", "3",
            folder.appendingPathComponent("image%d.png").path
        ])
        try #require(setup.status == 0, "\(setup.errorOutput)")
        var images = try await ImageScanner.scanFolder(folder)
        try #require(images.count == 3)
        images[0].fixedDisplaySecondsText = "0,5"
        images[0].transitionName = withTransition ? "fade" : "none"
        images[0].transitionDurationSeconds = 0.25
        let calculator = TimelineCalculator(
            durationSeconds: 3, frameRate: frameRate, fadeIn: 0.25, fadeOut: 0.25
        )
        let plan = try calculator.calculate(images: images, transitions: ["none", "fade"])
        let quarter = Int((Double(frameRate) / 4).rounded())
        let fixed = (frameRate + 1) / 2
        let boundary = withTransition ? quarter : 0
        let remaining = 3 * frameRate - 2 * quarter - boundary - fixed
        #expect(plan.transitionFrames == [boundary, 0])
        #expect(plan.holdFrames == [fixed, (remaining + 1) / 2, remaining / 2])
        for container in VideoContainer.allCases {
            let output = folder.appendingPathComponent("mixed.\(container.rawValue)")
            let service = RenderService(inputFolder: folder, outputURL: output, images: images, timeline: plan)
            let args = service.arguments(worker: worker)
            let holds = args.indices.filter { args[$0] == "--hold-time" }.map { args[$0 + 1] }
            try #require(holds.count == images.count)
            for index in images.indices {
                let seconds = try #require(Double(holds[index]))
                #expect(TimelineCalculator.secondsDisplay(seconds) == plan.displayTime(at: index))
            }

            let (process, lines) = try service.start(worker: worker)
            var log = ""
            for await line in lines { log += line }
            try #require(process.terminationStatus == 0, "\(log)")
            let probe = await ProcessRunner.runProbe(executable: ffprobe, arguments: [
                "-v", "error", "-count_frames", "-show_entries", "stream=nb_read_frames",
                "-of", "csv=p=0", output.path
            ])
            #expect(probe.output.trimmingCharacters(in: .whitespacesAndNewlines) == String(plan.totalFrames))
            let brand = await ProcessRunner.runProbe(executable: ffprobe, arguments: [
                "-v", "error", "-show_entries", "format_tags=major_brand", "-of", "csv=p=0", output.path
            ])
            try #require(brand.status == 0)
            let identifier = brand.output.trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(identifier == (container == .mov ? "qt" : "isom"))
        }
    }
}

struct PerformanceRegressionTests {
    @Test @MainActor func timelineTracksEdits() throws {
        let model = AppModel()
        let image = ImageInfo(name: "a.png", url: URL(fileURLWithPath: "/tmp/a.png"),
                              dimensions: "64×64", width: 64, height: 64, probeError: nil)
        model.images = [image]
        model.durationSeconds = 2
        #expect(try model.timeline.get().holdFrames == [60])
        model.frameRate = 24
        model.fadeInEnabled = true
        model.fadeInDurationSeconds = 0.5
        #expect(try model.timeline.get().holdFrames == [36])
        model.images[0].fixedDisplaySecondsText = "3"
        #expect((try? model.timeline.get()) == nil)
        model.images[0].fixedDisplaySecondsText = "1.5"
        #expect(try model.timeline.get().holdFrames == [36])
    }

    @Test func thumbnailsRefreshAfterRescan() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appendingPathComponent("image.png")
        let ffmpeg = try #require(ProcessRunner.ffmpegURL(named: "ffmpeg"))
        let cache = ThumbnailCache()
        var rows: [ImageInfo] = []
        for width in [160, 320] {
            let result = await ProcessRunner.runProbe(executable: ffmpeg, arguments: [
                "-v", "error", "-y", "-f", "lavfi", "-i", "color=blue:s=\(width)x160",
                "-frames:v", "1", file.path
            ])
            try #require(result.status == 0)
            let scan = try await ImageScanner.scanFolder(folder)
            let previous = rows.first
            rows = ImageScanner.mergeScannedImages(scan, preserving: rows)
            let row = try #require(rows.first)
            #expect(row.width == width)
            if let previous {
                #expect(previous.id == row.id)
                #expect(previous.thumbnailID != row.thumbnailID)
            }
            let loaded = await cache.thumbnail(for: file, id: row.thumbnailID)
            let preview = try #require(loaded)
            #expect(preview.width == 88)
            #expect(preview.height == 88 * 160 / width)
            let cached = await cache.thumbnail(for: file, id: row.thumbnailID)
            #expect(preview === cached)
        }
    }
}

struct InteractionTests {
    @Test @MainActor func progressWaitsForVerification() {
        let model = AppModel()
        model.consumeOutput("PROGRESS 2 3\n", totalFrames: 100)
        #expect(model.progress == 0.4)
        model.consumeOutput("Encoding final MP4...\n", totalFrames: 100)
        model.consumeOutput("frame=50\n", totalFrames: 100)
        #expect(model.progress > 0.4 && model.progress < 0.95)
        model.consumeOutput("Verifying output...\n", totalFrames: 100)
        model.consumeOutput("PROGRESS 3 3\n", totalFrames: 100)
        #expect(model.renderStage == .verifying)
        #expect(model.progress == 0.95)
    }

    @Test @MainActor func keyboardReorderKeepsSelection() {
        let model = AppModel()
        model.images = ["a", "b", "c"].map {
            ImageInfo(name: $0, url: URL(fileURLWithPath: "/tmp/\($0)"),
                      dimensions: "64×64", width: 64, height: 64, probeError: nil)
        }
        let id = model.images[0].id
        model.selectedImageID = id
        #expect(!model.canMoveSelected(by: -1))
        model.moveSelected(by: 1)
        #expect(model.images.map(\.name) == ["b", "a", "c"])
        #expect(model.selectedImageID == id)
        model.moveSelected(by: -1)
        #expect(model.images.first?.id == id)
        model.isRendering = true
        model.moveSelected(by: 1)
        #expect(model.images.first?.id == id)
    }
}

struct ImageSelectionTests {
    @Test @MainActor func appendRescanExportAndClear() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let other = root.appendingPathComponent("Other folder")
        try manager.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let first = root.appendingPathComponent("same name.png")
        let second = other.appendingPathComponent("same name.png")
        let tool = try #require(ProcessRunner.ffmpegURL(named: "ffmpeg"))
        for (url, color) in [(first, "red"), (second, "blue")] {
            let setup = await ProcessRunner.runProbe(executable: tool, arguments: [
                "-v", "error", "-f", "lavfi", "-i", "color=\(color):s=64x64", "-frames:v", "1", url.path
            ])
            try #require(setup.status == 0)
        }
        try manager.copyItem(at: first, to: root.appendingPathComponent("unselected.png"))
        let model = AppModel()
        await model.addImages([first])
        let id = try #require(model.images.first?.id)
        model.setFixedDisplaySecondsText("0.5", for: id)
        await model.addImages([second, second, first, root.appendingPathComponent("ignore.txt")])
        #expect(model.images.map(\.url) == [first, second])
        await model.scanImages(in: root)
        #expect(model.images.map(\.url) == [first, second])
        #expect(model.images.first?.fixedDisplaySecondsText == "0.5")
        model.durationSeconds = 1
        let output = try #require(model.outputURL)
        model.render()
        try #require(model.isRendering)
        model.removeAllImages()
        #expect(model.images.count == 2)
        for _ in 0..<500 where model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
        try #require(model.finishedOutput == output, "\(model.logText)")
        model.selectedImageID = id
        model.removeAllImages()
        #expect(model.images.isEmpty)
        #expect(model.selectedImageID == nil)
        #expect(!model.canRender)
        for url in [first, second, output] {
            #expect(manager.fileExists(atPath: url.path))
        }
    }
}

struct SoundtrackTests {
    @Test @MainActor func soundtrackIsOptionalAndNeverExtendsVideo() async throws {
        let model = AppModel()
        let tool = try #require(ProcessRunner.ffmpegURL(named: "ffmpeg"))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: file) }
        let setup = await ProcessRunner.runProbe(executable: tool, arguments: [
            "-v", "error", "-f", "lavfi", "-i", "sine=duration=1:sample_rate=48000",
            "-ac", "2", "-c:a", "pcm_s24le", file.path
        ])
        try #require(setup.status == 0)
        #expect(model.soundtrack == nil)
        model.images = [ImageInfo(name: "a.png", url: file, dimensions: "64×64", width: 64, height: 64, probeError: nil)]
        model.outputURL = file.deletingPathExtension().appendingPathExtension("mov")
        model.durationSeconds = 0.5
        await model.loadAudio(file)
        #expect(model.audioGap == -0.5)
        #expect(!model.canRender)
        model.durationSeconds = 1
        #expect(model.canRender)
        #expect(model.audioGap == 0)
        model.durationSeconds = 2
        #expect(model.audioGap == 1)
        model.removeAudio()
        #expect(model.soundtrack == nil)
        #expect(model.canRender)
    }
}

struct ExportProfileTests {
    @Test @MainActor func errValidatesWithoutResizingAndRestoresNone() {
        let model = AppModel()
        model.frameRate = 24
        let url = URL(fileURLWithPath: "/tmp/digital.mp4")
        model.outputURL = url
        model.inputFolder = url.deletingLastPathComponent()
        model.images = [ImageInfo(name: "screen.png", url: url, dimensions: "1080×1920",
                                  width: 1080, height: 1920, probeError: nil)]
        #expect(model.profile == .none)
        #expect(model.canRender)
        model.selectProfile(.err)
        #expect(model.frameRate == 25)
        #expect(model.outputURL?.pathExtension == "mov")
        #expect(!model.canRender)
        #expect(model.images.first?.width == 1080)
        model.images = [ImageInfo(name: "concert.png", url: url, dimensions: "1920×1080",
                                  width: 1920, height: 1080, probeError: nil)]
        model.durationSeconds = 20
        #expect(model.canRender)
        #expect((try? model.timeline.get().totalFrames) == 500)
        model.durationSeconds = 20.01
        #expect(!model.canRender)
        model.selectProfile(.none)
        #expect(model.frameRate == 24)
        #expect(model.outputURL == url)
        #expect(model.canRender)
    }
}

struct SourceQualityTests {
    @Test func inspectSourceMetadata() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let tool = try #require(ProcessRunner.ffmpegURL(named: "ffmpeg"))
        for (file, format) in [("alpha.png", "rgba"), ("photo.jpg", "yuvj420p"), ("art.png", "rgb48be")] {
            let url = folder.appendingPathComponent(file)
            let setup = await ProcessRunner.runProbe(executable: tool, arguments: [
                "-v", "error", "-f", "lavfi", "-i", "color=blue:s=64x64",
                "-frames:v", "1", "-pix_fmt", format, url.path
            ])
            try #require(setup.status == 0)
            let scan = try await ImageScanner.scanFiles([url])
            let row = try #require(scan.first)
            #expect(row.isReadable)
            #expect(!row.sourceWarnings.isEmpty)
            if file == "alpha.png" { #expect(row.sourceWarnings.count >= 3) }
            if file == "photo.jpg" { #expect(row.sourceWarnings.count >= 2) }
            if file == "art.png" {
                let tagged = await ProcessRunner.runProbe(executable: URL(fileURLWithPath: "/usr/bin/sips"),
                    arguments: ["-e", "/System/Library/ColorSync/Profiles/sRGB Profile.icc", url.path])
                try #require(tagged.status == 0)
                let refreshed = try await ImageScanner.scanFiles([url])
                #expect(refreshed.first?.sourceWarnings == [])
            }
        }
    }
}

struct ToolDiscoveryTests {
    @Test func macPortsAndVersionAdvisory() {
        #expect(ProcessRunner.toolDirectories.prefix(2).elementsEqual(["/opt/homebrew/bin", "/opt/local/bin"]))
        #expect(ProcessRunner.predatesTestedVersion("8.2.1"))
        #expect(ProcessRunner.predatesTestedVersion("9.0"))
        #expect(!ProcessRunner.predatesTestedVersion("9.1_0"))
        #expect(!ProcessRunner.predatesTestedVersion("10.0"))
        #expect(!ProcessRunner.predatesTestedVersion("N-12345"))
    }
}
