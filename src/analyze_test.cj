package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func analysisItem(name: String, severity: String, column: Int64): String {
    "{\"DiagKind\":\"sema_wrong_number_of_arguments\",\"Severity\":" + jsonString(severity) +
    ",\"Message\":\"wrong argument count\",\"Location\":{\"File\":" + jsonString(name) +
    ",\"Line\":1,\"Column\":${column}}}"
}

private func analysisRaw(items: String, errors: Int64): String {
    "{\"Diags\":[" + items + "],\"Num\":{\"Errors\":${errors}}}"
}

@Test
func testDefaultAnalyzer(): Unit {
    let prefix = "main() { let scores = [1, 2]; let result = scores.slice("
    let raw = analysisRaw(analysisItem("main.cj", "error", prefix.size + 1), 1)
    let view = diagnose(prefix + "0..1) }", "main.cj", raw, 1)
    @Expect(view.primary.getOrThrow().advice.matched)
    @Expect(view.primary.getOrThrow().span.getOrThrow().start.byteOffset, prefix.size)
    @Expect(view.signatures.ids[0], "Array.slice")
    @Expect(view.signatures.evidence[0].owner, "Array")
    @Expect(view.editorJson.contains("sema_wrong_number_of_arguments"))
}

@Test
func testNoCrossFileApplication(): Unit {
    let mixed = analysisItem("a.cj", "warning", 1) + "," + analysisItem("a.cj", "error", 3) +
        "," + analysisItem("b.cj", "error", 2)
    let result = parseDiagnostics(analysisRaw(mixed, 2), 1)
    let analyzer = OfflineAnalyzer([])
    let first = analyzer.analyze("abc", "a.cj", result)
    @Expect(first.issues.size, 2)
    @Expect(first.primary.getOrThrow().diagnostic.column, 3)
    @Expect(first.signatures.ids.size, 0)
    @Expect(analyzer.analyze("abc", "b.cj", result).issues.size, 1)
    let other = analyzer.analyze("abc", "other/a.cj", result)
    @Expect(other.issues.size, 0)
    @Expect(other.editorJson, "[]")
    @Expect(other.result.diagnostics.size, 3)
    @Expect(other.result.status, "compile_failed")
}

@Test
func testUnreliableStatusDoesNotSuggestChanges(): Unit {
    let raw = analysisRaw(analysisItem("a.cj", "error", 1), 1)
    let view = diagnose("bad()", "a.cj", raw, 0)
    @Expect(view.result.status, "tool_error")
    @Expect(view.result.diagnostics.size, 1)
    @Expect(view.editorJson, "[]")
    @Expect(view.primary.isNone())
    @Expect(view.signatures.fallbackReason, "tool_error")
    @Expect(diagnose("", "a.cj", "", 0).result.status, "compile_passed")
}

@Test
func testBadPositionKeepsTextOnly(): Unit {
    let raw = analysisRaw(analysisItem("a.cj", "error", 2), 1)
    let view = diagnose("中", "a.cj", raw, 1)
    @Expect(view.primary.getOrThrow().span.isNone())
    @Expect(view.primary.getOrThrow().advice.matched)
    @Expect(view.editorJson, "[]")
    @Expect(view.signatures.ids.size, 0)
}

@Test
func testNameRequiresCompilerAndTokenAgreement(): Unit {
    let raw = "{\"Diags\":[{\"DiagKind\":\"sema_undeclared_identifier\",\"Severity\":\"error\"," +
        "\"Message\":\"undeclared identifier '未定义'\",\"Location\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":9}," +
        "\"MainHint\":{\"Range\":{\"Begin\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":9}," +
        "\"End\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":10}}}}],\"Num\":{\"Errors\":1}}"
    let analyzer = OfflineAnalyzer([])
    let view = analyzer.analyze("println(未定义)", "a.cj", raw, 1)
    @Expect(view.primary.getOrThrow().identifier, "未定义")
    @Expect(view.primary.getOrThrow().span.getOrThrow().fromHint, false)
    let stale = analyzer.analyze("println(未定义名字)", "a.cj", raw, 1)
    @Expect(stale.primary.getOrThrow().identifier, "")
    let comment = analyzer.analyze("//      未定义", "a.cj", raw, 1)
    @Expect(comment.primary.getOrThrow().identifier, "")
}
