import SwiftUI

/// Shared sizing constants for modal editor dialogs.
public enum EditorDialogMetrics {
    /// Sensible macOS dialog width used when a sheet has no room to size itself.
    public static let minimumWidth: CGFloat = 420
    /// Slightly wider preferred width so grouped forms breathe on macOS.
    public static let idealWidth: CGFloat = 460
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
                        .accessibilityLabel("Cancel")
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
        VStack(alignment: .leading, spacing: 4) {
            switch layout {
            case .row:
                LabeledContent {
                    field
                        .accessibilityLabel(label)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(label)
                }
            case .stacked:
                VStack(alignment: .leading, spacing: 4) {
                    Text(label)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    field
                        .accessibilityLabel(label)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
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
