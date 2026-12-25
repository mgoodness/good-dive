import Testing
@testable import GoodDiveUI

@Suite("Editor dialog save state")
@MainActor
struct EditorDialogStateTests {
    @Test("Successful save clears any previous error and finishes saving")
    func successfulSave() async {
        let state = EditorDialogSaveState()
        state.errorMessage = "Previous failure"
        let saved = await state.save { .saved }
        #expect(saved)
        #expect(state.errorMessage == nil)
        #expect(!state.isSaving)
    }

    @Test("Failed save keeps the error for inline display and reports failure")
    func failedSave() async {
        let state = EditorDialogSaveState()
        let saved = await state.save {
            .failed(message: "A label named “Deep” already exists.")
        }
        #expect(!saved)
        #expect(state.errorMessage == "A label named “Deep” already exists.")
        #expect(!state.isSaving)

        state.clearError()
        #expect(state.errorMessage == nil)

        let retried = await state.save { .saved }
        #expect(retried)
        #expect(state.errorMessage == nil)
    }

    @Test("Input validation adapter skips saving nil input and maps Bool failures to the named outcome")
    func inputAdapter() async {
        let state = EditorDialogSaveState()
        var calls = 0
        let skipped = await state.save(
            input: { nil as String? },
            operation: { _ in EditorDialogSaveOutcome.saved }
        )
        #expect(!skipped)
        #expect(calls == 0)

        let failed = await state.save(
            input: { "draft" },
            fallbackMessage: "Fallback",
            operation: { _ in
                calls += 1
                return false
            },
            errorMessage: { "Specific" }
        )
        #expect(!failed)
        #expect(calls == 1)
        #expect(state.errorMessage == "Specific")
    }
}
