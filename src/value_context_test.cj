package cjdiag

import std.unittest.*
import std.unittest.testmacro.*

private func missingValue(prefix: String, name: String, rest: String): Issue {
    let d = Diagnostic("sema_undeclared_identifier", "error", "undeclared identifier '" + name + "'",
        "", "task.cj", 1, prefix.size + 1)
    let result = CompileResult(1, "compile_failed", "complete", "", [d])
    OfflineAnalyzer().analyze(prefix + name + rest, "task.cj", result).primary.getOrThrow()
}

@Test
func evidenceFollowsTheArgumentAcrossNestedCalls(): Unit {
    let prefix = "func add(x:Int64,y:Int16):Int64 {x+Int64(y)} main(){println(add(add(1,2),"
    let item = missingValue(prefix, "three", "))}")
    @Expect(item.clues.size, 1)
    let evidence = item.clues[0]
    @Expect(evidence.kind, "parameter_type")
    @Expect(evidence.name, "Int16")
    @Expect(evidence.detail.contains("第 2 个参数 y"))
    @Expect(prefix[evidence.start.byteOffset..evidence.end.byteOffset], "Int16")
    let edit = item.suggestion.getOrThrow()
    @Expect(edit.applyTo(prefix + "three))}").getOrThrow(), prefix + "3))}")
    @Expect(edit.applyTo(prefix + "two))}").isNone())
}

@Test
func returnedAndAssignedValuesNeedTheirOwnEvidence(): Unit {
    let ret = missingValue("func ready():Bool {return ", "False", "} main(){println(ready())}")
    @Expect(ret.clues[0].kind, "return_type")
    @Expect(ret.suggestion.getOrThrow().after, "false")
    let assignment = missingValue("main(){var 价格:UInt16=0;价格=", "七", ";println(价格)}")
    @Expect(assignment.clues[0].kind, "assignment_type")
    @Expect(assignment.suggestion.getOrThrow().after, "7")
    @Expect(missingValue("func ready():Bool {return ", "three", "}").suggestion.isNone())
    @Expect(missingValue("main(){var 价格:UInt16=0;价格=", "七", "+1}").suggestion.isNone())
}

@Test
func noGuessForShadowingOverloadsOrCompoundValues(): Unit {
    let a = "func log(n:Int64):Unit {println(n)} "
    let b = "func log(s:String):Unit {println(s)} "
    for (prefix in [a + b + "main(){log(", a + "main(){let log=another;log(",
        a + "main(){x.log(", a + "main(){log(0,"]) {
        let issue = missingValue(prefix, "three", ")}")
        @Expect(issue.suggestion.isNone() && issue.clues.isEmpty())
    }
    let expr = missingValue(a + "main(){log(", "three", " + 4)}")
    @Expect(expr.clues.isEmpty() && expr.suggestion.isNone())
}

@Test
func anInitializerCannotReadTheBindingItWouldCreate(): Unit {
    for (prefix in ["main(){let total=", "main(){let total:Int64="]) {
        @Expect(missingValue(prefix, "totla", "}").suggestion.isNone())
    }
    let nested = missingValue("main(){let total=Int64(", "totla", ")}")
    @Expect(nested.suggestion.isNone() && nested.clues.isEmpty())
    let assign = missingValue("main(){var n=1;n=", "N", "}")
    @Expect(assign.suggestion.isNone())
    let both = missingValue("main(){let tree=2;let n:Int64=", "three", "}")
    @Expect(both.suggestion.isNone() && both.action.contains("3"))
}

@Test
func ambiguousPrintingExplainsTheChoices(): Unit {
    let item = missingValue("main(){println(", "three", ")}")
    @Expect(item.suggestion.isNone())
    @Expect(item.action.contains("println(3)") && item.action.contains("println(\"three\")"))
    let untyped = missingValue("main(){let value=", "three", "}")
    @Expect(untyped.suggestion.isNone() && untyped.action.contains("\"three\""))
    let output = missingValue("main(){", "Println", "(3)}")
    @Expect(output.suggestion.getOrThrow().kind, "output_name")
    @Expect(missingValue("main(){", "printl", "(3)}").suggestion.isNone())
}
