import SwiftUI

struct ExportControls: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        statusSection
        actionSection
    }

    @ViewBuilder
    private var statusSection: some View {
        if let message = model.validationMessage {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        if let error = model.errorMessage {
            Label(error, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .textSelection(.enabled)
        }
        if model.isRendering {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: model.progress) {
                    HStack {
                        if model.isCancelling {
                            Text("Cancelling…")
                        } else {
                            switch model.renderStage {
                            case .preparing: Text("Preparing images…")
                            case .encoding: Text("Encoding video…")
                            case .verifying: Text("Verifying video…")
                            }
                        }
                        Spacer()
                        Text(model.progress, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                    }
                    .font(.caption)
                }
            }
        } else if let output = model.finishedOutput {
            HStack {
                Label("Finished: \(output.lastPathComponent)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button("Show in Finder") { model.revealOutput() }
            }
        }
    }

    private var actionSection: some View {
        HStack {
            DisclosureGroup("Technical log") {
                ScrollView {
                    Text(model.logText.isEmpty ? "No rendering log yet." : model.logText)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
                .frame(height: 90)
                .background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
            }
            Spacer()
            if model.isRendering {
                Button("Cancel", role: .destructive) { model.cancelRendering() }
                    .disabled(model.isCancelling)
            }
            Button(model.container.createTitle) { model.render() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canRender)
                .accessibilityIdentifier("createMovie")
        }
    }
}
