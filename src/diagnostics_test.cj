package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func sampleError(): String {
    "{\"Diags\":[{\"DiagKind\":\"sema_mismatched_types\",\"Severity\":\"error\"," +
        "\"Message\":\"oops \\uD83D\\uDE00\",\"MainHint\":{\"Content\":\"a\\nb\"}," +
        "\"Location\":{\"File\":\"中文.cj\",\"Line\":2,\"Column\":9}}],\"Num\":{\"Errors\":1}}"
}

@Test
func testCompilerAndLocation(): Unit {
    let report = parseDiagnostics(sampleError(), 1)
    @Expect(report.status, "compile_failed")
    @Expect(report.parseState, "complete")
    @Expect(report.diagnostics.size, 1)
    let d = report.diagnostics[0]
    @Expect(d.message, "oops 😀")
    @Expect(d.hint, "a\nb")
    @Expect(d.file, "中文.cj")
    @Expect(d.line, 2)
    @Expect(d.column, 9)
    @Expect(explainDiagnostic(d).contains("类型"))
    let normalized = JsonReader(report.toJson()).parse()
    @Expect(normalized.field("diagnostics").items[0].field("hint").stringValue(), "a\nb")
}

@Test
func testExitCodeRequired(): Unit {
    @Expect(parseDiagnostics(" \n\t", 0).status, "compile_passed")
    @Expect(parseDiagnostics("", 1).status, "tool_error")
    @Expect(parseDiagnostics(sampleError(), 0).status, "tool_error")
    @Expect(parseDiagnostics(sampleError(), 3221225477).status, "tool_error")
    @Expect(parseDiagnostics("{\"Diags\":[],\"Num\":{\"Errors\":0}}", 1).status, "tool_error")
}

@Test
func testLimitedOutput(): Unit {
    let more = "{\"Diags\":[],\"Num\":{\"Errors\":3,\"PrintedErrors\":0}}"
    @Expect(parseDiagnostics(more, 1).parseState, "partial")
    @Expect(parseDiagnostics(more, 1).status, "compile_failed")
    let warning = "{\"Diags\":[{\"Severity\":\"warning\",\"Message\":\"unused\"}]," +
        "\"Num\":{\"Warnings\":1,\"Errors\":0}}"
    @Expect(parseDiagnostics(warning, 0).status, "compile_passed")
    @Expect(parseDiagnostics(warning, 0).diagnostics[0].severity, "warning")
    let hidden = "{\"Diags\":[],\"Num\":{\"Warnings\":1,\"Errors\":0}}"
    @Expect(parseDiagnostics(hidden, 0).status, "tool_error")
}

@Test
func testRejectBrokenJson(): Unit {
    for (bad in ["{}", "null", "oops", sampleError() + "!",
        "{\"Diags\":[],\"Num\":{\"Errors\":1,\"Errors\":0}}",
        "{\"Diags\":[],\"Num\":{\"Errors\":-1}}",
        "{\"Diags\":[],\"Num\":{\"Errors\":999999999999999999999999999}}",
        "{\"Diags\":[],\"Num\":{\"Errors\":01}}",
        "{\"Diags\":[],\"Num\":{\"Errors\":0,\"PrintedErrors\":1}}",
        "{\"Diags\":[],\"Num\":{\"Errors\":0},\"x\":\"\\uD800\"}"]) {
        let result = parseDiagnostics(bad, 0)
        @Expect(result.parseState, "invalid")
        @Expect(result.status, "tool_error")
        @Expect(result.diagnostics.size, 0)
    }
}

@Test
func testUntrustedInputLimits(): Unit {
    var nested = "0"
    for (_ in 0..66) { nested = "[" + nested + "]" }
    @Expect(parseDiagnostics(nested, 0).detail.contains("nesting"))
    let big = String.fromUtf8(Array<UInt8>(1048577, repeat: 32))
    @Expect(parseDiagnostics(big, 0).detail.contains("1 MiB"))
    let unknown = Diagnostic("future", "note", "message", "", "", 0, 0)
    @Expect(explainDiagnostic(unknown), "message")
}
