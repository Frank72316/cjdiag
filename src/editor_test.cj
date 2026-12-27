package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

@Test
func testEditorCjcUnicodeRange(): Unit {
    // cjc 1.0.5 reports 25..34 for the literal, including both quotation marks.
    let source = "main() { let x: Int64 = \"中😀\" }"
    let raw = "{\"Diags\":[{\"DiagKind\":\"sema_mismatched_types\",\"Severity\":\"error\"," +
        "\"Message\":\"mismatched types\",\"Location\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":25}," +
        "\"MainHint\":{\"Content\":\"expected 'Int64', found 'Struct-String'\",\"Range\":{" +
        "\"Begin\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":25}," +
        "\"End\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":34}}}}],\"Num\":{\"Errors\":1}}"
    let result = parseDiagnostics(raw, 1)
    let span = diagnosticRange(SourceIndex(source), "a.cj", result.diagnostics[0]).getOrThrow()
    @Expect(span.fromHint)
    @Expect(source[span.start.byteOffset..span.end.byteOffset] == "\"中😀\"")
    let rows = JsonReader(editorDiagnostics(source, "a.cj", result)).parse().items
    @Expect(rows.size == 1)
    let item = rows[0]
    let range = item.field("range")
    @Expect(range.field("start").field("line").integerValue() == 0)
    @Expect(range.field("start").field("character").integerValue() == 24)
    @Expect(range.field("end").field("character").integerValue() == 29)
    @Expect(item.field("severity").integerValue() == 1)
    @Expect(item.field("source").stringValue() == "cjc")
    @Expect(item.field("code").stringValue() == "sema_mismatched_types")
    let message = item.field("message").stringValue()
    @Expect(message == "mismatched types\nexpected 'Int64', found 'Struct-String'")
}

@Test
func testEditorMultilineRange(): Unit {
    let source = "main() {\r\n    let x: Int64 = [\r\n        1, 2, 3\r\n    ]\r\n}"
    let index = SourceIndex(source)
    let hint = DiagnosticRange("a.cj", 2, 20, "a.cj", 4, 6)
    let d = Diagnostic("type", "error", "mismatch", "", "a.cj", 2, 20, hintRange: hint)
    let span = diagnosticRange(index, "a.cj", d).getOrThrow()
    @Expect(source[span.start.byteOffset..span.end.byteOffset] == "[\r\n        1, 2, 3\r\n    ]")
    let result = CompileResult(1, "compile_failed", "complete", "", [d])
    let range = JsonReader(editorDiagnostics(index, "a.cj", result)).parse().items[0].field("range")
    @Expect(range.field("start").field("line").integerValue() == 1)
    @Expect(range.field("start").field("character").integerValue() == 19)
    @Expect(range.field("end").field("line").integerValue() == 3)
    @Expect(range.field("end").field("character").integerValue() == 5)
}

@Test
func testEditorDistinctPointAndRange(): Unit {
    let index = SourceIndex("a😀b")
    let selected = DiagnosticRange("a.cj", 1, 2, "a.cj", 1, 6)
    let d = Diagnostic("e", "error", "select", "", "a.cj", 1, 1, hintRange: selected)
    let span = diagnosticRange(index, "a.cj", d).getOrThrow()
    @Expect(span.fromHint)
    @Expect(span.start.utf16Column == 1)
    @Expect(span.end.utf16Column == 3)
    let insertion = DiagnosticRange("a.cj", 1, 7, "a.cj", 1, 7)
    let hint = Diagnostic("n", "note", "insert", "", "a.cj", 1, 7, hintRange: insertion)
    let point = diagnosticRange(index, "a.cj", hint).getOrThrow()
    @Expect(point.fromHint)
    @Expect(point.start.byteOffset == point.end.byteOffset)
}

@Test
func testEditorInvalidHintFallsBackToLocation(): Unit {
    let index = SourceIndex("main() {\n    let z = 未知名字\n}")
    for (hint in [
        DiagnosticRange("a.cj", 2, 13, "a.cj", 2, 14), // cjc can end inside the first Chinese character.
        DiagnosticRange("a.cj", 2, 14, "a.cj", 2, 16),
        DiagnosticRange("a.cj", 2, 16, "a.cj", 2, 13),
        DiagnosticRange("a.cj", 2, 13, "b.cj", 2, 16),
        DiagnosticRange("b.cj", 2, 13, "a.cj", 2, 16),
        DiagnosticRange("a.cj", 2, 13, "a.cj", 2, 100),
        DiagnosticRange("a.cj", 2, 13, "a.cj", 4, 1)
    ]) {
        let d = Diagnostic("id", "error", "unknown", "", "a.cj", 2, 13, hintRange: hint)
        let span = diagnosticRange(index, "a.cj", d).getOrThrow()
        @Expect(!span.fromHint)
        @Expect(span.start.line == 2)
        @Expect(span.start.utf16Column == 12)
        @Expect(span.start.byteOffset == span.end.byteOffset)
    }
}

@Test
func testEditorStrictFileAndPosition(): Unit {
    let source = "中"
    let hint = DiagnosticRange("a.cj", 1, 1, "a.cj", 1, 4)
    let result = CompileResult(1, "compile_failed", "complete", "", [
        Diagnostic("e", "error", "case", "", "A.cj", 1, 1),
        Diagnostic("e", "error", "path", "", "./a.cj", 1, 1),
        Diagnostic("e", "error", "other", "", "b.cj", 1, 1, hintRange: hint),
        Diagnostic("e", "error", "missing", "", "", 1, 1),
        Diagnostic("e", "error", "split", "", "a.cj", 1, 2, hintRange: hint),
        Diagnostic("e", "error", "outside", "", "a.cj", 2, 1),
        Diagnostic("e", "error", "invalid", "", "a.cj", 0, 0),
        Diagnostic("e", "error", "  ", "\t", "a.cj", 1, 1),
        Diagnostic("e", "other", "unknown severity", "", "a.cj", 1, 1)
    ])
    @Expect(editorDiagnostics(source, "a.cj", result) == "[]")
    @Expect(editorDiagnostics(source, "", result) == "[]")
    @Expect(editorDiagnostics(source, "a.cj", parseDiagnostics("bad", 1)) == "[]")
}

@Test
func testEditorMessagesAndPointRanges(): Unit {
    let result = CompileResult(0, "compile_passed", "complete", "", [
        Diagnostic("w\"\\", "warning", "unused variable:'y'", "unused variable", "a.cj", 1, 5),
        Diagnostic("n", "note", "a\nb", " b ", "a.cj", 1, 5),
        Diagnostic("n", "note", "", "中\t\"\\", "a.cj", 1, 5)
    ])
    let rows = JsonReader(editorDiagnostics("😀", "a.cj", result)).parse().items
    @Expect(rows.size == 3)
    @Expect(rows[0].field("severity").integerValue() == 2)
    @Expect(rows[0].field("code").stringValue() == "w\"\\")
    @Expect(rows[0].field("message").stringValue() == "unused variable:'y'")
    @Expect(rows[1].field("severity").integerValue() == 3)
    @Expect(rows[1].field("message").stringValue() == "a\nb")
    @Expect(rows[2].field("message").stringValue() == "中\t\"\\")
    let range = rows[0].field("range")
    @Expect(range.field("start").field("character").integerValue() == 2)
    @Expect(range.field("end").field("character").integerValue() == 2)
}

@Test
func testEditorMalformedHintDoesNotHidePrimaryDiagnostic(): Unit {
    let raw = "{\"Diags\":[{\"Severity\":\"error\",\"Message\":\"mismatch\"," +
        "\"Location\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":1}," +
        "\"MainHint\":{\"Range\":{\"Begin\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":1}," +
        "\"End\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":\"invalid\"}}}}],\"Num\":{\"Errors\":1}}"
    let result = parseDiagnostics(raw, 1)
    @Expect(result.diagnostics.size == 1)
    let span = diagnosticRange(SourceIndex("x"), "a.cj", result.diagnostics[0]).getOrThrow()
    @Expect(!span.fromHint)
    @Expect(span.end.byteOffset == 0)
}
