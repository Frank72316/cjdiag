package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func argumentFixture(source: String, candidate: String, count: String): Analysis {
    let span = DiagnosticRange("input.cj", 2, 19, "input.cj", 2, 22)
    let found = DiagnosticRelation("note", "found candidate", DiagnosticRange(candidate, 1, 6, candidate, 1, 9))
    let d = Diagnostic("sema_wrong_number_of_arguments", "error",
        "missing argument for parameter list '(Int64, Int64)' in call", count, "input.cj", 2, 19,
        hintRange: span, related: [found])
    OfflineAnalyzer().analyze(source, "input.cj", CompileResult(1, "compile_failed", "complete", "", [d]))
}

@Test
func missingArgumentRequiresAnExplicitLiteralAndExactSnapshot(): Unit {
    let source = "func add(a: Int64, b: Int64): Int64 {a+b}\nmain(){println(add(2))}"
    let count = "expected 2 arguments, found 1"
    let report = argumentFixture(source, "input.cj", count)
    let issue = report.primary.getOrThrow()
    @Expect(issue.suggestion.isNone())
    @Expect(issue.choices.isEmpty())
    @Expect(planRepairs(report, source).state, "none")
    @Expect(editorCodeActions(source, report, "file:///input.cj", 4), "[]")
    let q = issue.argument.getOrThrow()
    @Expect(q.functionName, "add")
    @Expect(q.ordinal, 2)
    @Expect(q.parameter, "b")
    @Expect(q.typeName, "Int64")
    @Expect(q.declaration.line, 1)
    @Expect(q.insertion.column, 21)
    @Expect(q.propose(source + " ", "3").isNone())
    for (value in ["", " 3", "+3", "03", "3.0", "2 + 1", "x", "3\n", "9223372036854775808"]) {
        @Expect(q.propose(source, value).isNone())
    }
    let plan = planArgument(q, source, "0").getOrThrow()
    @Expect(plan.edits[0].before, "")
    @Expect(plan.edits[0].after, ", 0")
    @Expect(plan.applyTo(source).getOrThrow(), source.replace("add(2)", "add(2, 0)"))
    @Expect(plan.applyTo(source + " ").isNone())
    @Expect(report.toJson().contains("\"parameter\":\"b\""))
    @Expect(!report.toJson().contains("println"))
    @Expect(argumentFixture(source, "other.cj", count).issues[0].argument.isNone())
    @Expect(argumentFixture(source, "input.cj", "expected 3 arguments, found 1").issues[0].argument.isNone())
    @Expect(argumentFixture(source.replace("add(2)", "add(3, 4)"), "input.cj", count).issues[0].argument.isNone())
}
