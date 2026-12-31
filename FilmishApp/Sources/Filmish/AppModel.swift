import AppKit
import UniformTypeIdentifiers
import SwiftUI
import Foundation

enum ExportProfile: String, CaseIterable {
    case none = "None"
    case err = "ERR"
}

enum VideoContainer: String, CaseIterable {
    case mp4, mov

    var contentType: UTType { self == .mov ? .quickTimeMovie : .mpeg4Movie }
    var defaultName: String { "filmish.\(rawValue)" }
    var createTitle: LocalizedStringKey { self == .mov ? "Create MOV" : "Create MP4" }

    func destination(for url: URL) -> URL {
        let ext = url.pathExtension.lowercased()
        if ext == rawValue { return url }
        let base = VideoContainer(rawValue: ext) == nil ? url : url.deletingPathExtension()
        return base.appendingPathExtension(rawValue)
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var soundtrack: Soundtrack?
    @Published private(set) var readingAudio = false
    @Published private(set) var audioError: String?
    @Published var inputFolder: URL?
    @Published var outputURL: URL?
    private var customSettings: (container: VideoContainer, fps: Int)?
    @Published private(set) var profile: ExportProfile = .none

    func selectProfile(_ newProfile: ExportProfile) {
        guard !isRendering, newProfile != profile else { return }
        if newProfile == .err {
            customSettings = (container, frameRate)
            container = .mov
            frameRate = 25
        } else if let customSettings {
            container = customSettings.container
            frameRate = customSettings.fps
            self.customSettings = nil
        }
        profile = newProfile
        finishedOutput = nil
    }

    @Published var container: VideoContainer = .mp4 {
        didSet {
            guard oldValue != container else { return }
            if let outputURL { self.outputURL = container.destination(for: outputURL) }
            finishedOutput = nil
        }
    }
    @Published var images: [ImageInfo] = [] {
        didSet { cachedTimeline = nil }
    }
    @Published var selectedImageID: UUID?
    @Published var transitions: [String] = ["none"] {
        didSet { cachedTimeline = nil }
    }
    @Published var sameFadesEnabled = true
    @Published var durationSeconds = 10.0 {
        didSet { cachedTimeline = nil }
    }
    @Published var frameRate = 30 {
        didSet { cachedTimeline = nil }
    }
    @Published var fadeInEnabled = false {
        didSet { cachedTimeline = nil }
    }
    @Published var fadeOutEnabled = false {
        didSet { cachedTimeline = nil }
    }
    @Published var fadeInDurationSeconds = 1.0 {
        didSet { cachedTimeline = nil }
    }
    @Published var fadeOutDurationSeconds = 1.0 {
        didSet { cachedTimeline = nil }
    }
    @Published var isScanning = false
    @Published var isRendering = false
    enum RenderStage {
        case preparing, encoding, verifying
    }

    @Published private(set) var renderStage: RenderStage = .preparing
    @Published var progress = 0.0
    @Published var logText = ""
    @Published var errorMessage: String?
    @Published var finishedOutput: URL?
    @Published private(set) var ffmpegAvailable = false
    @Published private(set) var ffprobeAvailable = false

    @Published private(set) var isCancelling = false
    private var renderProcess: Process?
    private var individualFilesOnly = false

    init() {
        refreshDependencies()
    }

    var dependenciesAvailable: Bool { ffmpegAvailable && ffprobeAvailable }
    var missingDependencyNames: String {
        var missing: [String] = []
        if !ffmpegAvailable { missing.append("FFmpeg") }
        if !ffprobeAvailable { missing.append("FFprobe") }
        return missing.joined(separator: " and ")
    }
    var isAlphabeticalOrder: Bool {
        images.map(\.url.path) == ImageScanner.alphabeticallySorted(images).map(\.url.path)
    }

    private var cachedTimeline: Result<Timeline, TimingError>?

    var timeline: Result<Timeline, TimingError> {
        if let cachedTimeline { return cachedTimeline }
        let result = calculateTimeline()
        cachedTimeline = result
        return result
    }

    private func calculateTimeline() -> Result<Timeline, TimingError> {
        let calculator = TimelineCalculator(
            durationSeconds: durationSeconds, frameRate: frameRate,
            fadeIn: fadeInEnabled ? fadeInDurationSeconds : nil,
            fadeOut: fadeOutEnabled ? fadeOutDurationSeconds : nil
        )
        do {
            return .success(try calculator.calculate(images: images, transitions: transitions))
        } catch {
            return .failure(error)
        }
    }

    var audioGap: Double? {
        guard let soundtrack, case .success(let plan) = timeline else { return nil }
        return Double(plan.totalFrames) / Double(plan.frameRate) - soundtrack.seconds
    }

    func chooseAudio() {
        guard !isRendering, !readingAudio else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["wav", "m4a", "aac"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.title = String(localized: "Choose Soundtrack")
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { await self?.loadAudio(url) }
        }
    }

    func loadAudio(_ url: URL) async {
        guard !isRendering, !readingAudio else { return }
        readingAudio = true
        defer { readingAudio = false }
        do {
            soundtrack = try await Soundtrack.read(url)
            audioError = nil
            finishedOutput = nil
        } catch {
            audioError = error.localizedDescription
        }
    }

    func removeAudio() {
        guard !isRendering, !readingAudio else { return }
        soundtrack = nil
        audioError = nil
        finishedOutput = nil
    }

    var validationMessage: String? {
        if !dependenciesAvailable {
            return "\(missingDependencyNames) must be installed before creating a video."
        }
        if readingAudio { return String(localized: "Checking soundtrack…") }
        if let audioError { return audioError }
        if isScanning { return "Reading image dimensions…" }
        if images.isEmpty { return String(localized: "Add images or choose an image folder.") }
        if images.contains(where: { !$0.isReadable }) {
            return "One or more images could not be read. See the image list."
        }

        if profile == .err {
            if let image = images.first(where: { $0.width != 1920 || $0.height != 1080 }) {
                return String(localized: "ERR requires 1920 × 1080 images. \(image.name) is \(image.dimensions).")
            }
            if durationSeconds > 20 {
                return String(localized: "ERR allows a maximum duration of 20 seconds.")
            }
            if let soundtrack, soundtrack.codec != "pcm_s24le" || soundtrack.sampleRate != 48000 {
                return String(localized: "The ERR preset requires a 48 kHz, 24-bit stereo PCM WAV. Replace or remove the soundtrack.")
            }
            guard frameRate == 25, container == .mov else {
                return String(localized: "ERR requires MOV at 25 fps.")
            }
        }
        let sizes = Set(images.map(\.dimensions))
        if sizes.count > 1 { return "Image dimensions differ. All images must have the same dimensions." }
        if let first = images.first, let width = first.width, let height = first.height,
           (width % 2 != 0 || height % 2 != 0) {
            return "Image width and height must both be even for yuv420p video."
        }
        if outputURL == nil { return String(localized: "Choose an output video file.") }
        if case .failure(let error) = timeline { return error.message }
        if let gap = audioGap, gap < -0.000001 {
            return String(localized: "The soundtrack is longer than the video. Shorten the audio before exporting.")
        }
        return nil
    }

    var canRender: Bool {
        validationMessage == nil && !isRendering
    }

    private func updateFade(for imageID: UUID, change: (inout ImageInfo) -> Void) {
        guard let index = images.firstIndex(where: { $0.id == imageID }) else { return }
        change(&images[index])
        guard sameFadesEnabled else { return }

        let source = images[index]
        for otherIndex in images.indices where otherIndex != index {
            images[otherIndex].transitionName = source.transitionName
            images[otherIndex].transitionDurationSeconds = source.transitionDurationSeconds
        }
    }

    private func synchronizeFadeSettings() {
        guard let source = images.first else { return }
        for index in images.indices.dropFirst() {
            images[index].transitionName = source.transitionName
            images[index].transitionDurationSeconds = source.transitionDurationSeconds
        }
    }

    func chooseInputFolder() {
        guard !isRendering else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose Image Folder"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let self, !self.isRendering else { return }
                self.individualFilesOnly = false
                self.selectedImageID = nil
                self.inputFolder = url
                self.outputURL = url.appendingPathComponent(self.container.defaultName)
                self.finishedOutput = nil
                self.images = []
                await self.scanImages(in: url, preservingCurrentOrder: false)
            }
        }
    }

    func chooseImages() {
        guard !isRendering, !isScanning else { return }
        let panel = NSOpenPanel()
        panel.title = String(localized: "Add Images")
        panel.prompt = String(localized: "Add")
        panel.allowedContentTypes = ImageScanner.extensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = inputFolder
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in await self?.addImages(urls) }
        }
    }

    func addImages(_ urls: [URL]) async {
        guard !isRendering, !isScanning else { return }
        var paths = Set(images.map { $0.url.standardizedFileURL.path })
        let files = urls.filter { ImageScanner.supports($0) && paths.insert($0.standardizedFileURL.path).inserted }
        guard let first = files.first else {
            errorMessage = String(localized: "No new supported images to add.")
            return
        }
        let id = UUID()
        activeScanID = id
        isScanning = true
        defer {
            if activeScanID == id {
                isScanning = false
                activeScanID = nil
            }
        }
        do {
            let added = try await ImageScanner.scanFiles(files)
            guard activeScanID == id else { return }
            if inputFolder == nil {
                individualFilesOnly = true
                inputFolder = first.deletingLastPathComponent()
            }
            if outputURL == nil { outputURL = inputFolder?.appendingPathComponent(container.defaultName) }
            images.append(contentsOf: added)
            if sameFadesEnabled { synchronizeFadeSettings() }
            finishedOutput = nil
            errorMessage = files.count == urls.count ? nil : String(localized: "Skipped duplicate or unsupported files.")
        } catch {
            guard activeScanID == id else { return }
            errorMessage = error.localizedDescription
        }
    }

    func removeAllImages() {
        guard !isRendering, !isScanning else { return }
        images.removeAll()
        selectedImageID = nil
        inputFolder = nil
        individualFilesOnly = false
        finishedOutput = nil
        errorMessage = nil
    }

    func chooseOutputFile() {
        guard !isRendering else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Choose Output Video")
        panel.prompt = "Choose"
        panel.allowedContentTypes = [container.contentType]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = outputURL?.lastPathComponent ?? container.defaultName
        panel.directoryURL = outputURL?.deletingLastPathComponent() ?? inputFolder
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let self, !self.isRendering else { return }
                self.outputURL = self.container.destination(for: url)
                self.finishedOutput = nil
            }
        }
    }

    func scanAgain() {
        guard !isRendering else { return }
        guard let inputFolder else { return }
        Task { await scanImages(in: inputFolder, preservingCurrentOrder: true) }
    }

    private var activeScanID: UUID?

    func scanImages(
        in folder: URL,
        preservingCurrentOrder: Bool = true,
        scanner: @Sendable (URL) async throws -> [ImageInfo] = { try await ImageScanner.scanFolder($0) }
    ) async {
        guard !isRendering, folder == inputFolder else { return }
        let scanID = UUID()
        activeScanID = scanID
        let previousImages = preservingCurrentOrder ? images : []
        isScanning = true
        errorMessage = nil
        defer {
            if activeScanID == scanID {
                activeScanID = nil
                isScanning = false
            }
        }
        do {
            // A file selection must not import unselected siblings on rescan.
            var result = individualFilesOnly ? [] : try await scanner(folder)
            let extra = previousImages.map(\.url).filter {
                individualFilesOnly || $0.deletingLastPathComponent().standardizedFileURL.path != folder.standardizedFileURL.path
            }
            result += try await ImageScanner.scanFiles(extra)
            guard activeScanID == scanID else { return }
            images = ImageScanner.mergeScannedImages(result, preserving: previousImages)
            if sameFadesEnabled { synchronizeFadeSettings() }
        } catch {
            guard activeScanID == scanID else { return }
            errorMessage = String(localized: "Could not read the image folder. \(error.localizedDescription)")
        }
    }

    func moveImages(from offsets: IndexSet, to destination: Int) {
        guard !isRendering, !isScanning, (0...images.count).contains(destination),
              offsets.allSatisfy(images.indices.contains) else { return }
        images.move(fromOffsets: offsets, toOffset: destination)
    }

    func canMoveSelected(by step: Int) -> Bool {
        guard !isRendering, !isScanning, let selectedImageID,
              let index = images.firstIndex(where: { $0.id == selectedImageID }) else { return false }
        return images.indices.contains(index + step)
    }

    func moveSelected(by step: Int) {
        guard canMoveSelected(by: step),
              let index = images.firstIndex(where: { $0.id == selectedImageID }) else { return }
        moveImages(from: IndexSet(integer: index), to: index + step + (step > 0 ? 1 : 0))
    }

    func resetToAlphabeticalOrder() {
        guard !isRendering else { return }
        images = ImageScanner.alphabeticallySorted(images)
    }

    @Published private(set) var toolDetails = ""
    @Published private(set) var olderFFmpeg = false
    private var versionCheck: Task<Void, Never>?

    func refreshDependencies() {
        versionCheck?.cancel()
        let ffmpeg = ProcessRunner.ffmpegURL(named: "ffmpeg")
        let ffprobe = ProcessRunner.ffmpegURL(named: "ffprobe")
        ffmpegAvailable = ffmpeg != nil
        ffprobeAvailable = ffprobe != nil
        toolDetails = ""
        olderFFmpeg = false
        versionCheck = Task { [weak self] in
            var details: [String] = []
            var older = false
            for url in [ffmpeg, ffprobe].compactMap({ $0 }) {
                let version = await ProcessRunner.version(of: url)
                guard !Task.isCancelled else { return }
                let label = version ?? String(localized: "Version unavailable")
                details.append("\(url.path)  ·  \(label)")
                if url == ffmpeg, let version {
                    older = ProcessRunner.predatesTestedVersion(version)
                }
            }
            self?.toolDetails = details.joined(separator: "\n")
            self?.olderFFmpeg = older
        }

        if dependenciesAvailable {
            Task { await loadTransitions() }
        } else {
            transitions = ["none"]
        }
    }

    func loadTransitions() async {
        let loaded = await RenderService.readTransitions()
        if !loaded.isEmpty {
            transitions = ["none"] + loaded
        }
    }

    func setSameFadesEnabled(_ enabled: Bool) {
        guard !isRendering else { return }
        sameFadesEnabled = enabled
        if enabled { synchronizeFadeSettings() }
    }

    func setTransitionName(_ name: String, for imageID: UUID) {
        guard !isRendering else { return }
        updateFade(for: imageID) { $0.transitionName = name }
    }

    func setTransitionDuration(_ seconds: Double, for imageID: UUID) {
        guard !isRendering else { return }
        updateFade(for: imageID) { $0.transitionDurationSeconds = seconds }
    }

    func setFixedDisplaySecondsText(_ text: String, for imageID: UUID) {
        guard !isRendering else { return }
        guard let index = images.firstIndex(where: { $0.id == imageID }) else { return }
        images[index].fixedDisplaySecondsText = text
    }

    func removeImage(_ imageID: UUID) {
        guard !isRendering else { return }
        images.removeAll { $0.id == imageID }
        if selectedImageID == imageID { selectedImageID = nil }
    }

    func render() {
        guard canRender, let inputFolder, let outputURL,
              let worker = RenderService.workerScriptURL() else {
            if RenderService.workerScriptURL() == nil {
                errorMessage = "The bundled filmish.sh worker could not be found."
            }
            return
        }

        if FileManager.default.fileExists(atPath: outputURL.path) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Replace Existing File?"
            alert.informativeText = "A file named “\(outputURL.lastPathComponent)” already exists. Replacing it cannot be undone."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        guard case .success(let plan) = timeline else { return }
        let service = RenderService(inputFolder: inputFolder, outputURL: outputURL,
                                    images: images, timeline: plan, soundtrack: soundtrack, profile: profile)
        let process: Process
        let lines: AsyncStream<String>
        logText = ""
        errorMessage = nil
        finishedOutput = nil
        renderStage = .preparing
        progress = 0
        isRendering = true
        do {
            (process, lines) = try service.start(worker: worker)
            renderProcess = process
        } catch {
            renderProcess = nil
            isRendering = false
            errorMessage = "Could not start the rendering process: \(error.localizedDescription)"
            return
        }

        Task {
            for await line in lines { consumeOutput(line, totalFrames: plan.totalFrames) }
            renderProcess = nil
            isRendering = false
            defer { isCancelling = false }
            if process.terminationStatus == 0, FileManager.default.fileExists(atPath: outputURL.path) {
                progress = 1
                finishedOutput = outputURL
            } else if isCancelling {
                errorMessage = String(localized: "Rendering was cancelled.")
            } else {
                errorMessage = lastErrorLine() ?? "FFmpeg rendering failed."
            }
        }
    }

    func cancelRendering() {
        guard let process = renderProcess, process.isRunning, !isCancelling else { return }
        isCancelling = true
        ProcessRunner.stop(process)
    }

    func revealOutput() {
        guard let finishedOutput else { return }
        NSWorkspace.shared.activateFileViewerSelecting([finishedOutput])
    }

    func consumeOutput(_ line: String, totalFrames: Int) {
        // Reserve the final 5% for verification and publication of the video.
        if line.hasPrefix("frame="), renderStage == .encoding, totalFrames > 0,
           let frame = Int(line.dropFirst(6).trimmingCharacters(in: .whitespacesAndNewlines)) {
            progress = max(progress, min(0.95, 0.4 + 0.55 * Double(frame) / Double(totalFrames)))
            return
        }
        if line.hasPrefix("Encoding final ") {
            renderStage = .encoding
            progress = 0.4
        } else if line.hasPrefix("Verifying output...") {
            renderStage = .verifying
            progress = 0.95
        } else if line.hasPrefix("PROGRESS ") {
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            if renderStage == .preparing, parts.count == 3,
               let current = Int(parts[1]), let total = Int(parts[2]), total > 1 {
                progress = min(0.4, 0.4 * Double(current) / Double(total - 1))
            }
            return
        } else if renderStage == .encoding && line.contains("=") && !line.hasPrefix("ERROR:") {
            // Omit FFmpeg's machine-readable statistics from the technical log.
            let key = line.prefix { $0 != "=" }
            if ["fps", "stream_0_0_q", "bitrate", "total_size", "out_time_us", "out_time_ms",
                "out_time", "dup_frames", "drop_frames", "speed", "progress"].contains(String(key)) {
                return
            }
        }
        logText += line
    }

    private func lastErrorLine() -> String? {
        logText.split(separator: "\n")
            .map(String.init)
            .last(where: { $0.hasPrefix("ERROR:") })
    }

}
