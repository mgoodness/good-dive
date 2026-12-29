#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("Editor dialog components headless render")
    @MainActor
    struct EditorDialogRenderTests {
        @Test("Shared editor dialog uses macOS dialog proportions and content-sized height")
        func rendersSharedDialog() {
            let short = dialogHost(
                EditorDialogSheet(
                    title: "New label",
                    onCancel: {},
                    onSave: {}
                ) {
                    Section("Label") {
                        EditorDialogField("Name") {
                            TextField("Name", text: .constant(""))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                })

            let tall = dialogHost(
                EditorDialogSheet(
                    title: "Edit dive site",
                    errorMessage: "Name is required.",
                    onCancel: {},
                    onSave: {}
                ) {
                    Section("Identity") {
                        EditorDialogField("Name", validationMessage: "Name is required.") {
                            TextField("Name", text: .constant(""))
                                .textFieldStyle(.roundedBorder)
                        }
                        EditorDialogField("Location", hint: "Optional") {
                            TextField("Location", text: .constant(""))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    Section("Coordinates") {
                        EditorDialogField("Latitude", layout: .stacked, hint: "Decimal degrees") {
                            TextField("36.6094", text: .constant(""))
                                .textFieldStyle(.roundedBorder)
                        }
                        EditorDialogField("Longitude", layout: .stacked, hint: "Decimal degrees") {
                            TextField("-121.883", text: .constant(""))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                })

            #expect(short.width >= EditorDialogMetrics.minimumWidth)
            #expect(tall.width >= EditorDialogMetrics.minimumWidth)
            #expect(short.height > 0)
            #expect(tall.height > short.height)
        }

        @Test("Shared error banner renders standalone")
        func rendersErrorBanner() {
            let banner = EditorDialogErrorBanner(message: "A label named “Deep” already exists.")
            let hosting = NSHostingView(rootView: banner)
            hosting.frame = NSRect(x: 0, y: 0, width: 420, height: 60)
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width > 0)
        }
    }
#endif
