import Testing
@testable import GoodDiveUI

@Suite("Editor dialog save state")
@MainActor
struct EditorDialogStateTests {
    @Test("Successful save clears any previous error and finishes saving")
    func successfulSave() async {
        let state = EditorDialogSaveState()
        state.errorMessage = "Previous failure"
        let saved = await state.save { nil }
        #expect(saved)
        #expect(state.errorMessage == nil)
        #expect(!state.isSaving)
    }

    @Test("Failed save keeps the error for inline display and reports failure")
    func failedSave() async {
        let state = EditorDialogSaveState()
        let saved = await state.save { "A label named “Deep” already exists." }
        #expect(!saved)
        #expect(state.errorMessage == "A label named “Deep” already exists.")
        #expect(!state.isSaving)

        state.clearError()
        #expect(state.errorMessage == nil)

        let retried = await state.save { nil }
        #expect(retried)
        #expect(state.errorMessage == nil)
    }
}
