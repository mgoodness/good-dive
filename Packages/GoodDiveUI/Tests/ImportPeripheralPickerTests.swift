import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

/// Import screen behaviour for the scan picker and the preferred computer (#87).
@Suite("Import peripheral picker")
@MainActor
struct ImportPeripheralPickerTests {
    private let offers = [
        PeripheralOffer(
            identifier: "peripheral-a",
            rssi: -42,
            serial: DiveComputerSerial("AB12CD34"),
            computerName: "My Peregrine TX"
        ),
        PeripheralOffer(identifier: "peripheral-b", rssi: -67),
    ]

    private func waitForPicker(_ model: ImportViewModel) async {
        for _ in 0..<10_000 {
            if !model.peripheralOffers.isEmpty { return }
            await Task.yield()
        }
        Issue.record("Peripheral picker did not open")
    }

    @Test("two matching peripherals ask the diver and the choice continues the import")
    func pickerShowsOffersAndChoiceContinues() async {
        let summary = ImportSummary(imported: 1)
        let session = ScriptedImportSession(steps: [
            .requestPeripheralChoice(offers: offers, result: ImportResult(summary: summary))
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilPeripheralChoiceRequested()
        await waitForPicker(model)

        #expect(model.phase == .choosingPeripheral(offers))
        #expect(model.peripheralOffers == offers)
        #expect(model.isRunning)
        #expect(model.canStartImport == false)
        #expect(model.peripheralOffers.map(\.displayName) == ["My Peregrine TX", "Unknown computer"])
        #expect(model.peripheralOffers.map(\.signalText) == ["-42 dBm", "-67 dBm"])

        await model.choosePeripheral("peripheral-b")
        await model.waitForImportCompletion()

        #expect(await session.peripheralRequestCount == 1)
        #expect(await session.receivedPeripheralChoice == "peripheral-b")
        #expect(await session.preferredPeripheral == nil)
        #expect(model.phase == .completed(summary: summary, wasCancelled: false))
        #expect(model.peripheralOffers.isEmpty)
    }

    @Test("cancelling the picker stops cleanly with nothing imported")
    func cancellingPickerCancelsImport() async {
        let session = ScriptedImportSession(steps: [
            .requestPeripheralChoice(offers: offers, result: ImportResult())
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilPeripheralChoiceRequested()
        await waitForPicker(model)
        model.cancelPeripheralChoice()
        await model.waitForImportCompletion()

        #expect(await session.receivedPeripheralChoice == nil)
        #expect(model.phase == .completed(summary: ImportSummary(), wasCancelled: true))
        #expect(model.failureMessage == nil)
        #expect(model.peripheralOffers.isEmpty)
        #expect(model.isRunning == false)
    }

    @Test("cancelling the whole import while the picker is open stops cleanly")
    func cancellingImportDuringPickerStopsCleanly() async {
        let session = ScriptedImportSession(steps: [
            .requestPeripheralChoice(offers: offers, result: ImportResult())
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilPeripheralChoiceRequested()
        await waitForPicker(model)
        model.cancelImport()
        await model.waitForImportCompletion()

        #expect(await session.receivedPeripheralChoice == nil)
        #expect(model.phase == .completed(summary: ImportSummary(), wasCancelled: true))
        #expect(model.failureMessage == nil)
    }

    @Test("choosing a computer with prefer turned on records the preferred peripheral")
    func choosingWithPreferRecordsPreference() async {
        let session = ScriptedImportSession(steps: [
            .requestPeripheralChoice(offers: offers, result: ImportResult())
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilPeripheralChoiceRequested()
        await waitForPicker(model)
        model.preferChosenPeripheral = true
        await model.choosePeripheral("peripheral-b")
        await model.waitForImportCompletion()

        #expect(await session.preferredPeripheral == "peripheral-b")
        #expect(model.preferChosenPeripheral == false)
        #expect(model.preferredComputerLabel == "Preferred computer")
    }

    @Test("cancelling with prefer turned on records no preference")
    func cancellingWithPreferRecordsNothing() async {
        let session = ScriptedImportSession(steps: [
            .requestPeripheralChoice(offers: offers, result: ImportResult())
        ])
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())
        await model.load()

        model.startImport()
        await session.waitUntilPeripheralChoiceRequested()
        await waitForPicker(model)
        model.preferChosenPeripheral = true
        model.cancelPeripheralChoice()
        await model.waitForImportCompletion()

        #expect(await session.preferredPeripheral == nil)
        #expect(model.preferChosenPeripheral == false)
    }

    @Test("the preferred computer is shown on load and forgotten on request")
    func preferredComputerShownAndCleared() async {
        let session = ScriptedImportSession(preferredLabel: "My Peregrine TX")
        let model = ImportViewModel(session: session, diagnosticsLog: ImportDiagnosticsLog())

        await model.load()
        #expect(model.preferredComputerLabel == "My Peregrine TX")

        await model.clearPreferredComputer()
        #expect(model.preferredComputerLabel == nil)
        #expect(await session.clearPreferredCount == 1)
    }
}

#if os(macOS)
    import AppKit
    import SwiftUI

    /// Headless render smoke for the picker and the preferred-computer controls.
    @Suite("Import peripheral picker render")
    @MainActor
    struct ImportPeripheralPickerRenderTests {
        @Test("the picker and preferred-computer controls render headlessly")
        func rendersPickerAndPreferredComputer() async throws {
            let offers = [
                PeripheralOffer(
                    identifier: "peripheral-a",
                    rssi: -42,
                    serial: DiveComputerSerial("AB12CD34"),
                    computerName: "My Peregrine TX"
                ),
                PeripheralOffer(identifier: "peripheral-b", rssi: -67),
            ]
            let session = ScriptedImportSession(
                steps: [.requestPeripheralChoice(offers: offers, result: ImportResult())],
                preferredLabel: "My Peregrine TX"
            )
            let model = ImportViewModel(
                session: session,
                diagnosticsLog: ImportDiagnosticsLog()
            )
            await model.load()
            model.startImport()
            await session.waitUntilPeripheralChoiceRequested()
            for _ in 0..<10_000 {
                if !model.peripheralOffers.isEmpty { break }
                await Task.yield()
            }
            let presentation = try #require(model.state.content)
            let hosting = NSHostingView(
                rootView: ImportView(model: model, presentation: presentation)
            )
            hosting.frame = NSRect(x: 0, y: 0, width: 392, height: 800)
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width >= 0)

            model.cancelPeripheralChoice()
            await model.waitForImportCompletion()
        }
    }
#endif
