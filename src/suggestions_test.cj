package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func nameCase(prefix: String, name: String, suffix: String, state!: String = "complete"): Analysis {
    let d = Diagnostic("sema_undeclared_identifier", "error", "undeclared identifier '" + name + "'",
        "", "x.cj", 1, prefix.size + 1)
    OfflineAnalyzer().analyze(prefix + name + suffix, "x.cj", CompileResult(1, "compile_failed", state, "", [d]))
}

@Test
func numberWordChecksTheSnapshot(): Unit {
    let start = "main() { let count: Int64 = "
    let end = "; println(count) }"
    let source = start + "three" + end
    let report = nameCase(start, "three", end)
    let item = report.primary.getOrThrow()
    let edit = item.suggestion.getOrThrow()
    @Expect(edit.kind, "number_word")
    @Expect(item.reason.contains("变量名"))
    @Expect(edit.before, "three")
    @Expect(edit.after, "3")
    @Expect(edit.applyTo(source).getOrThrow(), start + "3" + end)
    @Expect(edit.applyTo(source + " ").isNone())
    @Expect(edit.applyTo(start + "other" + end).isNone())
    @Expect(report.toText().contains("three → 3"))
    let value = JsonReader(report.toJson()).parse().field("issues").items[0].field("suggestion")
    @Expect(value.field("after").stringValue(), "3")
    @Expect(value.field("range").field("start").field("character").integerValue(), start.size)
    @Expect(!report.toJson().contains("println(count)"))
}

@Test
func abstainWhenIntentionCannotBeRecovered(): Unit {
    let start = "main() { let x: Int64 = "
    @Expect(nameCase(start, "three", " + 1 }").primary.getOrThrow().suggestion.isNone())
    @Expect(nameCase(start, "three", " }", state: "partial").primary.getOrThrow().suggestion.isNone())
    @Expect(nameCase(start, "answer", " }").primary.getOrThrow().suggestion.isNone())
    @Expect(nameCase("main() { println(", "three", ") }").primary.getOrThrow().suggestion.isNone())
    @Expect(nameCase("main() { let x: Bool = ", "three", " }").primary.getOrThrow().suggestion.isNone())
    @Expect(nameCase("main() { let tree = 2; let thee = 4; let x: Int64 = ", "three", " }")
        .primary.getOrThrow().suggestion.isNone())
}

@Test
func declarationOrderIsEvidenceButNotAnEdit(): Unit {
    let issue = nameCase("main() { if (true) { let three = 9 }; let x: Int64 = ", "three",
        "; let three = 8 }").primary.getOrThrow()
    @Expect(issue.identifier, "three")
    @Expect(issue.suggestion.isNone())
    @Expect(issue.clues.size, 2)
    @Expect(issue.clues[0].kind, "closed_block")
    @Expect(issue.clues[1].kind, "declared_later")
    @Expect(issue.clues[0].start.byteOffset < issue.clues[1].start.byteOffset)
}

@Test
func typoEditsRespectUnicodeAndAmbiguity(): Unit {
    let prefix = "main() { let total = 4; println(\"兔🐰\"); println("
    let item = nameCase(prefix, "totla", ") }").primary.getOrThrow()
    let edit = item.suggestion.getOrThrow()
    @Expect(edit.start.byteOffset, prefix.size)
    @Expect(edit.start.utf16Column, prefix.size - 4)
    @Expect(edit.after, "total")
    let ambiguous = nameCase("main() { let price = 1; let prize = 2; println(", "prime", ") }")
    @Expect(ambiguous.primary.getOrThrow().suggestion.isNone())
    @Expect(nameCase("main() { let total = 1; println(x.", "totla", ") }").primary.getOrThrow().suggestion.isNone())
}

@Test
func propertyAndRankAreSeparate(): Unit {
    let prefix = "main() { let txt = \"abc\"; println("
    let source = prefix + "txt.size()) }"
    let d = Diagnostic("sema_no_match_operator_function_call", "error", "failed call", "", "x.cj", 1, prefix.size + 1)
    let view = OfflineAnalyzer().analyze(source, "x.cj", CompileResult(1, "compile_failed", "complete", "", [d]))
    @Expect(view.signatures.evidence[0].kind, "prop")
    @Expect(view.primary.getOrThrow().suggestion.getOrThrow().applyTo(source).getOrThrow(), prefix + "txt.size) }")
    @Expect(SignatureIndex(starterCatalog()).rank(source, [d], ["original"]), ["original"])
    let custom = OfflineAnalyzer([]).analyze(source, "x.cj", view.result)
    @Expect(custom.primary.getOrThrow().suggestion.isNone())
}

@Test
func sliceChecksTypeBoundsAndComments(): Unit {
    let prefix = "main() { let data = [1, 2, 3]; println(data.slice"
    let d = Diagnostic("sema_wrong_number_of_arguments", "error", "count", "expected 2 arguments, found 1",
        "x.cj", 1, prefix.size + 1)
    let result = CompileResult(1, "compile_failed", "complete", "", [d])
    let a = OfflineAnalyzer()
    let edit = a.analyze(prefix + "(1..3)) }", "x.cj", result).primary.getOrThrow().suggestion.getOrThrow()
    @Expect(edit.kind, "array_slice")
    @Expect(edit.after, "1, 2")
    for (arg in ["1..5", "1..1", "1/*keep*/..3", "last..3", "1..=3"]) {
        let report = a.analyze(prefix + "(" + arg + ")) }", "x.cj", result)
        @Expect(report.primary.getOrThrow().suggestion.isNone())
    }
}

private func changeCase(prefix: String, tail: String, code: String, message: String, hint: String): Issue {
    let d = Diagnostic(code, "error", message, hint, "x.cj", 1, prefix.size + 1)
    let result = CompileResult(1, "compile_failed", "complete", "", [d])
    OfflineAnalyzer().analyze(prefix + tail, "x.cj", result).primary.getOrThrow()
}

@Test
func checkSeparateEditAndErrorLocations(): Unit {
    let source = "main() {\r\n    let n = 5\r\n    n += 1\r\n    println(n)\r\n}"
    let d = Diagnostic("sema_cannot_assign_to_immutable", "error", "cannot assign to immutable value",
        "", "x.cj", 3, 5)
    let report = OfflineAnalyzer().analyze(source, "x.cj", CompileResult(1, "compile_failed", "complete", "", [d]))
    let issue = report.primary.getOrThrow()
    let edit = issue.suggestion.getOrThrow()
    @Expect(issue.diagnostic.line, 3)
    @Expect(edit.start.line, 2)
    @Expect(issue.clues[0].name, "let")
    @Expect(edit.kind, "mutable_binding")
    @Expect(edit.applyTo(source).getOrThrow().contains("var n = 5"))
    @Expect(report.toText().contains("第 2 行  建议修改"))
    let code = "sema_cannot_assign_to_immutable"
    let message = "cannot assign to immutable value"
    let a = changeCase("main() { let x=5; if(true) { ", "x = 4 } }", code, message, "")
    @Expect(a.suggestion.isNone())
    let b = changeCase("main() { let n=1; obj.", "n = 6 }", code, message, "")
    @Expect(b.suggestion.isNone())
}

@Test
func distinguishAssignmentsCallsAndProperties(): Unit {
    let code = "sema_mismatched_types"
    let condition = "expected 'Bool', found 'Unit'"
    let call = "expected 'Bool', found '() -> Bool'"
    let start = "main() { if ("
    let a = changeCase(start, "x = 1) {} }", code, "", condition)
    @Expect(a.suggestion.getOrThrow().after, "==")
    @Expect(changeCase(start, "x = 1) {} }", code, "", call).suggestion.isNone())
    @Expect(changeCase(start, "x = f()) {} }", code, "", condition).suggestion.isNone())
    let b = changeCase(start, "s.isEmpty) {} }", code, "", call)
    @Expect(b.suggestion.getOrThrow().after, "isEmpty()")
    @Expect(changeCase(start, "s.isEmpty) {} }", code, "", condition).suggestion.isNone())
    let field = "sema_not_member_of"
    let array = "'length' is not a member of struct 'Array<Int64>'"
    let c = changeCase("main() { let n = a.", "length() }", field, array, "")
    @Expect(c.suggestion.getOrThrow().after, "size")
    @Expect(changeCase("main() { let n = a.", "length() }", field, "other", "").suggestion.isNone())
}

@Test
func theUseOfAnUnresolvedNameMatters(): Unit {
    let output = nameCase("main() { println(", "price", ") }").primary.getOrThrow()
    @Expect(output.action.contains("println(\"price\")"))
    @Expect(output.suggestion.isNone())
    let collection = nameCase("main() { let a = ", "ArrayList", "<Int64>() }").primary.getOrThrow()
    @Expect(collection.action.contains("import std.collection.ArrayList"))
    @Expect(collection.suggestion.getOrThrow().kind, "collection_import")
    let boolean = nameCase("main() { let ok: Bool = ", "False", " }").primary.getOrThrow()
    @Expect(boolean.suggestion.getOrThrow().after, "false")
    let wrongType = nameCase("main() { let n: Int64 = ", "False", " }").primary.getOrThrow()
    @Expect(wrongType.suggestion.isNone())
    let function = nameCase("main() { ", "printLn", "(4) }").primary.getOrThrow()
    @Expect(function.action.contains("println"))
}
