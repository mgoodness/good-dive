import Foundation
import Testing

/// Source-convention guard: every sheet or dialog view must give the user a
/// way to dismiss it with Escape.
///
/// Convention: every `struct <Name>Sheet` / `struct <Name>Dialog` conforming to
/// `View` under `Sources/GoodDiveUI` must either
///   1. declare a control with `.keyboardShortcut(.cancelAction)` (toolbar item
///      or inline button), or
///   2. host its content in `EditorDialogSheet`, which provides Cancel on
///      `.cancelAction`, or
///   3. be listed in `allowList` below with a one-line reason.
///
/// The scan is name-based (`*Sheet` / `*Dialog`) because deciding whether an
/// arbitrary `View` is presented modally needs a type-checker, not a regex.
/// Editors that do not follow the naming (for example `DiveLogbookEditorView`)
/// are covered by hosting `EditorDialogSheet`; `editorViewsHostEditorDialogSheet`
/// pins that for the known cases, so add new `*EditorView` types there.
///
/// Why a source scan: toolbar and navigation chrome is invisible to headless
/// `ImageRenderer` text and to a headless `NSHostingView` accessibility walk,
/// so a render test cannot see a missing dismiss control (see f25feb9, the
/// Pre-dive lookup sheet that shipped undismissable). This test does not prove
/// the control works at runtime; that stays a review and manual-QA check.
@Suite("Sheet dismiss control convention")
struct SheetDismissControlConventionTests {
    /// Types exempt from the convention, each with a reason.
    static let allowList: [String: String] = [:]

    struct Offender: Equatable {
        let type: String
        let file: String
    }

    @Test
    func everySheetAndDialogDeclaresCancelAction() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // GoodDiveUI package
            .appendingPathComponent("Sources/GoodDiveUI")
        let offenders = try Self.offenders(in: sources, allowList: Self.allowList)
        let report =
            offenders
            .map { "\($0.type) (\($0.file))" }
            .joined(separator: ", ")
        #expect(
            offenders.isEmpty,
            """
            Sheet/dialog views without a dismiss control: \(report). Declare \
            `.keyboardShortcut(.cancelAction)` on a Cancel/Done control, host \
            the content in `EditorDialogSheet`, or add the type to `allowList` \
            with a reason (see SheetDismissControlConventionTests).
            """
        )
    }

    @Test("Editor views outside the *Sheet/*Dialog naming host EditorDialogSheet")
    func editorViewsHostEditorDialogSheet() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GoodDiveUI")
        for file in ["DiveDetail/DiveLogbookEditorView.swift"] {
            let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
            #expect(text.contains("EditorDialogSheet("), "\(file) must host its content in EditorDialogSheet")
        }
    }

    @Test
    func detectorFlagsSheetWithoutDismissControl() throws {
        let dir = try Self.temporaryDirectory(files: [
            "Bad.swift": "struct BadSheet: View {\n var body: some View { Text(\"x\") }\n}\n",
            "Good.swift":
                "struct GoodSheet: View {\n var body: some View { Button(\"Done\") {}.keyboardShortcut(.cancelAction) }\n}\n",
            "Hosted.swift":
                "struct HostedDialog: View {\n var body: some View { EditorDialogSheet(title: \"t\") { Text(\"x\") } }\n}\n",
            "Commented.swift":
                "struct CommentedSheet: View {\n // .keyboardShortcut(.cancelAction)\n var body: some View { Text(\"x\") }\n}\n",
            "Allowed.swift": "struct AllowedDialog: View {\n var body: some View { Text(\"x\") }\n}\n",
            "NotView.swift": "struct PlainSheet {\n}\n",
        ])
        defer { try? FileManager.default.removeItem(at: dir) }
        let offenders = try Self.offenders(in: dir, allowList: ["AllowedDialog": "test"])
        #expect(offenders.map(\.type).sorted() == ["BadSheet", "CommentedSheet"])
    }

    // MARK: - Scanner

    static func offenders(in directory: URL, allowList: [String: String]) throws -> [Offender] {
        let declaration = try NSRegularExpression(
            pattern: #"struct\s+(\w+(?:Sheet|Dialog))\s*(?:<[^>]*>)?\s*:\s*[^{]*\bView\b[^{]*\{"#
        )
        var result: [Offender] = []
        let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let raw = try String(contentsOf: url, encoding: .utf8)
            let text =
                raw
                .components(separatedBy: "\n")
                .map { line in line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line }
                .joined(separator: "\n")
            let ns = text as NSString
            for match in declaration.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let name = ns.substring(with: match.range(at: 1))
                if allowList[name] != nil { continue }
                let body = braceBody(in: ns, openingBraceEnd: match.range.location + match.range.length)
                let ok =
                    body.contains(".keyboardShortcut(.cancelAction)")
                    || body.contains("EditorDialogSheet(")
                    || body.contains("EditorDialogSheet {")
                if !ok { result.append(Offender(type: name, file: url.lastPathComponent)) }
            }
        }
        return result.sorted { $0.type < $1.type }
    }

    private static func braceBody(in text: NSString, openingBraceEnd: Int) -> String {
        var depth = 1
        var index = openingBraceEnd
        while index < text.length, depth > 0 {
            switch text.character(at: index) {
            case 123: depth += 1  // {
            case 125: depth -= 1  // }
            default: break
            }
            index += 1
        }
        return text.substring(with: NSRange(location: openingBraceEnd, length: index - openingBraceEnd))
    }

    private static func temporaryDirectory(files: [String: String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sheet-convention-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, content) in files {
            try content.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return dir
    }
}
