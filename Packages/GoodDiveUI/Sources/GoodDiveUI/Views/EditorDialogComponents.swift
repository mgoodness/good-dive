import SwiftUI
import Observation

/// Shared sizing constants for modal editor dialogs.
public enum EditorDialogMetrics {
    /// Sensible macOS dialog width used when a sheet has no room to size itself.
    public static let minimumWidth: CGFloat = 420
    /// Slightly wider preferred width so grouped forms breathe on macOS.
    public static let idealWidth: CGFloat = 460
    /// Shared trailing-aligned label column width for row-layout fields.
    static let rowLabelWidth: CGFloat = 160
    /// Shared gap between a row label and its control.
    static let rowSpacing: CGFloat = 12
}

/// Named outcome of an editor dialog save operation so callers do not encode
/// failure as an optional string.
public enum EditorDialogSaveOutcome: Equatable, Sendable {
    case saved
    case failed(message: String)
}

/// Tracks save-in-flight and inline error state for an editor dialog so a
/// failed save keeps the sheet open with its message visible.
@MainActor
@Observable
public final class EditorDialogSaveState {
    public var isSaving: Bool = false
    public var errorMessage: String?

    public init() {}

    /// Runs the save operation, returning `true` on success. On failure the
    /// returned error message is retained for inline display and the dialog
    /// stays open.
    public func save(
        _ operation: @MainActor @Sendable () async -> EditorDialogSaveOutcome
    ) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        switch await operation() {
        case .saved:
            errorMessage = nil
            return true
        case .failed(let message):
            errorMessage = message
            return false
        }
    }

    /// Validates form input and runs a typed save operation; nil input leaves
    /// the dialog open without starting a save.
    public func save<Input>(
        input: @MainActor @Sendable () -> Input?,
        operation: @MainActor @Sendable (Input) async -> EditorDialogSaveOutcome
    ) async -> Bool {
        guard let value = input() else { return false }
        return await save { await operation(value) }
    }

    /// Convenience for view models that expose `Bool` + `errorMessage`:
    /// converts a failed save into the shared named outcome.
    public func save<Input>(
        input: @MainActor @Sendable () -> Input?,
        fallbackMessage: String,
        operation: @MainActor @Sendable (Input) async -> Bool,
        errorMessage: @MainActor @Sendable () -> String?
    ) async -> Bool {
        await save(input: input) { value in
            let succeeded = await operation(value)
            return succeeded
                ? .saved
                : .failed(message: errorMessage() ?? fallbackMessage)
        }
    }

    /// Shared save/dismiss adapter for editor sheets: validates input, runs the
    /// save, keeps the sheet open on failure, and dismisses only on success.
    public func saveAndDismiss<Input>(
        input: @MainActor @Sendable () -> Input?,
        operation: @MainActor @Sendable (Input) async -> EditorDialogSaveOutcome,
        dismiss: @MainActor @Sendable () -> Void
    ) async {
        if await save(input: input, operation: operation) {
            dismiss()
        }
    }

    public func saveAndDismiss<Input>(
        input: @MainActor @Sendable () -> Input?,
        fallbackMessage: String,
        operation: @MainActor @Sendable (Input) async -> Bool,
        errorMessage: @MainActor @Sendable () -> String?,
        dismiss: @MainActor @Sendable () -> Void
    ) async {
        if await save(
            input: input,
            fallbackMessage: fallbackMessage,
            operation: operation,
            errorMessage: errorMessage
        ) {
            dismiss()
        }
    }

    public func clearError() {
        errorMessage = nil
    }
}

/// Shared scaffold for modal add/edit dialogs on macOS and iOS (SPEC §6.2).
///
/// Provides grouped form styling, macOS dialog proportions (content-sized
/// height with a minimum width), an inline error banner pinned at the top of
/// the form, and consistent Cancel/Save toolbar actions with Escape/Return
/// keyboard shortcuts. Pass `maximumHeight` for long forms that should scroll
/// on smaller windows.
public struct EditorDialogSheet<Content: View>: View {
    public let title: String
    public let saveTitle: String
    public let isSaveDisabled: Bool
    public let isSaving: Bool
    public let errorMessage: String?
    public let minimumWidth: CGFloat
    public let maximumHeight: CGFloat?
    private let onCancel: () -> Void
    private let onSave: () -> Void
    private let content: Content

    public init(
        title: String,
        saveTitle: String = "Save",
        isSaveDisabled: Bool = false,
        isSaving: Bool = false,
        errorMessage: String? = nil,
        minimumWidth: CGFloat = EditorDialogMetrics.minimumWidth,
        maximumHeight: CGFloat? = nil,
        onCancel: @escaping () -> Void,
        onSave: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.saveTitle = saveTitle
        self.isSaveDisabled = isSaveDisabled
        self.isSaving = isSaving
        self.errorMessage = errorMessage
        self.minimumWidth = minimumWidth
        self.maximumHeight = maximumHeight
        self.onCancel = onCancel
        self.onSave = onSave
        self.content = content()
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let errorMessage, !errorMessage.isEmpty {
                    Section {
                        EditorDialogErrorBanner(message: errorMessage)
                    }
                }
                content
            }
            #if os(macOS)
                .formStyle(.grouped)
            #endif
            .frame(maxHeight: maximumHeight)
            #if os(macOS)
                .frame(
                    minWidth: minimumWidth,
                    idealWidth: max(EditorDialogMetrics.idealWidth, minimumWidth),
                    maxWidth: .infinity,
                    alignment: .topLeading
                )
            #endif
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    HStack(spacing: 6) {
                        if isSaving {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Button(saveTitle, action: onSave)
                            .keyboardShortcut(.defaultAction)
                            .disabled(isSaveDisabled || isSaving)
                    }
                }
            }
        }
    }
}

/// Layout modes for `EditorDialogField`.
public enum EditorDialogFieldLayout: Sendable {
    /// Label leading, control trailing (standard grouped-form row).
    case row
    /// Label above the control (used for side-by-side fields such as coordinates).
    case stacked
}

/// Shared label-then-control row grid for editor dialogs.
struct EditorDialogRow<Label: View, Content: View>: View {
    let label: Label
    @ViewBuilder let content: () -> Content

    init(@ViewBuilder label: () -> Label, @ViewBuilder content: @escaping () -> Content) {
        self.label = label()
        self.content = content
    }

    var body: some View {
        // Fixed trailing-aligned label column keeps the label-to-control gap
        // consistent across rows, hints and pickers.
        HStack(alignment: .firstTextBaseline, spacing: EditorDialogMetrics.rowSpacing) {
            label
                .frame(width: EditorDialogMetrics.rowLabelWidth, alignment: .trailing)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension EditorDialogRow where Label == Text {
    init(label: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(label: { Text(label) }, content: content)
    }
}

/// Labelled field row with optional hint and inline validation message.
public struct EditorDialogField<Field: View>: View {
    public let label: String
    public let layout: EditorDialogFieldLayout
    public let hint: String?
    public let validationMessage: String?
    private let field: Field

    public init(
        _ label: String,
        layout: EditorDialogFieldLayout = .row,
        hint: String? = nil,
        validationMessage: String? = nil,
        @ViewBuilder field: () -> Field
    ) {
        self.label = label
        self.layout = layout
        self.hint = hint
        self.validationMessage = validationMessage
        self.field = field()
    }

    public var body: some View {
        switch layout {
        case .row:
            EditorDialogRow(label: label) {
                VStack(alignment: .leading, spacing: 4) {
                    field
                        .labelsHidden()
                        .accessibilityLabel(label)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    fieldAnnotations
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .stacked:
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                field
                    .labelsHidden()
                    .accessibilityLabel(label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                fieldAnnotations
            }
        }
    }

    @ViewBuilder
    private var fieldAnnotations: some View {
        if let hint, !hint.isEmpty {
            Text(hint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let validationMessage, !validationMessage.isEmpty {
            Text(validationMessage)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Inline error banner shown at the top of an editor dialog when saving fails.
public struct EditorDialogErrorBanner: View {
    public let message: String

    public init(message: String) {
        self.message = message
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .accessibilityHidden(true)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .foregroundStyle(.red)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.red.opacity(0.12))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Error: \(message)")
    }
}
