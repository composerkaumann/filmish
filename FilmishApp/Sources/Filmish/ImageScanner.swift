import Foundation
import ImageIO

enum ImageScanner {
    static let extensions = ["jpg", "jpeg", "png", "webp", "bmp", "tif", "tiff"]

    static func supports(_ url: URL) -> Bool {
        url.isFileURL && extensions.contains(url.pathExtension.lowercased())
    }

    nonisolated static func scanFolder(_ folder: URL) async throws -> [ImageInfo] {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        )

        let imageURLs = try urls.filter { url in
            guard supports(url) else { return false }
            return try url.resourceValues(forKeys: Set(keys)).isRegularFile == true
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        return try await scanFiles(imageURLs)
    }

    static func scanFiles(_ imageURLs: [URL]) async throws -> [ImageInfo] {
        let ffprobe = ProcessRunner.ffmpegURL(named: "ffprobe")
        var images: [ImageInfo] = []
        images.reserveCapacity(imageURLs.count)
        for url in imageURLs {
            try Task.checkCancellation()
            if let size = imageMetadata(for: url) {
                images.append(ImageInfo(name: url.lastPathComponent, url: url,
                                        dimensions: "\(size.width)×\(size.height)",
                                        width: size.width, height: size.height, probeError: nil,
                                        sourceWarnings: size.warnings))
            } else if let ffprobe {
                var image = await probeImage(url, using: ffprobe)
                image.sourceWarnings = [String(localized: "Could not verify bit depth, alpha or color profile.")]
                images.append(image)
            } else {
                images.append(ImageInfo(name: url.lastPathComponent, url: url, dimensions: "UNREADABLE",
                                        width: nil, height: nil,
                                        probeError: "FFprobe was not found and macOS ImageIO could not read the file."))
            }
        }
        return images
    }

    nonisolated private static func probeImage(_ url: URL, using ffprobe: URL) async -> ImageInfo {
        let result = await ProcessRunner.runProbe(
            executable: ffprobe,
            arguments: ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=s=x:p=0", "--", url.path]
        )
        let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "x")
            if parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]) {
                return ImageInfo(name: url.lastPathComponent, url: url, dimensions: "\(width)×\(height)", width: width, height: height, probeError: nil)
            }
        }

        let detail = result.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = detail.isEmpty ? "Neither FFprobe nor macOS ImageIO could read this file." : detail
        return ImageInfo(name: url.lastPathComponent, url: url, dimensions: "UNREADABLE", width: nil, height: nil, probeError: reason)
    }

    nonisolated static func alphabeticallySorted(_ images: [ImageInfo]) -> [ImageInfo] {
        images.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    nonisolated static func mergeScannedImages(_ scanned: [ImageInfo], preserving previous: [ImageInfo]) -> [ImageInfo] {
        guard !previous.isEmpty else { return alphabeticallySorted(scanned) }

        let previousByPath = Dictionary(uniqueKeysWithValues: previous.map { ($0.url.path, $0) })
        let scannedByPath = Dictionary(uniqueKeysWithValues: scanned.map { ($0.url.path, $0) })
        let preserved = previous.compactMap { old -> ImageInfo? in
            guard var refreshed = scannedByPath[old.url.path] else { return nil }
            refreshed.id = old.id
            refreshed.transitionName = old.transitionName
            refreshed.transitionDurationSeconds = old.transitionDurationSeconds
            refreshed.fixedDisplaySecondsText = old.fixedDisplaySecondsText
            return refreshed
        }
        let newImages = alphabeticallySorted(scanned.filter { previousByPath[$0.url.path] == nil })
        return preserved + newImages
    }

    nonisolated private static func imageMetadata(for url: URL) -> (width: Int, height: Int, warnings: [String])? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else {
            return nil
        }
        var warnings: [String] = []
        let type = CGImageSourceGetType(source) as String?
        if type == "public.jpeg" {
            warnings.append(String(localized: "JPEG uses lossy compression. Prefer PNG or lossless TIFF."))
        } else if type != "public.png" && type != "public.tiff" {
            warnings.append(String(localized: "Prefer PNG or lossless TIFF."))
        }
        if let depth = properties[kCGImagePropertyDepth] as? Int {
            if depth < 16 {
                warnings.append(String(localized: "\(depth)-bit source. Prefer 16 bits per channel for gradients."))
            }
        } else {
            warnings.append(String(localized: "Unknown bit depth."))
        }
        if properties[kCGImagePropertyHasAlpha] as? Bool == true {
            warnings.append(String(localized: "Alpha channel detected. Flatten onto the intended background."))
        }
        if properties[kCGImagePropertyColorModel] as? String != "RGB" {
            warnings.append(String(localized: "Export the artwork in RGB color mode."))
        }
        let profile = properties[kCGImagePropertyProfileName] as? String
        let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        if let profile, !profile.isEmpty {
            if !profile.lowercased().hasPrefix("srgb") {
                warnings.append(String(localized: "Profile: \(profile). Convert to sRGB before export."))
            }
        } else if png?[kCGImagePropertyPNGsRGBIntent] == nil {
            warnings.append(String(localized: "No confirmed sRGB profile. Filmish assumes sRGB."))
        }
        return (width, height, warnings)
    }
}
