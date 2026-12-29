package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func markView(source: String, code: String, column: Int64, msg: String, hint: String,
                      state!: String = "complete"): Analysis {
    let issue = Diagnostic(code, "error", msg, hint, "x.cj", 1, column)
    OfflineAnalyzer().analyze(source, "x.cj", CompileResult(1, "compile_failed", state, "", [issue]))
}

@Test
func fullWidthPunctuationRequiresAReportedCodeToken(): Unit {
    let prefix = "main() { let n"
    let source = prefix + "： Int64 = 3; println(n) }"
    let msg = "illegal character:\\u{FF1A}"
    let code = "lex_illegal_unicode"
    let col = prefix.size + 1
    let good = markView(source, code, col, msg, msg)
    let edit = good.primary.getOrThrow().suggestion.getOrThrow()
    @Expect(edit.kind, "input_symbol")
    @Expect(edit.before, "：")
    @Expect(edit.after, ":")
    @Expect(edit.applyTo(source + "\n").isNone())
    for (bad in [
        markView(source, code, col, msg, ""),
        markView(source, code, col + 1, msg, msg),
        markView(source, code, col, msg, msg, state: "partial"),
        markView(source, code, col, "different", msg),
        markView(source, code, col, "illegal character:\\u{FF0C}", "illegal character:\\u{FF0C}"),
        markView("main() { /*a： Int64*/ }", code, "main() { /*a".size + 1, msg, msg),
        markView("main() { println(\"n： Int64\") }", code, "main() { println(\"n".size + 1, msg, msg)
    ]) {
        @Expect(bad.primary.getOrThrow().suggestion.isNone())
    }
}

@Test
func unconfirmedClosingQuoteIsNotAnEdit(): Unit {
    let prefix = "main() { println("
    let source = prefix + "“Hello”) }"
    let msg = "unknown start of token: “"
    let view = markView(source, "lex_unknown_start_of_token", prefix.size + 1, msg, msg)
    @Expect(view.primary.getOrThrow().suggestion.isNone())
}

@Test
func arrayBoundsRequireTheCompleteCompilerMessage(): Unit {
    let detail = "array index 3 is past the end of array (which contains 3 elements)"
    let explain = { hint: String =>
        guidance(Diagnostic("chir_idx_out_of_bounds", "error", "array index is out of bounds", hint, "x.cj", 1, 1))
    }
    @Expect(explain(detail).reason.contains("0 到 2"))
    @Expect(!explain(detail + "!").reason.contains("0 到 2"))
    @Expect(!explain("array index 1 is past the end of array (which contains 3 elements)").reason.contains("0 到 2"))
}
