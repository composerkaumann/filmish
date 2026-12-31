import AppKit
import SwiftUI

#if !os(macOS) || !arch(arm64)
#error("Filmish requires macOS on Apple silicon (arm64).")
#endif

@main
struct FilmishApplication: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Filmish") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 1120, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Filmish") {
                    showAboutPanel()
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("Choose Image Folder…") { model.chooseInputFolder() }
                    .keyboardShortcut("o", modifiers: [.command])
                    .disabled(model.isRendering)
                Button("Choose Output…") { model.chooseOutputFile() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(model.isRendering)
            }
            CommandMenu("Images") {
                Button("Add Images…") { model.chooseImages() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(model.isScanning || model.isRendering)
                Button("Remove All Images") { model.removeAllImages() }
                    .disabled(model.images.isEmpty || model.isRendering || model.isScanning)
                Divider()
                Button("Rescan") { model.scanAgain() }
                    .keyboardShortcut("r", modifiers: [.command])
                    .disabled(model.inputFolder == nil || model.isScanning || model.isRendering)
                Button("Reset to Alphabetical") { model.resetToAlphabeticalOrder() }
                    .disabled(model.images.count < 2 || model.isAlphabeticalOrder || model.isRendering)
                Button("Move Image Up") { model.moveSelected(by: -1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(!model.canMoveSelected(by: -1))
                Button("Move Image Down") { model.moveSelected(by: 1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .disabled(!model.canMoveSelected(by: 1))
                Button("Remove Selected Image") {
                    if let imageID = model.selectedImageID {
                        model.removeImage(imageID)
                    }
                }
                .disabled(model.selectedImageID == nil || model.isRendering)
            }
            CommandMenu("Render") {
                Button(model.container.createTitle) { model.render() }
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(!model.canRender)
                Button("Cancel") { model.cancelRendering() }
                    .disabled(!model.isRendering || model.isCancelling)
                Divider()
                Button("Show in Finder") { model.revealOutput() }
                    .disabled(model.finishedOutput == nil)
            }
            CommandMenu("Tools") {
                Button("Check Again") { model.refreshDependencies() }
                    .disabled(model.isRendering)
            }
        }
    }

    private func showAboutPanel() {
        let icon: NSImage = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            .flatMap(NSImage.init(contentsOf:))
            ?? NSApplication.shared.applicationIconImage
            ?? NSImage(size: NSSize(width: 128, height: 128))

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .center
        paragraphStyle.lineSpacing = 3

        let credits = NSAttributedString(
            string: "Filmish — technically a movie, probably.\n\nA friendly GUI for FFmpeg, built with vibe coding and ChatGPT by Tõnis Kaumann — who knows absolutely nothing about programming. Somehow, that did not stop the app from working.\n\nTurn your images into frame-accurate MP4 or MOV slideshows, arrange them by dragging, and add transitions and fades without touching the Terminal.",
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraphStyle,
            ]
        )

        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationName: "Filmish",
            .applicationIcon: icon,
            .credits: credits,
        ])
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
