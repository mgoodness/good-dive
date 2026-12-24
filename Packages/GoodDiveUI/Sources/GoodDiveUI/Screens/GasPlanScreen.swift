import SwiftUI
import GoodDiveDomain

/// Gas plan screen (SPEC §6.3, prototype variant 6).
///
/// Primary: view the notecard-layout planning table for the cylinder set
/// chosen in the single-select drop-down picker. Secondary: the low-emphasis
/// `Print notecards…` ghost button opens the multi-select print dialog (no
/// preview). Gas plans are never saved.
public struct GasPlanScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @State private var model = GasPlanViewModel()

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gas plan")
                            .font(.title2.bold())
                        Text("Pick a cylinder set to view its gas plan")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Print notecards…") {
                        model.openPrintDialog()
                    }
                    .buttonStyle(GasPlanGhostButtonStyle())
                    .accessibilityIdentifier("gas-plan-print-notecards")
                }

                HStack(spacing: 10) {
                    Text("Cylinder set")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Picker(
                        "Cylinder set",
                        selection: Binding(
                            get: { model.selectedOptionID },
                            set: { id in model.selectCylinder(id: id) }
                        )
                    ) {
                        ForEach(model.options) { option in
                            Text(option.pickerLabel).tag(option.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .accessibilityIdentifier("gas-plan-cylinder-picker")

                    Spacer(minLength: 8)

                    Text(
                        "rated fill \(model.selectedOption.ratedFillText) · \(GasPlanFormatting.unitSystemName(model.unitSystem))"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Gas plan · \(model.presentation.title)")
                        .font(.headline)
                    Text(model.presentation.meta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    GasPlanNotecardTableView(presentation: model.presentation)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.secondary.opacity(0.06))
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .task {
            if !shell.isLoaded {
                await shell.load()
            }
            model.pin(
                unitSystem: shell.settings.displayUnitSystem,
                planningSCR: pinnedPlanningSCR
            )
        }
        .sheet(
            isPresented: Binding(
                get: { model.isPrintDialogPresented },
                set: { isPresented in
                    if !isPresented {
                        model.closePrintDialog()
                    }
                }
            )
        ) {
            GasPlanPrintDialog(model: model)
        }
    }

    /// Settings overrides only apply when they were entered in the same unit
    /// system the plan is pinned to; otherwise the pinned GUE default applies.
    private var pinnedPlanningSCR: Decimal? {
        guard let scr = shell.settings.defaultPlanningSCR,
              scr.unitSystem == shell.settings.displayUnitSystem
        else {
            return nil
        }
        return scr.value
    }
}
