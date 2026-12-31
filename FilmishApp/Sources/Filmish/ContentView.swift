import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    @State private var dropTargeted = false

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    Group {
                        dependencySection
                        folderSection
                        profileSection
                        optionsSection
                        fadeInSection
                        sameFadesSection
                        ImageListView(compact: geometry.size.width < 1050)
                            .frame(height: max(245, geometry.size.height - 540))
                        fadeOutSection
                        soundtrackSection
                        outputSection
                    }
                    .disabled(model.isRendering)
                    ExportControls()
                }
                .padding(18)
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.isRendering, !model.isScanning, !model.readingAudio else { return false }
            let audio = urls.filter(Soundtrack.supports)
            let images = urls.filter(ImageScanner.supports)
            guard audio.count <= 1 else {
                model.errorMessage = String(localized: "Drop only one soundtrack at a time.")
                return true
            }
            guard !images.isEmpty || !audio.isEmpty else {
                model.errorMessage = String(localized: "Drop supported images or one stereo WAV, AAC or M4A file.")
                return true
            }
            Task {
                if let track = audio.first { await model.loadAudio(track) }
                if !images.isEmpty { await model.addImages(images) }
            }
            return true
        } isTargeted: { targeted in
            dropTargeted = targeted
        }
        .overlay {
            if dropTargeted && !model.isRendering && !model.isScanning {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(5)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private var dependencySection: some View {
        if !model.toolDetails.isEmpty {
            HStack {
                Text(verbatim: model.toolDetails)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                Spacer()
                if model.dependenciesAvailable {
                    Button("Check Again") { model.refreshDependencies() }
                }
            }
            if model.olderFFmpeg {
                Label("Filmish was tested with FFmpeg 9.1. Verify exports with this older version.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
        if !model.dependenciesAvailable {
            GroupBox {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("\(model.missingDependencyNames) Not Found")
                            .font(.headline)
                        Text("Run one of these commands in Terminal with Homebrew or MacPorts:")
                            .foregroundStyle(.secondary)
                        Text(verbatim: "brew install ffmpeg\nsudo port install ffmpeg")
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                        HStack(spacing: 14) {
                            Link("Install Homebrew", destination: URL(string: "https://brew.sh")!)
                            Link("FFmpeg Formula", destination: URL(string: "https://formulae.brew.sh/formula/ffmpeg")!)
                            Button("Check Again") { model.refreshDependencies() }
                        }
                        Text("After installation, click Check Again. Either package installs both tools.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 3)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Filmish")
                .font(.largeTitle.weight(.semibold))
            Text("Turn still images into something suspiciously movie-like.")
                .foregroundStyle(.secondary)
        }
    }

    private var folderSection: some View {
        HStack {
            Button("Choose Image Folder…") { model.chooseInputFolder() }
                .accessibilityIdentifier("chooseFolder")
            Button("Add Images…") { model.chooseImages() }
                .disabled(model.isScanning || model.isRendering)
                .accessibilityIdentifier("addImages")
                .help("Hold Command while clicking to select multiple images.")
            Text(model.inputFolder?.path ?? "No folder selected")
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(model.inputFolder == nil ? .secondary : .primary)
            Spacer()
            Button("Rescan") { model.scanAgain() }
                .disabled(model.inputFolder == nil || model.isScanning || model.isRendering)
        }
    }

    private var fadeInSection: some View {
        GroupBox("Start of Video") {
            HStack(spacing: 16) {
                Toggle("Fade in from black", isOn: $model.fadeInEnabled)
                    .accessibilityIdentifier("fadeInToggle")
                    .toggleStyle(.checkbox)
                Spacer()
                fadeTimeEditor(
                    seconds: $model.fadeInDurationSeconds,
                    enabled: model.fadeInEnabled,
                    label: String(localized: "Fade-in duration in seconds")
                )
            }
            .padding(.vertical, 2)
        }
    }

    private var sameFadesSection: some View {
        GroupBox("Between Images") {
            HStack(spacing: 10) {
                Toggle(
                    "Use the same fade between all images",
                    isOn: Binding(
                        get: { model.sameFadesEnabled },
                        set: { model.setSameFadesEnabled($0) }
                    )
                )
                .toggleStyle(.checkbox)
                Text(model.sameFadesEnabled
                     ? String(localized: "Changing one row updates every fade.")
                     : String(localized: "Each row can use its own fade type and time."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 2)
        }
    }

    private var fadeOutSection: some View {
        GroupBox("End of Video") {
            HStack(spacing: 16) {
                Toggle("Fade out to black", isOn: $model.fadeOutEnabled)
                    .toggleStyle(.checkbox)
                Spacer()
                fadeTimeEditor(
                    seconds: $model.fadeOutDurationSeconds,
                    enabled: model.fadeOutEnabled,
                    label: String(localized: "Fade-out duration in seconds")
                )
            }
            .padding(.vertical, 2)
        }
    }

    private var profileSection: some View {
        HStack {
            Picker("Export Profile", selection: Binding(get: { model.profile }, set: model.selectProfile)) {
                ForEach(ExportProfile.allCases, id: \.self) { profile in
                    Text(verbatim: profile.rawValue).tag(profile)
                }
            }
            .frame(width: 215)
            .accessibilityIdentifier("exportProfile")
            if model.profile == .err {
                Text("MOV · ProRes 422 · 10-bit · 1920 × 1080i50 TFF · Rec. 709 · Max 20 s")
                    .font(.caption)
            } else {
                Text("Original image dimensions · H.264").font(.caption)
            }
            Spacer()
        }
    }

    private var optionsSection: some View {
        GroupBox("Video Options") {
            HStack(spacing: 10) {
                Text("Total duration")
                DecimalSecondsTextField(
                    value: $model.durationSeconds,
                    accessibilityLabel: String(localized: "Total duration in seconds")
                )
                .frame(width: 86)
                .accessibilityIdentifier("totalDuration")
                Text("seconds")
                    .foregroundStyle(.secondary)

                Divider()
                    .frame(height: 24)
                    .padding(.horizontal, 8)

                Text("Frame rate")
                Picker("Frame rate", selection: $model.frameRate) {
                    Text("24 fps").tag(24)
                    Text("25 fps").tag(25)
                    Text("30 fps").tag(30)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(model.profile == .err)
                .accessibilityLabel("Frame rate")
                .frame(minWidth: 184, maxWidth: 230)
                Spacer()
            }
            .padding(.vertical, 2)
        }
    }

    private func fadeTimeEditor(seconds: Binding<Double>, enabled: Bool, label: String) -> some View {
        HStack(spacing: 7) {
            Text("Duration")
                .foregroundStyle(.secondary)
            DecimalSecondsTextField(value: seconds, accessibilityLabel: label)
                .frame(width: 78)
            Text("seconds")
                .foregroundStyle(.secondary)
        }
        .disabled(!enabled)
    }

    private var soundtrackSection: some View {
        GroupBox("Soundtrack (optional)") {
            VStack(alignment: .leading) {
                HStack {
                    Button("Add Audio…") { model.chooseAudio() }
                        .accessibilityIdentifier("addAudio")
                    if let track = model.soundtrack {
                        Text(track.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            .help(track.url.path)
                        Text("\(track.description) · Stereo · \(track.sampleRate, format: .number.grouping(.never)) Hz · \(track.seconds, format: .number.precision(.fractionLength(3))) s")
                            .font(.caption).monospacedDigit()
                    } else {
                        Text("No audio selected").foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.soundtrack != nil || model.audioError != nil {
                        Button("Remove") { model.removeAudio() }.accessibilityLabel("Remove soundtrack")
                    }
                }
                if let gap = model.audioGap, gap > 0.000001, let track = model.soundtrack {
                    Label {
                        Text("Audio is \(gap, format: .number.precision(.fractionLength(3))) s shorter than the video.")
                        if track.isAAC { Text("The track will end early.") }
                        else { Text("Silence will be added at the end.") }
                    } icon: { Image(systemName: "exclamationmark.triangle") }
                    .font(.caption).foregroundStyle(.orange)
                }
            }
            .disabled(model.readingAudio)
        }
    }

    private var outputSection: some View {
        HStack {
            Picker("Format", selection: $model.container) {
                ForEach(VideoContainer.allCases, id: \.self) { container in
                    Text(verbatim: container.rawValue.uppercased()).tag(container)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 180)
            .disabled(model.profile == .err)
            Button("Choose Output…") { model.chooseOutputFile() }
            Text(model.outputURL?.path ?? "No output selected")
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(model.outputURL == nil ? .secondary : .primary)
            Spacer()
        }
    }
}
