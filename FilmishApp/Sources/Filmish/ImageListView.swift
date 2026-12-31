import SwiftUI
import ImageIO
import AppKit

struct ImageListView: View {
    @EnvironmentObject private var model: AppModel
    let compact: Bool

    var body: some View {
        let timeline = try? model.timeline.get()
        GroupBox {
            imageToolbar
            if model.profile == .err {
                let flagged = model.images.filter { !$0.sourceWarnings.isEmpty }
                if !flagged.isEmpty {
                    DisclosureGroup {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(flagged) { image in
                                    Text(image.name).bold().help(image.url.path)
                                    Text(image.sourceWarnings.joined(separator: " "))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                        }
                        .frame(height: 82)
                        .font(.caption)
                    } label: {
                        Label("ERR source warnings (\(flagged.count)) · Export assumes sRGB", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            Divider()
            if model.isScanning {
                ProgressView("Reading image dimensions…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.images.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No Images").font(.headline)
                    Text("Drop images here or click Add Images…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    if !compact {
                        HStack {
                            Text("#").fontWeight(.semibold).frame(width: 28, alignment: .trailing)
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            Text("Preview").fontWeight(.semibold).frame(width: 54)
                            Text("File").fontWeight(.semibold)
                            Spacer()
                            Text("Fade Type").fontWeight(.semibold).frame(width: 145, alignment: .leading)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Fade Time").fontWeight(.semibold)
                                Text("seconds")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 100, alignment: .leading)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Clear Display").fontWeight(.semibold)
                                Text("seconds; blank = Auto")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 145, alignment: .leading)
                            Text("Dimensions").fontWeight(.semibold).frame(width: 95, alignment: .trailing)
                            Text("").frame(width: 18)
                            Text("Action").fontWeight(.semibold).frame(width: 68)
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                        Divider()
                    }
                    List(selection: $model.selectedImageID) {
                        ForEach(Array(model.images.enumerated()), id: \.element.id) { index, image in
                            let layout = compact
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                : AnyLayout(HStackLayout())
                            layout {
                                HStack {
                                    Text("\(index + 1)")
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28, alignment: .trailing)
                                    Image(systemName: "line.3.horizontal").accessibilityHidden(true)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 18)
                                    ImageThumbnail(url: image.url, thumbnailID: image.thumbnailID).accessibilityHidden(true)
                                    Text(image.name).lineLimit(1).truncationMode(.middle).help(image.url.path)
                                    Spacer()
                                    if compact {
                                        Text(image.dimensions).foregroundStyle(.secondary)
                                    }
                                }
                                HStack {
                                    if index < model.images.count - 1 {
                                        Picker("Fade type", selection: transitionNameBinding(for: image.id)) {
                                            ForEach(model.transitions, id: \.self) { transition in
                                                Text(transition == "none" ? "None (hard cut)" : transition)
                                                    .tag(transition)
                                            }
                                        }
                                        .labelsHidden()
                                        .frame(width: 145)
                                        .accessibilityLabel("Fade type after \(image.name)")

                                        DecimalSecondsTextField(
                                            value: transitionDurationBinding(for: image.id),
                                            accessibilityLabel: String(localized: "Fade duration after \(image.name) in seconds")
                                        )
                                        .frame(width: 100, alignment: .leading)
                                        .help("Fade duration in seconds")
                                        .disabled(image.transitionName == "none")
                                    } else {
                                        Text("End of slideshow")
                                            .foregroundStyle(.secondary)
                                            .frame(width: 145, alignment: .leading)
                                        Text("—")
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 100, alignment: .leading)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        if compact { Text("Clear display (s)").font(.caption) }
                                        fixedDisplayField(for: image)
                                        if let timeline {
                                            let actual = Double(timeline.holdFrames[index]) / Double(timeline.frameRate)
                                            Text("Actual: \(actual, format: .number.precision(.fractionLength(0...3))) s")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                        } else {
                                            Text("Actual: —")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .frame(width: 145, alignment: .leading)
                                    if compact {
                                        Spacer()
                                    } else {
                                        Text(image.dimensions)
                                            .monospacedDigit()
                                            .foregroundColor(image.isReadable ? Color.secondary : Color.red)
                                            .frame(width: 95, alignment: .trailing)
                                    }
                                    let warning = model.profile == .err && !image.sourceWarnings.isEmpty
                                    let detail = image.probeError ?? (warning
                                        ? image.sourceWarnings.joined(separator: " ")
                                        : String(localized: "Image dimensions read successfully."))
                                    Image(systemName: !image.isReadable || warning ? "exclamationmark.triangle.fill" : "checkmark.circle")
                                        .foregroundStyle(!image.isReadable ? Color.red : (warning ? Color.orange : Color.secondary))
                                        .accessibilityLabel(Text("\(image.name): \(detail)"))
                                        .help(detail)
                                        .frame(width: 18)
                                    Button("Remove") {
                                        model.removeImage(image.id)
                                    }
                                    .accessibilityLabel("Remove \(image.name) from slideshow")
                                    .frame(width: 68)
                                    .disabled(model.isRendering)
                                    .help("Remove this image from the slideshow. The image file will not be deleted.")
                                }
                            }
                            .tag(image.id)
                        }
                        .onMove(perform: model.moveImages)
                    }
                    .listStyle(.plain)
                }
            }
        }
        .frame(minHeight: 190)
    }

    private var imageToolbar: some View {
        HStack {
            Text("Images (\(model.images.count))")
            Button("Remove All", role: .destructive) { model.removeAllImages() }
                .disabled(model.images.isEmpty || model.isScanning || model.isRendering)
                .help("Remove all images from the slideshow. Original files are kept.")
                .accessibilityIdentifier("removeAll")
            if !compact {
                Text("Drag rows to reorder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { model.moveSelected(by: -1) } label: {
                Label("Move image up", systemImage: "arrow.up")
            }
            .labelStyle(.iconOnly)
            .disabled(!model.canMoveSelected(by: -1))
            .help("Move selected image up (⌥⌘↑)")
            Button { model.moveSelected(by: 1) } label: {
                Label("Move image down", systemImage: "arrow.down")
            }
            .labelStyle(.iconOnly)
            .disabled(!model.canMoveSelected(by: 1))
            .help("Move selected image down (⌥⌘↓)")
            Button("Reset to Alphabetical") { model.resetToAlphabeticalOrder() }
                .disabled(model.images.count < 2 || model.isAlphabeticalOrder || model.isRendering)
        }
    }

    private func transitionNameBinding(for imageID: UUID) -> Binding<String> {
        Binding(
            get: { model.images.first(where: { $0.id == imageID })?.transitionName ?? "none" },
            set: { model.setTransitionName($0, for: imageID) }
        )
    }

    private func transitionDurationBinding(for imageID: UUID) -> Binding<Double> {
        Binding(
            get: { model.images.first(where: { $0.id == imageID })?.transitionDurationSeconds ?? 1.0 },
            set: { model.setTransitionDuration($0, for: imageID) }
        )
    }

    private func fixedDisplayBinding(for imageID: UUID) -> Binding<String> {
        Binding(
            get: { model.images.first(where: { $0.id == imageID })?.fixedDisplaySecondsText ?? "" },
            set: { model.setFixedDisplaySecondsText($0, for: imageID) }
        )
    }

    private func fixedDisplayField(for image: ImageInfo) -> some View {
        let text = image.fixedDisplaySecondsText
        let invalid = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && TimelineCalculator.parseDecimalSeconds(text) == nil
        return TextField("Auto", text: fixedDisplayBinding(for: image.id))
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .foregroundStyle(invalid ? Color.red : Color.primary)
            .frame(width: 78, height: 25)
            .accessibilityLabel("Clear display time for \(image.name) in seconds")
            .help("Leave blank to divide the remaining time automatically. Fades are not included.")
    }
}

actor ThumbnailCache {
    static let shared = ThumbnailCache()
    private let images = NSCache<NSUUID, CGImage>()

    init() {
        images.totalCostLimit = 16 * 1024 * 1024
        images.countLimit = 512
    }

    func thumbnail(for url: URL, id: UUID) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let image = images.object(forKey: id as NSUUID) { return image }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 88
        ]
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            images.setObject(image, forKey: id as NSUUID, cost: image.bytesPerRow * image.height)
            return image
        }
        return nil
    }
}

private struct ImageThumbnail: View {
    let url: URL
    let thumbnailID: UUID
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 2)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: thumbnailID) {
            thumbnail = nil
            let result = await ThumbnailCache.shared.thumbnail(for: url, id: thumbnailID)
            guard !Task.isCancelled else { return }
            thumbnail = result
        }
        .frame(width: 44, height: 44)
        .background(.black.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .clipped()
        .frame(width: 54)
    }
}
