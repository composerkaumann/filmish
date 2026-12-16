import SwiftUI

struct DecimalSecondsTextField: View {
    @Environment(\.locale) private var locale
    @Binding var value: Double
    let accessibilityLabel: String
    @State private var draft: String?
    @FocusState private var editing: Bool

    private var formatted: String {
        guard value > 0, value.isFinite else { return "" }
        return value.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(1...6)))
    }

    var body: some View {
        TextField("Seconds", text: Binding(
            get: { draft ?? formatted },
            set: { text in
                draft = text
                value = TimelineCalculator.parseDecimalSeconds(text) ?? 0
            }
        ))
        .focused($editing)
        .onChange(of: editing) { _, active in
            if !active && value > 0 { draft = nil }
        }
        .onChange(of: value) { _, number in
            if !editing && number > 0 { draft = nil }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .accessibilityLabel(Text(accessibilityLabel))
        .overlay {
            if value <= 0 {
                RoundedRectangle(cornerRadius: 5).stroke(.red).allowsHitTesting(false)
            }
        }
    }
}
