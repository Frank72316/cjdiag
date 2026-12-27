package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func sigCatalog(): Array<ApiEntry> {
    [
        ApiEntry("row-range", "Row", "public func cut(span: Range<Int64>): Unit"),
        ApiEntry("row-index", "Row", "public func cut(at!: Int64): Unit"),
        ApiEntry("row-size", "Row", "public prop size: Int64"),
        ApiEntry("row-new", "Row", "public init()"),
        ApiEntry("log-range", "Log", "public func cut(span: Range<Int64>): Unit"),
        ApiEntry("log-size", "Log", "public prop size: Int64"),
        ApiEntry("log-static", "Log", "public static func size(): Int64"),
        ApiEntry("log-new", "Log", "public const init()"),
        ApiEntry("log-copy", "Log", "public init(other: Log)")
    ]
}

private func sigIssue(column: Int64, line!: Int64 = 1, code!: String = "sema_mismatched_types",
                      message!: String = "", severity!: String = "error"): Diagnostic {
    Diagnostic(code, severity, message, "", "main.cj", line, column)
}

private func sigOn(source: String, mark: String): Diagnostic {
    sigIssue((source.indexOf(mark) ?? -1) + 1)
}

@Test
func testSignatureOwnerAndLocation(): Unit {
    let code = "func 写(值: Row, 日志: Log) { let 提示 = \"😊\"; 值.cut(2..5); 日志.cut(3..7) }"
    let d = sigOn(code, "3..7")
    let prior = ["row-range", "log-size", "row-index"]
    let idx = SignatureIndex(sigCatalog())
    @Expect(idx.rank(code, [d], prior), ["log-range", "row-range", "log-size"])
    @Expect(idx.rank(code, [d], prior, useOwner: false), ["row-range", "log-range", "row-index"])
    @Expect(idx.rank("\u{FEFF}" + code, [d], prior)[0], "log-range")
    @Expect(idx.rank("\r\n" + code, [sigIssue(d.column, line: 2)], prior)[0], "log-range")
    let split = sigOn(code, "日志.cut").column + 1
    @Expect(idx.rank(code, [sigIssue(split)], prior), prior)
}

@Test
func testSignatureShadowing(): Unit {
    let idx = SignatureIndex(sigCatalog())
    let code = "func f(x: Log) { if (true) { let x = Row<Int64>(); x.cut(at: 2) }; x.cut(3..7) }"
    @Expect(idx.rank(code, [sigOn(code, "at:")], [])[0], "row-index")
    @Expect(idx.rank(code, [sigOn(code, "3..7")], [])[0], "log-range")
    let lambda = "func f(x: Log) { let apply = { x: Row => x.size } }"
    @Expect(idx.rank(lambda, [sigOn(lambda, "size")], [])[0], "row-size")
    for (s in ["func f(x: Log) { let x = unknown(); x.size }",
               "func f(x: Log) { for (x in values) { x.size } }",
               "func f(x: Log) { let (x, y) = pair; x.size }"]) {
        @Expect(idx.rank(s, [sigOn(s, ".")], ["base"]), ["base"])
    }
    let unknown = "func f(x: Log) { let y = x.cut(1); y.size }"
    @Expect(idx.rank(unknown, [sigOn(unknown, "y.size")], ["base"]), ["base"])
}

@Test
func testSignatureKindsAndCalls(): Unit {
    let idx = SignatureIndex(sigCatalog())
    let s = "func f(x: Log) { let y = Log(x); Log.size(); x.size; Row<Int64>().cut(at: 2) }"
    @Expect(idx.rank(s, [sigOn(s, "Log(x)")], [])[0], "log-copy")
    @Expect(idx.rank(s, [sigOn(s, "size()")], []), ["log-static"])
    @Expect(idx.rank(s, [sigOn(s, "x.size")], []), ["log-size"])
    @Expect(idx.rank(s, [sigOn(s, "at:")], [])[0], "row-index")
    let returned = "func build(): Row { Row() }; func f() { let (a,b) = build().size }"
    @Expect(idx.rank(returned, [sigOn(returned, ".size")], []), ["row-size"])
    let tuple = "func f(x: Log) { let (a, b) = x.size }"
    let d = sigIssue(sigOn(tuple, "(a, b)").column, code: "sema_tuple_pattern_not_match")
    @Expect(idx.rank(tuple, [d], []), ["log-size"])
}

@Test
func testSignatureNestedTypesAndOverloads(): Unit {
    let idx = SignatureIndex([
        ApiEntry("plain", "Box", "public func put(x: Int64, y: String): Unit"),
        ApiEntry("nested", "Box", "public func put<U>(x: Map<U, (U, U)>, y: (U, U) -> U): Unit"),
        ApiEntry("named", "Box", "public func put(x: Int64, title!: String): Unit")
    ])
    let code = "func save(b: Box, m: Map<String, Int64>) { b.put(m, { x, y => (x, y) }) }"
    @Expect(idx.rank(code, [sigOn(code, "put")], [])[0], "nested")
    let simple = "func save(b: Box) { b.put(2, \"a,b\") }"
    let d = sigOn(simple, "put")
    @Expect(idx.rank(simple, [d], ["named", "plain"])[0], "named")
    @Expect(idx.rank(simple, [d], [])[0], "plain")
    let label = sigIssue(d.column, message: "missing argument prefix 'title:' for named parameter")
    @Expect(idx.rank(simple, [label], [])[0], "named")
}

@Test
func testSignatureMultiSiteFallback(): Unit {
    let code = "func f(x: Row, y: Log) { x.cut(at: 3); y.cut(1..2) }"
    let first = sigOn(code, "at:")
    let second = sigOn(code, "1..2")
    let result = rankApiSignatures(code, [first, first, second], sigCatalog(), ["other"])
    @Expect(result, ["row-index", "log-range", "row-range"])
    let idx = SignatureIndex(sigCatalog())
    let prior = ["one", "two", "three", "four"]
    let ignored = [sigIssue(0), sigIssue(first.column, severity: "warning"), sigIssue(first.column, code: "parse"),
                   sigIssue(9223372036854775807), sigIssue(first.column, line: 9223372036854775807)]
    @Expect(idx.rank(code, ignored, prior), ["one", "two", "three"])
    let missing = sigIssue(second.column, code: "sema_undeclared_identifier")
    @Expect(idx.rank(code, [missing], []), Array<String>())
    let comment = "func f(x: Row) { x.cut(/* hidden /* x.size */ */ 7) }"
    @Expect(idx.rank(comment, [sigOn(comment, "hidden")], ["base"]), ["base"])
    @Expect(idx.rank(comment, [sigOn(comment, "7")], [])[0], "row-index")
    for (suffix in ["(", "[}", "/*", "\"", "@macro"]) {
        @Expect(idx.rank(code + suffix, [first], ["base"]), ["base"])
    }
}

@Test
func testSignatureExplanationScores(): Unit {
    let s = "func f(x: Row, y: Log) { x.cut(at: 3); y.cut(1..2) }"
    let d = sigOn(s, "at:")
    let second = sigOn(s, "1..2")
    let idx = SignatureIndex(sigCatalog())
    let prior = ["row-range", "other"]
    let report = idx.explainRank(s, [d, d, second], prior)
    @Expect(report.ids, idx.rank(s, [d, d, second], prior))
    @Expect(report.mode, "signature")
    @Expect(report.fallbackReason, "")
    @Expect(report.useOwner, true)
    @Expect(report.evidence.size, 2)
    let call = report.evidence[0]
    @Expect(call.line, d.line)
    @Expect(call.column, d.column)
    @Expect(call.owner, "Row")
    @Expect(call.member, "cut")
    @Expect(call.kind, "func")
    let top = call.hits[0]
    @Expect(top.id, "row-index")
    @Expect(top.owner, "Row")
    @Expect(top.declaration, "public func cut(at!: Int64): Unit")
    @Expect(top.score, 7)
    @Expect(top.typeScore, 3)
    @Expect(top.labelScore, 4)
    @Expect(top.baselineRank, 0)
    @Expect(call.hits[1].baselineRank, 1)
    @Expect(call.hits[1].score, -2)
    let ablation = idx.explainRank(s, [second], prior, useOwner: false)
    @Expect(ablation.useOwner, false)
    @Expect(ablation.evidence[0].owner, "Log")
    @Expect(ablation.evidence[0].hits[0].owner, "Row")
    let extra = "func f(x: Row) { x.cut(1, 2) }"
    let note = sigIssue(sigOn(extra, "cut").column, message: "missing argument prefix 'at:'")
    let choice = idx.explainRank(extra, [note], []).evidence[0].hits[0]
    @Expect(choice.arityScore, -4)
    @Expect(choice.prefixScore, 5)
    @Expect(choice.score, 4)
}

@Test
func testSignatureExplanationFallback(): Unit {
    let idx = SignatureIndex(sigCatalog())
    let prior = ["fallback"]
    let code = "func f(x: Missing) { x.cut(1) }"
    let d = sigOn(code, "cut")
    let report = idx.explainRank(code, [d], prior)
    @Expect(report.mode, "baseline")
    @Expect(report.fallbackReason, "unknown_owner")
    @Expect(report.ids, prior)
    @Expect(report.evidence.size, 0)
    @Expect(SignatureIndex([]).explainRank(code, [d], prior).fallbackReason, "empty_catalog")
    @Expect(idx.explainRank(code, [], prior).fallbackReason, "no_semantic_error")
    @Expect(idx.explainRank(code + "(", [d], prior).fallbackReason, "unsupported_source")
    @Expect(idx.explainRank(code, [sigIssue(0)], prior).fallbackReason, "no_call")
    let s = "func f(x: Log) { x.absent() }"
    @Expect(idx.explainRank(s, [sigOn(s, "absent")], prior).fallbackReason, "no_matching_signature")
}

@Test
func testSignatureMultilineJsonAndNamedArgument(): Unit {
    let source = "func f(行: Row) {\r\n    行.cut(\r\n        7\r\n    )\r\n}"
    let raw = "{\n\"Diags\":[{\"DiagKind\":\"sema_need_named_argument\",\"Severity\":\"error\"," +
        "\"Message\":\"\\u63d0\\u793a\\nmissing argument prefix '\\u4f4d\\u7f6e:' for named parameter\"," +
        "\"Location\":{\"File\":\"\\u4e2d.cj\",\"Line\":3,\"Column\":9}}],\"Num\":{\"Errors\":1}}"
    let parsed = parseDiagnostics(raw, 1)
    @Expect(parsed.diagnostics[0].file, "中.cj")
    @Expect(parsed.diagnostics[0].message, "提示\nmissing argument prefix '位置:' for named parameter")
    let idx = SignatureIndex([
        ApiEntry("plain", "Row", "public func cut(value: Int64): Unit"),
        ApiEntry("named", "Row", "public func cut(\n  位置!: Int64\n): Unit")
    ])
    let report = idx.explainRank(source, parsed.diagnostics, ["plain"])
    @Expect(report.ids, ["named", "plain"])
    @Expect(report.evidence[0].line, 3)
    @Expect(report.evidence[0].hits[0].prefixScore, 5)
    let supplied = "func f(行: Row) { 行.cut(位置: 7) }"
    let hit = idx.explainRank(supplied, [sigOn(supplied, "位置")], []).evidence[0].hits[0]
    @Expect(hit.labelScore, 4)
    @Expect(hit.id, "named")
}
