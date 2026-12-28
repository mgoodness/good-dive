import Foundation
import GoodDiveDomain
import Observation

extension DiveDetailViewModel {
    // MARK: Split / merge / undo actions (SPEC §2.1)

    /// Splits at a validated detected surface interval and reloads the detail.
    func split(at candidate: DiveSplitCandidate) async {
        guard state.content != nil, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await editingService.split(diveID: diveID, at: candidate)
            errorMessage = nil
            statusMessage = "Dive split into 2 dives"
            await reload()
        } catch {
            errorMessage = "Could not split dive: \(error.localizedDescription)"
        }
    }

    /// Requests Unsplit or Unmerge, surfacing the edit-discard confirmation
    /// warning when logbook edits were made since the derived operation.
    func requestUndo() async {
        guard let content = state.content, !isWorking, let kind = content.undoKind else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch kind {
            case .split:
                let outcome = try await editingService.unsplit(
                    diveID: diveID,
                    confirmDiscardEdits: false
                )
                switch outcome {
                case .unsplit:
                    pendingUndoConfirmation = nil
                    errorMessage = nil
                    statusMessage = "Split undone"
                    await reload()
                case let .requiresConfirmation(message):
                    pendingUndoConfirmation = UndoConfirmationPresentation(
                        kind: .split,
                        message: message
                    )
                }
            case .merge:
                let outcome = try await editingService.unmerge(
                    mergedDiveID: diveID,
                    confirmDiscardEdits: false
                )
                switch outcome {
                case .unmerged(let restored):
                    pendingUndoConfirmation = nil
                    errorMessage = nil
                    statusMessage = "Merge undone"
                    replacementDiveID = restored.first?.id
                    await reload()
                case let .requiresConfirmation(message):
                    pendingUndoConfirmation = UndoConfirmationPresentation(
                        kind: .merge,
                        message: message
                    )
                }
            }
        } catch {
            errorMessage = "Could not undo operation: \(error.localizedDescription)"
        }
    }

    /// Retries the pending undo with edit-discard confirmation.
    func confirmPendingUndo() async {
        guard state.content != nil, let pending = pendingUndoConfirmation, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch pending.kind {
            case .split:
                let outcome = try await editingService.unsplit(
                    diveID: diveID,
                    confirmDiscardEdits: true
                )
                switch outcome {
                case .unsplit:
                    pendingUndoConfirmation = nil
                    errorMessage = nil
                    statusMessage = "Split undone"
                    await reload()
                case let .requiresConfirmation(message):
                    pendingUndoConfirmation = UndoConfirmationPresentation(
                        kind: .split,
                        message: message
                    )
                }
            case .merge:
                let outcome = try await editingService.unmerge(
                    mergedDiveID: diveID,
                    confirmDiscardEdits: true
                )
                switch outcome {
                case .unmerged(let restored):
                    pendingUndoConfirmation = nil
                    errorMessage = nil
                    statusMessage = "Merge undone"
                    replacementDiveID = restored.first?.id
                    await reload()
                case let .requiresConfirmation(message):
                    pendingUndoConfirmation = UndoConfirmationPresentation(
                        kind: .merge,
                        message: message
                    )
                }
            }
        } catch {
            errorMessage = "Could not undo operation: \(error.localizedDescription)"
            pendingUndoConfirmation = nil
        }
    }

    func cancelUndoConfirmation() {
        pendingUndoConfirmation = nil
    }

    // MARK: Merge selection

    func toggleMergeSelection(_ id: UUID) {
        guard state.content != nil, id != diveID else { return }
        if mergeSelectionIDs.contains(id) {
            mergeSelectionIDs.remove(id)
        } else {
            mergeSelectionIDs.insert(id)
        }
    }

    /// Merges the current dive plus selected other dives (2+ total).
    func mergeSelected() async {
        guard state.content != nil, !isWorking else { return }
        guard mergeSelectionIDs.count >= 2 else {
            errorMessage = "Select at least two dives to merge"
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let plan = try await editingService.merge(diveIDs: Array(mergeSelectionIDs))
            errorMessage = nil
            statusMessage = "Merged \(plan.orderedDives.count) dives"
            if plan.mergedDive.id != diveID {
                replacementDiveID = plan.mergedDive.id
            }
            await reload()
        } catch {
            errorMessage = "Could not merge dives: \(error.localizedDescription)"
        }
    }

    // MARK: Dive deletion (GLOSSARY "Dive deletion"; ADR-0017)

    /// Asks the diver to confirm deleting this dive; nothing is deleted yet.
    func requestDeletion() async {
        guard state.content != nil, !isWorking else { return }
        do {
            pendingDeletion = try await deletionService.plan(for: diveID)
            errorMessage = nil
        } catch {
            errorMessage = "Could not delete dive: \(error.localizedDescription)"
        }
    }

    func cancelDeletion() {
        pendingDeletion = nil
    }

    /// Deletes the confirmed dive and its derivation group; the screen then
    /// leaves. Takes the plan the diver confirmed because the dialog clears
    /// `pendingDeletion` as it dismisses.
    func confirmDeletion(_ plan: DiveDeletionPlan) async {
        guard plan.requestedDiveID == diveID, !isWorking else { return }
        pendingDeletion = nil
        isWorking = true
        defer { isWorking = false }
        do {
            try await deletionService.deleteDive(id: diveID)
            errorMessage = nil
            deletedDiveIDs = Set(plan.dives.map(\.id)).union([plan.requestedDiveID])
            didDeleteDive = true
        } catch {
            errorMessage = "Could not delete dive: \(error.localizedDescription)"
        }
    }
}
