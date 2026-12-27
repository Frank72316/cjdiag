package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func sarifRejects(source: String, file: String, path: String, report: CompileResult): Bool {
    try {
        sarifReport(source, file, path, report)
        return false
    } catch (_: Exception) {
        return true
    }
}

@Test
func testSarifUtf16AndArtifactUri(): Unit {
    let raw = "{\"Diags\":[{\"DiagKind\":\"sema_mismatched_types\",\"Severity\":\"error\"," +
        "\"Message\":\"mismatched types\",\"Location\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":25}," +
        "\"MainHint\":{\"Content\":\"expected 'Int64', found 'Struct-String'\",\"Range\":{" +
        "\"Begin\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":25}," +
        "\"End\":{\"File\":\"a.cj\",\"Line\":1,\"Column\":34}}}}],\"Num\":{\"Errors\":1}}"
    let source = "main() { let x: Int64 = \"中😀\" }"
    let report = sarifReport(source, "a.cj", "src\\示例 #1.cj", parseDiagnostics(raw, 1))
    let root = JsonReader(report).parse()
    @Expect(root.field("version").stringValue() == "2.1.0")
    let run = root.field("runs").items[0]
    @Expect(run.field("columnKind").stringValue() == "utf16CodeUnits")
    let item = run.field("results").items[0]
    @Expect(item.field("level").stringValue() == "error")
    @Expect(item.field("ruleId").stringValue() == "sema_mismatched_types")
    let physical = item.field("locations").items[0].field("physicalLocation")
    let uri = physical.field("artifactLocation").field("uri").stringValue()
    @Expect(uri == "src/%E7%A4%BA%E4%BE%8B%20%231.cj")
    let region = physical.field("region")
    @Expect(region.field("startLine").integerValue() == 1)
    @Expect(region.field("startColumn").integerValue() == 25)
    @Expect(region.field("endColumn").integerValue() == 30)
    @Expect(!report.contains("中😀"))
    @Expect(!report.contains("snippet"))
}

@Test
func testSarifRulesAndFiltering(): Unit {
    let result = CompileResult(0, "compile_passed", "complete", "", [
        Diagnostic("future", "warning", "unused {0}", "unused", "a.cj", 1, 1),
        Diagnostic("future", "warning", "a \"quote\"", "help", "a.cj", 1, 2),
        Diagnostic("", "note", "extra", "", "a.cj", 1, 3),
        Diagnostic("different", "warning", "foreign file", "", "A.cj", 1, 1)
    ])
    let report = sarifReport("ab", "a.cj", "lib/a%2Fb.cj", result)
    let run = JsonReader(report).parse().field("runs").items[0]
    let driver = run.field("tool").field("driver")
    @Expect(driver.field("name").stringValue() == "cjc")
    @Expect(driver.field("rules").items.size == 2)
    let rows = run.field("results").items
    @Expect(rows.size == 3)
    @Expect(rows[0].field("level").stringValue() == "warning")
    @Expect(rows[0].field("message").field("text").stringValue() == "unused {{0}}")
    @Expect(rows[1].field("message").field("text").stringValue() == "a \"quote\"\nhelp")
    @Expect(rows[1].field("ruleIndex").integerValue() == 0)
    @Expect(rows[2].field("level").stringValue() == "note")
    @Expect(rows[2].field("ruleIndex").integerValue() == 1)
    @Expect(rows[2].field("ruleId").stringValue() == "cjc.unknown")
    @Expect(!report.contains("foreign file"))
    @Expect(report.contains("lib/a%252Fb.cj"))
}

@Test
func testSarifMultilineAndPointFallback(): Unit {
    let good = DiagnosticRange("a.cj", 1, 2, "a.cj", 2, 5)
    let split = DiagnosticRange("a.cj", 2, 1, "a.cj", 2, 2)
    let result = CompileResult(1, "compile_failed", "complete", "", [
        Diagnostic("t", "error", "first", "", "a.cj", 1, 2, hintRange: good),
        Diagnostic("t", "error", "second", "", "a.cj", 2, 1, hintRange: split),
        Diagnostic("n", "note", "last", "", "a.cj", 3, 1)
    ])
    let report = sarifReport("a中\r\n😀\r\n", "a.cj", "a.cj", result)
    let rows = JsonReader(report).parse().field("runs").items[0].field("results").items
    let first = rows[0].field("locations").items[0].field("physicalLocation").field("region")
    @Expect(first.field("startLine").integerValue() == 1)
    @Expect(first.field("startColumn").integerValue() == 2)
    @Expect(first.field("endLine").integerValue() == 2)
    @Expect(first.field("endColumn").integerValue() == 3)
    let second = rows[1].field("locations").items[0].field("physicalLocation").field("region")
    @Expect(second.field("startColumn").integerValue() == 1)
    @Expect(second.field("endColumn").integerValue() == 1)
    let last = rows[2].field("locations").items[0].field("physicalLocation").field("region")
    @Expect(last.field("startLine").integerValue() == 2)
    @Expect(last.field("startColumn").integerValue() == 5)
    @Expect(last.field("endColumn").integerValue() == 5)
}

@Test
func testSarifRejectsInvalidPaths(): Unit {
    let success = parseDiagnostics("", 0)
    for (path in ["", " ", ".", "..", "./x", "x/../y", "src\\..\\x", "/root", "C:x", "C:\\src",
        "\\\\host\\share", "\\root", "https://x", "src//a.cj", "src/", "lib/.. /x", "x\n", "a\u{0}b"]) {
        @Expect(sarifRejects("", "x", path, success))
    }
    @Expect(sarifRejects("", "", "src/a.cj", success))
    let pass = sarifReport("", "a.cj", "src/a.cj", success)
    let results = JsonReader(pass).parse().field("runs").items[0].field("results")
    @Expect(results.kind == "array")
    @Expect(results.items.isEmpty())
}

@Test
func testSarifRejectsUnreliableOutput(): Unit {
    let missing = parseDiagnostics("{\"Diags\":[],\"Num\":{\"Errors\":2,\"PrintedErrors\":0}}", 1)
    @Expect(sarifRejects("", "x", "x.cj", missing))
    @Expect(sarifRejects("", "x", "x.cj", parseDiagnostics("", 1)))
    @Expect(sarifRejects("", "x", "x.cj", parseDiagnostics("invalid", 0)))
    let onlyForeignError = CompileResult(1, "compile_failed", "complete", "", [
        Diagnostic("e", "error", "different file", "", "y", 1, 1),
        Diagnostic("w", "warning", "warning", "", "x", 1, 1)
    ])
    @Expect(sarifRejects("", "x", "x.cj", onlyForeignError))
    let invalid = CompileResult(1, "compile_failed", "complete", "", [
        Diagnostic("e", "error", "split", "", "x", 1, 2)
    ])
    @Expect(sarifRejects("中", "x", "x.cj", invalid))
}
