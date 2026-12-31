import Foundation

struct ImageInfo: Identifiable, Sendable {
    var id = UUID()
    // Rescans preserve the row ID but must refresh previews even for replaced files.
    let thumbnailID = UUID()
    let name: String
    let url: URL
    let dimensions: String
    let width: Int?
    let height: Int?
    let probeError: String?
    var sourceWarnings: [String] = []
    var transitionName = "none"
    var transitionDurationSeconds = 1.0
    var fixedDisplaySecondsText = ""

    var isReadable: Bool { width != nil && height != nil }
}
