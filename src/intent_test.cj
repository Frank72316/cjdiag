package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func outputFixture(text: String, reported: String, range: DiagnosticRange): Analysis {
    let d = Diagnostic("sema_undeclared_identifier", "error", "undeclared identifier '" + reported + "'",
        "", "input.cj", 1, 17, hintRange: range)
    OfflineAnalyzer().analyze(text, "input.cj", CompileResult(1, "compile_failed", "complete", "", [d]))
}

@Test
func choicesAreNeverOrdinarySuggestions(): Unit {
    let text = "main(){ println(three) }"
    let range = DiagnosticRange("input.cj", 1, 17, "input.cj", 1, 18)
    let check = outputFixture(text, "three", range)
    let issue = check.primary.getOrThrow()
    @Expect(issue.suggestion.isNone())
    @Expect(issue.choices.size, 2)
    let uri = "file:///input.cj"
    @Expect(editorCodeActions(text, check, uri, 9), "[]")
    @Expect(editorChoiceActions(text + " ", check, uri, 9), "[]")
    @Expect(editorChoiceActions(text, check, uri, -1), "[]")
    let actions = editorChoiceActions(text, check, uri, 9)
    @Expect(actions.contains("输出数字 3"))
    @Expect(actions.contains("输出文字 three"))
    @Expect(actions.contains("\"version\":9"))
    @Expect(!actions.contains("isPreferred"))
    @Expect(planRepairs(check, text).state, "none")
    let offers = issue.choices
    offers[0] = offers[1]
    @Expect(issue.choices[0].kind, "print_number")
    @Expect(planChoice(check, text, "print_number").getOrThrow().applyTo(text).getOrThrow(), "main(){ println(3) }")
    @Expect(planChoice(check, text, "print_text").getOrThrow().applyTo(text).getOrThrow(), "main(){ println(\"three\") }")
    @Expect(planChoice(check, text + " ", "print_text").isNone())
    @Expect(planChoice(check, text, "if_nonzero").isNone())
    @Expect(!check.toJson().contains("main()"))
    @Expect(check.toJson().contains("\"choices\":["))
}

@Test
func doNotChooseForAnotherNameFileOrExpression(): Unit {
    let text = "main(){ println(three) }"
    let range = DiagnosticRange("input.cj", 1, 17, "input.cj", 1, 18)
    @Expect(outputFixture(text, "tree", range).issues[0].choices.isEmpty())
    let wrong = DiagnosticRange("input.cj", 1, 17, "else.cj", 1, 18)
    @Expect(outputFixture(text, "three", wrong).issues[0].choices.isEmpty())
    let longHint = DiagnosticRange("input.cj", 1, 17, "input.cj", 1, 23)
    @Expect(outputFixture(text, "three", longHint).issues[0].choices.isEmpty())
    @Expect(outputFixture("main(){ println(three + 1) }", "three", range).issues[0].choices.isEmpty())
}

@Test
func rejectAnIndexWhenTheLengthOrLocationDoesNotAgree(): Unit {
    let text = "main(){let a = [2,3];println(a[2])}"
    let file = "input.cj"
    let range = DiagnosticRange(file, 1, 30, file, 1, 34)
    let d = Diagnostic("chir_idx_out_of_bounds", "error", "array index is out of bounds",
        "array index 2 is past the end of array (which contains 2 elements)", file, 1, 30, hintRange: range)
    let result = CompileResult(1, "compile_failed", "complete", "", [d])
    let analyzer = OfflineAnalyzer()
    @Expect(analyzer.analyze(text, file, result).issues[0].choices.size, 2)
    @Expect(analyzer.analyze("main(){let a = [2,3];println(a[4])}", file, result).issues[0].choices.isEmpty())
    @Expect(analyzer.analyze("main(){let a = [2  ];println(a[2])}", file, result).issues[0].choices.isEmpty())
}
