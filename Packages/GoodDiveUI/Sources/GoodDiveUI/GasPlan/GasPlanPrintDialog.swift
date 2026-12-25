import SwiftUI
import GoodDiveDomain

/// Secondary `Print notecards…` dialog (SPEC §6.3, prototype variant 6).
///
/// Multi-select checkbox list of cylinder sets, live card → sheet count and
/// Print. Deliberately no preview: the in-app table already is the notecard
/// layout.
struct GasPlanPrintDialog: View {
    let model: GasPlanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Print notecards")
                .font(.headline)

            Text(model.printDialogGeometryHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.options) { option in
                        let isSelected = model.printSelection.contains(option.id)
                        Button {
                            model.togglePrintSelection(id: option.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                Text(option.name)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                Text(option.ratedFillText)
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 5)
                            .padding(.horizontal, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isSelected ? Color.accentColor.opacity(0.08) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(option.name), \(option.ratedFillText)")
                        .accessibilityValue(isSelected ? "Selected" : "Not selected")
                    }
                }
            }
            .frame(minHeight: 180, maxHeight: 300)

            Text(model.printCountText)
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") {
                    model.closePrintDialog()
                }
                .buttonStyle(GasPlanGhostButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button(model.printButtonTitle) {
                    if let document = model.confirmPrint() {
                        GasPlanNotecardPrinter.printNotecards(document)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canPrint)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(
            minWidth: 340,
            idealWidth: 420,
            maxWidth: 460,
            minHeight: 320,
            maxHeight: 560
        )
    }
}
