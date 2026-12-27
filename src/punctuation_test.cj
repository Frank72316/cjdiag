package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func punctuationRange(start: Int64, end: Int64): DiagnosticRange {
    DiagnosticRange("x.cj", 1, start + 1, "x.cj", 1, end + 1)
}

private func colonReport(prefix: String, suffix: String, off!: Int64 = 0, state!: String = "complete",
        hintFile!: String = "x.cj", includeSecond!: Bool = true): Analysis {
    let pos = prefix.size
    let rel = DiagnosticRelation("hint", "to match this opening '('", punctuationRange(pos - 2, pos - 1))
    let first = Diagnostic("parse_expected_right_delimiter", "error", "unclosed delimiter: '('",
        "expected ')' here", "x.cj", 1, pos + 1, hintRange: punctuationRange(pos, pos + 1), related: [rel])
    let second = Diagnostic("parse_expected_character", "error", "expected ':', found keyword 'Int64'",
        "expected ':' here", hintFile, 1, pos + 2 + off, hintRange: punctuationRange(pos + 1, pos + 6))
    let all = CompileResult(1, "compile_failed", state, "", if (includeSecond) { [first,second] } else { [first] })
    OfflineAnalyzer().analyze(prefix + suffix, "x.cj", all)
}

@Test
func colonRecoveryNeedsBothCompilerPositions(): Unit {
    let p = "func square(n"
    let q = " Int64):Int64 {n*n} main(){println(square(5))}"
    let view = colonReport(p,q)
    let issue = view.primary.getOrThrow()
    @Expect(issue.suggestion.getOrThrow().kind, "parameter_colon")
    @Expect(issue.clues[0].name, "n")
    @Expect(view.issues[1].suggestion.isNone())
    @Expect(view.issues[1].diagnostic.code, "parse_expected_character")
    @Expect(planRepairs(view, p+q).applyTo(p+q).getOrThrow(), p+":"+q)
    for (rejected in [colonReport(p,q, off: 1), colonReport(p,q, hintFile: "y.cj"),
        colonReport(p,q, state: "partial"), colonReport(p,q, includeSecond: false),
        colonReport(p, " Int64):Int64 {n*n")]) {
        @Expect(rejected.primary.getOrThrow().suggestion.isNone())
    }
}

@Test
func missingQuotePreservesUnicodeAndOriginalSnapshot(): Unit {
    let p = "main() { println("
    let body = "\"你好🐰"
    let src = p + body + ") }\r\n"
    let d = Diagnostic("lex_unterminated_single_line_string","error","unterminated single-line string",
        "unterminated single-line string","x.cj",1,p.size + 1,hintRange: punctuationRange(p.size,src.size))
    let result = CompileResult(1,"compile_failed","complete","",[d])
    let item = OfflineAnalyzer().analyze(src,"x.cj",result).primary.getOrThrow()
    let s = item.suggestion.getOrThrow()
    @Expect(s.kind, "close_quote")
    @Expect(s.start.utf16Column, p.size + 5)
    @Expect(s.applyTo(src).getOrThrow(),p + body + "\") }\r\n")
    @Expect(s.applyTo(src+" ").isNone())
    @Expect(OfflineAnalyzer().analyze(p+"\"a // b) }\n","x.cj",result).primary.getOrThrow().suggestion.isNone())
}

@Test
func arithmeticAndDecisionsAreExplanationsOnly(): Unit {
    let p = "main(){let count=2; if ("
    let d = Diagnostic("sema_mismatched_types", "error", "mismatched types",
        "expected 'Bool', found 'Int64'", "x.cj", 1, p.size + 1)
    let item = OfflineAnalyzer().analyze(p+"count){println(count)}}", "x.cj",
        CompileResult(1,"compile_failed","complete","",[d])).primary.getOrThrow()
    @Expect(item.action.contains("count > 0") && item.action.contains("count != 0"))
    @Expect(item.suggestion.isNone())
    let other = guidance(Diagnostic("parse_expected_expr_or_decl_in","error",
        "expected expression or declaration, found keyword 'else'","","x.cj",1,1))
    @Expect(other.title.contains("if") && other.title.contains("else"))
}
